import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { describe, it } from 'node:test';
import { checkCoChange, findNewFeatureDirs, hasUnaffectedTrailer } from './check.mjs';
import { renderRoadmap } from './gen.mjs';
import { CATEGORIES, CATEGORY_LABELS, STAGE_LABELS, VALID_STAGES, parseRoadmapToml, validateRoadmap } from './parse.mjs';
import { extractRoadmapId, issueTitleFor, markerFor, planSync, renderIssueBody, resolveProjectV2 } from './sync_project.mjs';

const SAMPLE_TOML = `
# Sample roadmap with comments and multiline strings
[[features]]
id = "alpha-core"
title = "Alpha Core"
stage = "shipped"
category = "feature"
covers = [
  "lib/features/alpha/**", # inline comment
  "lib/core/alpha/**",
]
built = [
  """
Line one with "quotes" and escape \\n done""",
  'Literal string with C:\\path',
]
needed = []
decisions = []
figma = "Page 03 - Alpha"
notes = "Stable on production"

[[features]]
id = "beta-idea"
title = "Beta Idea"
stage = "raw_idea"
category = "ui"
covers = []
built = []
needed = ["Design spec"]
decisions = ["Ship in v3?"]
`;

describe('roadmap parser and validator', () => {
  it('parses comments, multiline arrays, escapes, and multiline strings', () => {
    const parsed = parseRoadmapToml(SAMPLE_TOML);
    assert.equal(parsed.features.length, 2);
    assert.equal(parsed.features[0].id, 'alpha-core');
    assert.deepEqual(parsed.features[0].covers, ['lib/features/alpha/**', 'lib/core/alpha/**']);
    assert.equal(parsed.features[0].built[1], 'Literal string with C:\\path');
    assert.match(parsed.features[0].built[0], /"quotes"/);
    assert.equal(validateRoadmap(parsed).ok, true);
  });

  it('rejects invalid stage, duplicate id, missing required key, and bad types', () => {
    const bad = {
      features: [
        { id: 'dup', title: 'A', stage: 'unknown', covers: [], built: [], needed: [], decisions: [] },
        { id: 'dup', title: '', stage: 'ready', covers: 'not-array', built: [123], needed: [], figma: 42 },
      ],
    };
    const res = validateRoadmap(bad);
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes('invalid stage')));
    assert.ok(res.errors.some((e) => e.includes('duplicate id')));
    assert.ok(res.errors.some((e) => e.includes("'title' must be a non-empty string")));
    assert.ok(res.errors.some((e) => e.includes("'covers' must be an array")));
    assert.ok(res.errors.some((e) => e.includes("'built[0]' must be a non-empty string")));
    assert.ok(res.errors.some((e) => e.includes("'decisions' must be an array")));
    assert.ok(res.errors.some((e) => e.includes("optional 'figma' must be a string")));
  });

  it('accepts the 6 categories and rejects missing or invalid ones', () => {
    assert.deepEqual(CATEGORIES, ['ui', 'architecture', 'backend', 'bugs', 'deployment', 'feature']);
    assert.equal(CATEGORY_LABELS.ui, 'UI');
    const base = { title: 'A', stage: 'ready', covers: [], built: [], needed: [], decisions: [] };
    for (const category of CATEGORIES) {
      assert.equal(validateRoadmap({ features: [{ ...base, id: 'x', category }] }).ok, true, category);
    }
    const res = validateRoadmap({ features: [{ ...base, id: 'a' }, { ...base, id: 'b', category: 'docs' }] });
    assert.equal(res.ok, false);
    assert.equal(res.errors.filter((e) => e.includes('invalid category')).length, 2);
  });

  it('exposes the 7 lifecycle stages and labels', () => {
    assert.deepEqual(VALID_STAGES, [
      'raw_idea',
      'ideation',
      'architecture',
      'ready',
      'in_progress',
      'beta',
      'shipped',
    ]);
    assert.equal(STAGE_LABELS.in_progress, 'In Progress');
    assert.equal(STAGE_LABELS.raw_idea, 'Raw Idea');
  });
});

describe('roadmap gen.mjs', () => {
  it('renders deterministically and --check detects fresh vs stale docs', () => {
    const tmp = mkdtempSync(path.join(tmpdir(), 'pointer-roadmap-'));
    try {
      const tomlPath = path.join(tmp, 'roadmap.toml');
      const mdPath = path.join(tmp, 'ROADMAP.md');
      writeFileSync(tomlPath, SAMPLE_TOML, 'utf8');

      const parsed = parseRoadmapToml(SAMPLE_TOML);
      const rendered1 = renderRoadmap(parsed);
      const rendered2 = renderRoadmap(parsed);
      assert.equal(rendered1, rendered2);
      assert.match(rendered1, /## Stage Summary/);
      assert.match(rendered1, /## Master Table/);
      assert.match(rendered1, /Alpha Core/);
      assert.match(rendered1, /Beta Idea/);
      assert.match(rendered1, /\| ID \| Feature \| Category \| Stage \|/);
      assert.match(rendered1, /\| Alpha Core \| Feature \| Shipped \|/);
      assert.match(rendered1, /\*\*Category:\*\* UI \(`ui`\)/);

      execFileSync(process.execPath, ['tools/roadmap/gen.mjs', '--roadmap', tomlPath, '--out', mdPath]);
      execFileSync(process.execPath, ['tools/roadmap/gen.mjs', '--check', '--roadmap', tomlPath, '--out', mdPath]);

      writeFileSync(mdPath, `${rendered1}\nstale line\n`, 'utf8');
      assert.throws(() => {
        execFileSync(process.execPath, ['tools/roadmap/gen.mjs', '--check', '--roadmap', tomlPath, '--out', mdPath], {
          stdio: 'pipe',
        });
      });
    } finally {
      rmSync(tmp, { recursive: true, force: true });
    }
  });
});

describe('roadmap check.mjs co-change gate', () => {
  const features = [
    { id: 'marks-entry', title: 'Marks Entry', covers: ['lib/features/marks/**'] },
  ];

  it('fails when covered file changes without roadmap update or trailer', () => {
    const res = checkCoChange({
      changedFiles: ['lib/features/marks/marks_page.dart'],
      baseFeatureDirs: new Set(['marks']),
      features,
      messages: 'Update marks page',
    });
    assert.equal(res.ok, false);
    assert.match(res.problems[0], /marks-entry/);
  });

  it('passes when docs/roadmap.toml is updated', () => {
    const res = checkCoChange({
      changedFiles: ['lib/features/marks/marks_page.dart', 'docs/roadmap.toml'],
      baseFeatureDirs: new Set(['marks']),
      features,
      messages: 'Update marks page',
    });
    assert.equal(res.ok, true);
  });

  it('honors Roadmap-Unaffected trailer of 10+ chars and rejects shorter reasons', () => {
    assert.equal(hasUnaffectedTrailer('Fix typo\n\nRoadmap-Unaffected: comment typo fix only'), true);
    assert.equal(hasUnaffectedTrailer('Fix typo\n\nRoadmap-Unaffected: too short'), false);

    assert.equal(
      checkCoChange({
        changedFiles: ['lib/features/marks/marks_page.dart'],
        baseFeatureDirs: new Set(['marks']),
        features,
        messages: 'Chore\n\nRoadmap-Unaffected: comment-only cleanup no scope change',
      }).ok,
      true,
    );
    assert.equal(
      checkCoChange({
        changedFiles: ['lib/features/marks/marks_page.dart'],
        baseFeatureDirs: new Set(['marks']),
        features,
        messages: 'Chore\n\nRoadmap-Unaffected: short',
      }).ok,
      false,
    );
  });

  it('flags newly added lib/features/<name>/ directories not in roadmap', () => {
    const dirs = findNewFeatureDirs(['lib/features/appearance/appearance_module.dart'], new Set(['marks']), features);
    assert.deepEqual(dirs, ['lib/features/appearance/']);
    const res = checkCoChange({
      changedFiles: ['lib/features/appearance/appearance_module.dart'],
      baseFeatureDirs: new Set(['marks']),
      features,
      messages: 'Add appearance module',
    });
    assert.equal(res.ok, false);
    assert.match(res.problems[0], /lib\/features\/appearance\//);
  });
});

describe('roadmap sync_project.mjs', () => {
  it('plans idempotent creates/updates and matches open PRs by covers glob', () => {
    const features = parseRoadmapToml(SAMPLE_TOML).features;
    const existingBody = renderIssueBody(features[0], []);
    const plan = planSync({
      features,
      existingIssues: [
        { number: 101, node_id: 'NODE_1', title: issueTitleFor(features[0]), body: existingBody },
      ],
      openPrsWithFiles: [
        { number: 250, title: 'Polish alpha', html_url: 'https://example.com/pr/250', files: ['lib/features/alpha/a.dart'] },
      ],
    });
    assert.equal(plan[0].action, 'update');
    assert.deepEqual(plan[0].matchingPrs, [250]);
    assert.equal(extractRoadmapId(plan[0].body), 'alpha-core');
    assert.equal(plan[0].status, 'Shipped');

    assert.equal(plan[1].action, 'create');
    assert.equal(plan[1].title, '[Roadmap] Beta Idea');
    assert.equal(plan[1].marker, markerFor('beta-idea'));
    assert.equal(plan[1].status, 'Raw Idea');
    assert.equal(plan[1].category, 'UI');
    assert.deepEqual(plan[1].labels, ['roadmap', 'cat:ui']);

    const synced = planSync({
      features: [features[0]],
      existingIssues: [{ number: 101, node_id: 'N', title: issueTitleFor(features[0]), body: renderIssueBody(features[0], []), labels: [{ name: 'roadmap' }] }],
    });
    assert.equal(synced[0].action, 'update', 'missing cat: label forces update');
    const done = planSync({
      features: [features[0]],
      existingIssues: [{ number: 101, node_id: 'N', title: issueTitleFor(features[0]), body: renderIssueBody(features[0], []), labels: [{ name: 'roadmap' }, { name: 'cat:feature' }] }],
    });
    assert.equal(done[0].action, 'noop');
  });

  it('supports --dry-run and exits 0 gracefully when token/project number are unset', () => {
    const env = { ...process.env };
    delete env.ROADMAP_PROJECT_TOKEN;
    delete env.ROADMAP_PROJECT_NUMBER;

    const dry = execFileSync(process.execPath, ['tools/roadmap/sync_project.mjs', '--dry-run'], {
      encoding: 'utf8',
      env,
    });
    assert.match(dry, /roadmap sync --dry-run:/);
    assert.match(dry, /\[Roadmap\]/);
    assert.match(dry, /<!-- roadmap-id:/);
    assert.match(dry, /Status:/);
    assert.match(dry, /Category: (UI|Architecture|Backend|Bugs|Deployment|Feature) \| labels: roadmap, cat:[a-z]+/);

    const skipped = execFileSync(process.execPath, ['tools/roadmap/sync_project.mjs'], {
      encoding: 'utf8',
      env,
    });
    assert.match(skipped, /ROADMAP_PROJECT_TOKEN/);
    assert.match(skipped, /ROADMAP_PROJECT_NUMBER/);
  });
});

describe('docs/roadmap.toml and docs/ROADMAP.md hygiene', () => {
  it('contains zero gitignored local spec path leaks', () => {
    const leakRe = /(?:^|[\s`"'(])bugs\//;
    for (const file of ['docs/roadmap.toml', 'docs/ROADMAP.md']) {
      if (!existsSync(file)) continue;
      const text = readFileSync(file, 'utf8');
      assert.equal(leakRe.test(text), false, `${file} must not mention private local paths`);
    }
  });
});

describe('resolveProjectV2', () => {
  const run = async (kind) => {
    const orig = globalThis.fetch;
    globalThis.fetch = async (_url, init) => {
      const q = JSON.parse(init.body).query;
      const asked = q.includes('organization(') ? 'organization' : 'user';
      const json = asked === kind
        ? { data: { [asked]: { projectV2: { id: 'P1', title: 'T', fields: { nodes: [] } } } } }
        : { data: { [asked]: null }, errors: [{ type: 'NOT_FOUND', path: [asked] }] };
      return { ok: true, status: 200, json: async () => json };
    };
    try { return await resolveProjectV2('t', 'someone', 1); } finally { globalThis.fetch = orig; }
  };
  it('resolves a personal user project', async () => assert.equal((await run('user')).id, 'P1'));
  it('resolves an organization project', async () => assert.equal((await run('organization')).id, 'P1'));
});
