import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { describe, it } from 'node:test';
import { checkCoChange, findNewFeatureDirs, hasUnaffectedTrailer } from './check.mjs';
import { renderRoadmap } from './gen.mjs';
import { CATEGORIES, CATEGORY_LABELS, STAGE_LABELS, VALID_STAGES, parseRoadmapToml, validateRoadmap } from './parse.mjs';
import {
  desiredIssueState,
  extractRoadmapId,
  issueTitleFor,
  markerFor,
  parseFormIssue,
  planFormIssues,
  planSync,
  renderIssueBody,
  resolveProjectV2,
} from './sync_project.mjs';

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
      existingIssues: [{ number: 101, node_id: 'N', state: 'closed', title: issueTitleFor(features[0]), body: renderIssueBody(features[0], []), labels: [{ name: 'roadmap' }, { name: 'cat:feature' }] }],
    });
    assert.equal(done[0].action, 'noop');
  });

  it('maps shipped to closed and plans an update when open/closed state mismatches', () => {
    assert.equal(desiredIssueState('shipped'), 'closed');
    for (const st of VALID_STAGES.filter((x) => x !== 'shipped')) assert.equal(desiredIssueState(st), 'open');
    const [f] = parseRoadmapToml(SAMPLE_TOML).features; // shipped
    const issue = (state) => ({ number: 1, node_id: 'N', state, title: issueTitleFor(f), body: renderIssueBody(f, []), labels: ['roadmap', 'cat:feature'] });
    const open = planSync({ features: [f], existingIssues: [issue('open')] })[0];
    assert.equal(open.action, 'update');
    assert.equal(open.desiredState, 'closed');
    assert.equal(open.stateChange, true);
    assert.equal(planSync({ features: [f], existingIssues: [issue('closed')] })[0].action, 'noop');
    const reopened = planSync({ features: [{ ...f, stage: 'beta' }], existingIssues: [{ ...issue('closed'), body: renderIssueBody({ ...f, stage: 'beta' }, []) }] })[0];
    assert.equal(reopened.action, 'update');
    assert.equal(reopened.desiredState, 'open');
  });

  it('parses Issue Form bodies and plans unmarked open roadmap issues', () => {
    const body = '### Category\n\nBackend\n\n### Stage\n\nIdeation\n\n### Already Built\n\n_No response_\n';
    assert.deepEqual(parseFormIssue(body), { category: 'backend', stage: 'Ideation' });
    assert.deepEqual(parseFormIssue('### Category\n\n_No response_\n\n### Stage\n\n_No response_'), { category: null, stage: 'Raw Idea' });
    assert.deepEqual(parseFormIssue('### Category\n\nNope\n\n### Stage\n\nShipped'), { category: null, stage: 'Raw Idea' });
    assert.deepEqual(parseFormIssue(undefined), { category: null, stage: 'Raw Idea' });
    const forms = planFormIssues([
      { number: 5, node_id: 'A', state: 'open', title: 'x', body, labels: [{ name: 'roadmap' }] },
      { number: 6, node_id: 'B', state: 'open', title: 'y', body: markerFor('alpha-core') },
      { number: 7, node_id: 'C', state: 'closed', title: 'z', body },
      { number: 8, node_id: 'D', state: 'open', title: 'hand-made', body: 'no form here' },
      { number: 9, node_id: 'E', state: 'open', title: '[Roadmap] t', body: '', labels: ['cat:backend'] },
    ]);
    assert.equal(forms.length, 2);
    assert.equal(forms[1].issueNumber, 9);
    assert.equal(forms[1].status, 'Raw Idea');
    assert.deepEqual(forms[1].labels, ['cat:backend']);
    assert.equal(forms[0].label, 'cat:backend');
    assert.equal(forms[0].category, 'Backend');
    assert.equal(forms[0].status, 'Ideation');
  });

  it('resolves the project from user first, then organization', async () => {
    const project = { id: 'P', title: 'Board', fields: { nodes: [] } };
    const calls = [];
    const gql = async (_t, q) => {
      const kind = q.includes('user(') ? 'user' : 'organization';
      calls.push(kind);
      if (kind === 'user') throw new Error('GitHub GraphQL error (200): [{"type":"NOT_FOUND"}]');
      return { organization: { projectV2: project } };
    };
    assert.equal((await resolveProjectV2('t', 'o', 1, gql)).id, 'P');
    assert.deepEqual(calls, ['user', 'organization']);
    const userOnly = [];
    await resolveProjectV2('t', 'o', 1, async (_t, q) => (userOnly.push(q), { user: { projectV2: project } }));
    assert.equal(userOnly.length, 1);
    await assert.rejects(resolveProjectV2('t', 'o', 1, async () => { throw new Error('boom'); }), /boom/);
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
