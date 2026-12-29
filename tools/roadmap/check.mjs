#!/usr/bin/env node
// CI co-change gate for docs/roadmap.toml and docs/ROADMAP.md.
// Usage: node tools/roadmap/check.mjs [--base <ref>] [--staged] [--message-file <f>] [--roadmap <path>] [--doc <path>]
import { existsSync, readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { lines, matches, sh } from '../fresh/common.mjs';
import { renderRoadmap } from './gen.mjs';
import { loadRoadmap } from './parse.mjs';

const TRAILER_RE = /^Roadmap-Unaffected:\s*(\S.{9,})$/gm;
const FEATURE_DIR_RE = /^lib\/features\/([^/]+)\//;

export function hasUnaffectedTrailer(messages) {
  if (!messages) return false;
  TRAILER_RE.lastIndex = 0;
  return TRAILER_RE.test(messages);
}

export function findNewFeatureDirs(changedFiles, baseFeatureDirs = new Set(), features = []) {
  const allCovers = features.flatMap((f) => f.covers || []);
  const newDirs = new Set();
  for (const file of changedFiles) {
    const m = file.match(FEATURE_DIR_RE);
    if (!m) continue;
    const dir = m[1];
    if (baseFeatureDirs.has(dir)) continue;
    if (allCovers.length && matches(allCovers, file)) continue;
    newDirs.add(`lib/features/${dir}/`);
  }
  return [...newDirs].sort();
}

export function checkCoChange({
  changedFiles = [],
  baseFeatureDirs = new Set(),
  features = [],
  messages = '',
  roadmapPath = 'docs/roadmap.toml',
}) {
  const problems = [];
  const changedSet = new Set(changedFiles);
  if (changedSet.has(roadmapPath) || hasUnaffectedTrailer(messages)) {
    return { ok: true, problems };
  }

  for (const f of features) {
    if (!f.covers || f.covers.length === 0) continue;
    const hit = changedFiles.filter((file) => matches(f.covers, file));
    if (hit.length > 0) {
      const sample = hit.slice(0, 3).join(', ') + (hit.length > 3 ? ` (+${hit.length - 3})` : '');
      problems.push(
        `feature '${f.id}' (${f.title}) covers changed file(s): ${sample} — update ${roadmapPath} or add "Roadmap-Unaffected: <reason 10+ chars>" to a commit message`,
      );
    }
  }

  const newDirs = findNewFeatureDirs(changedFiles, baseFeatureDirs, features);
  for (const dir of newDirs) {
    problems.push(
      `new feature directory ${dir} is not covered by any entry in ${roadmapPath} — add it to ${roadmapPath} or add "Roadmap-Unaffected: <reason 10+ chars>" to a commit message`,
    );
  }

  return { ok: problems.length === 0, problems };
}

// Every feature.specs path must exist, so a board card never links a missing or renamed file.
export function missingSpecs(features = [], exists = existsSync) {
  return features.flatMap((f) =>
    (f.specs || []).filter((p) => !exists(p)).map((p) => `feature '${f.id}' lists spec ${p}, which does not exist`),
  );
}

function listBaseFeatureDirs(ref) {
  try {
    const out = sh('git', ['ls-tree', '--name-only', `${ref}:lib/features`]);
    return new Set(lines(out));
  } catch {
    return new Set();
  }
}

function main() {
  const args = process.argv.slice(2);
  const argVal = (flag, fallback) => {
    const idx = args.indexOf(flag);
    return idx >= 0 && args[idx + 1] ? args[idx + 1] : fallback;
  };
  const staged = args.includes('--staged');
  const base = argVal('--base', 'origin/pointer-dev');
  const messageFile = argVal('--message-file', null);
  const roadmapPath = argVal('--roadmap', 'docs/roadmap.toml');
  const docPath = argVal('--doc', 'docs/ROADMAP.md');

  const errors = [];
  let roadmap;
  try {
    roadmap = loadRoadmap(roadmapPath);
  } catch (err) {
    console.error(err.message);
    process.exit(1);
  }

  const expectedDoc = renderRoadmap(roadmap);
  if (!existsSync(docPath)) {
    errors.push(`${docPath} is missing; run: node tools/roadmap/gen.mjs`);
  } else if (readFileSync(docPath, 'utf8') !== expectedDoc) {
    errors.push(`${docPath} is stale; run: node tools/roadmap/gen.mjs`);
  }
  errors.push(...missingSpecs(roadmap.features));

  let changedFiles = [];
  let messages = '';
  let baseFeatureDirs = new Set();

  if (staged) {
    changedFiles = lines(sh('git', ['diff', '--cached', '--name-only', '--diff-filter=ACMR']));
    baseFeatureDirs = listBaseFeatureDirs('HEAD');
  } else {
    let diffRef = base;
    try {
      diffRef = sh('git', ['merge-base', base, 'HEAD']).trim();
    } catch {
      diffRef = base;
    }
    const trackedDiff = lines(sh('git', ['diff', '--name-only', '--diff-filter=ACMR', diffRef]));
    const untracked = lines(sh('git', ['ls-files', '--others', '--exclude-standard']));
    changedFiles = [...new Set([...trackedDiff, ...untracked])].sort();
    baseFeatureDirs = listBaseFeatureDirs(diffRef);
    try {
      messages = sh('git', ['log', '--format=%B', `${diffRef}..HEAD`]);
    } catch {
      messages = '';
    }
  }

  if (messageFile && existsSync(messageFile)) {
    messages += `\n${readFileSync(messageFile, 'utf8')}`;
  }

  const co = checkCoChange({
    changedFiles,
    baseFeatureDirs,
    features: roadmap.features,
    messages,
    roadmapPath,
  });
  errors.push(...co.problems);

  if (errors.length) {
    for (const e of errors) console.error(e);
    process.exit(1);
  }
  console.log(`roadmap check: OK (${roadmap.features.length} features, ${changedFiles.length} changed files)`);
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  main();
}
