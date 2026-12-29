#!/usr/bin/env node
// Sync docs/roadmap.toml to GitHub issues + GitHub Projects v2.
// Env: ROADMAP_PROJECT_TOKEN, ROADMAP_PROJECT_NUMBER, GITHUB_REPOSITORY (owner/repo), optional GH_TOKEN.
// Usage: node tools/roadmap/sync_project.mjs [--dry-run] [--roadmap <path>]
import { pathToFileURL } from 'node:url';
import { matches } from '../fresh/common.mjs';
import { CATEGORY_LABELS, STAGE_LABELS, loadRoadmap } from './parse.mjs';

const API_BASE = 'https://api.github.com';
const GRAPHQL_URL = 'https://api.github.com/graphql';
const MARKER_RE = /<!--\s*roadmap-id:([a-z0-9-]+)\s*-->/;
const ROADMAP_LABEL = 'roadmap';

export function issueTitleFor(feature) {
  return `[Roadmap] ${feature.title}`;
}

export function categoryLabelFor(feature) {
  return `cat:${feature.category}`;
}

export function markerFor(id) {
  return `<!-- roadmap-id:${id} -->`;
}

export function extractRoadmapId(body) {
  if (typeof body !== 'string') return null;
  const m = body.match(MARKER_RE);
  return m ? m[1] : null;
}

export function matchOpenPrs(feature, openPrsWithFiles = []) {
  if (!feature.covers || feature.covers.length === 0) return [];
  return openPrsWithFiles.filter((pr) =>
    (pr.files || []).some((file) => matches(feature.covers, file)),
  );
}

const RECENT_PR_LIMIT = 5;

export function renderIssueBody(feature, matchingPrs = [], { repo = '', recentPrs = [] } = {}) {
  const lines = [
    markerFor(feature.id),
    '> Generated from `docs/roadmap.toml` by `tools/roadmap/sync_project.mjs`. Do not edit the marker above.',
    '',
    `- **ID:** \`${feature.id}\``,
    `- **Category:** ${CATEGORY_LABELS[feature.category]} (\`${feature.category}\`)`,
    `- **Stage:** ${STAGE_LABELS[feature.stage]} (\`${feature.stage}\`)`,
    `- **Covers:** ${feature.covers.length ? feature.covers.map((c) => `\`${c}\``).join(', ') : '*(none yet)*'}`,
  ];
  if (feature.figma) lines.push(`- **Figma:** ${feature.figma}`);
  if (feature.notes) lines.push(`- **Notes:** ${feature.notes}`);

  lines.push('', '### Specs & Artifacts');
  if (feature.specs?.length) {
    for (const p of feature.specs) lines.push(repo ? `- [${p}](https://github.com/${repo}/blob/pointer-dev/${p})` : `- \`${p}\``);
  } else {
    lines.push('- *(none)*');
  }

  lines.push('', '### Context (Owner & Agents)', feature.context ? feature.context : '*(none)*');

  lines.push('', '### Built');
  if (feature.built.length) {
    for (const item of feature.built) lines.push(`- ${item}`);
  } else {
    lines.push('- *(nothing yet)*');
  }

  lines.push('', '### Needed');
  if (feature.needed.length) {
    for (const item of feature.needed) lines.push(`- ${item}`);
  } else {
    lines.push('- *(none)*');
  }

  lines.push('', '### Open Decisions');
  if (feature.decisions.length) {
    for (const item of feature.decisions) lines.push(`- ${item}`);
  } else {
    lines.push('- *(none)*');
  }

  lines.push('', '### Open PRs');
  if (matchingPrs.length) {
    for (const pr of matchingPrs) {
      lines.push(`- [#${pr.number} ${pr.title}](${pr.html_url || pr.url})`);
    }
  } else {
    lines.push('- *(no open PRs touching covered paths)*');
  }

  lines.push('', '### Recent Merged PRs');
  const recent = matchOpenPrs(feature, recentPrs).slice(0, RECENT_PR_LIMIT);
  if (recent.length) {
    for (const pr of recent) lines.push(`- [#${pr.number} ${pr.title}](${pr.html_url || pr.url})`);
  } else {
    lines.push('- *(no recent merged PRs touching covered paths)*');
  }

  return `${lines.join('\n')}\n`;
}

export function desiredIssueState(stage) {
  return stage === 'shipped' ? 'closed' : 'open';
}

const FORM_STAGES = ['Raw Idea', 'Ideation', 'Architecture', 'Ready'];

// Reads Category and Stage from a GitHub Issue Form body ("### Category\n\nUI").
export function parseFormIssue(body) {
  const section = (name) => {
    const m = String(body || '').match(new RegExp(`^###\\s*${name}\\s*\\n+([^\\n]*)`, 'mi'));
    const v = m ? m[1].trim() : '';
    return v && v !== '_No response_' ? v : null;
  };
  const cat = section('Category');
  const stage = section('Stage');
  const category = Object.keys(CATEGORY_LABELS).find((k) => CATEGORY_LABELS[k].toLowerCase() === cat?.toLowerCase()) || null;
  const stageLabel = Object.values(STAGE_LABELS).find((l) => l.toLowerCase() === stage?.toLowerCase());
  return { category, stage: FORM_STAGES.includes(stageLabel) ? stageLabel : 'Raw Idea' };
}

// Only Issue Form submissions; a hand-made roadmap-labelled issue is left alone.
export function isFormIssue(i) {
  return /^###\s+(Category|Stage)\s*$/m.test(i.body || '') || /^\[Roadmap\]/i.test(i.title || '');
}

export function planFormIssues(issues = []) {
  return issues
    .filter((i) => !i.pull_request && i.state === 'open' && !extractRoadmapId(i.body) && isFormIssue(i))
    .map((i) => {
      const { category, stage } = parseFormIssue(i.body);
      return {
        issueNumber: i.number,
        issueNodeId: i.node_id,
        title: i.title,
        status: stage,
        category: category ? CATEGORY_LABELS[category] : null,
        label: category ? `cat:${category}` : null,
        labels: (i.labels || []).map((l) => (typeof l === 'string' ? l : l.name)),
      };
    });
}

export function planSync({ features, existingIssues = [], openPrsWithFiles = [], recentMergedPrsWithFiles = [], repo = '' }) {
  const byId = new Map();
  for (const issue of existingIssues) {
    const id = extractRoadmapId(issue.body);
    if (id && !byId.has(id)) byId.set(id, issue);
  }

  return features.map((feature) => {
    const existing = byId.get(feature.id) || null;
    const matchingPrs = matchOpenPrs(feature, openPrsWithFiles);
    const title = issueTitleFor(feature);
    const status = STAGE_LABELS[feature.stage];
    const body = renderIssueBody(feature, matchingPrs, { repo, recentPrs: recentMergedPrsWithFiles });
    const labels = [ROADMAP_LABEL, categoryLabelFor(feature)];
    const have = new Set((existing?.labels || []).map((l) => (typeof l === 'string' ? l : l.name)));
    const desiredState = desiredIssueState(feature.stage);
    const stateChange = Boolean(existing && (existing.state || 'open') !== desiredState);
    const same = existing && !stateChange && existing.title === title && existing.body === body && labels.every((l) => have.has(l));
    const action = existing ? (same ? 'noop' : 'update') : 'create';
    return {
      id: feature.id,
      action,
      desiredState,
      stateChange,
      issueNumber: existing ? existing.number : null,
      issueNodeId: existing ? existing.node_id : null,
      title,
      marker: markerFor(feature.id),
      status,
      category: CATEGORY_LABELS[feature.category],
      labels,
      matchingPrs: matchingPrs.map((p) => p.number),
      body,
    };
  });
}

function ghHeaders(token) {
  return {
    Authorization: `Bearer ${token}`,
    Accept: 'application/vnd.github+json',
    'Content-Type': 'application/json',
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'pointer-roadmap-sync',
  };
}

async function ghRest(token, method, path, body) {
  const res = await fetch(`${API_BASE}${path}`, {
    method,
    headers: ghHeaders(token),
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  if (!res.ok) {
    const text = await res.text();
    const err = new Error(`GitHub REST ${method} ${path} failed (${res.status}): ${text.slice(0, 400)}`);
    err.status = res.status;
    throw err;
  }
  return res.status === 204 ? null : res.json();
}

async function ghPaginate(token, path) {
  const out = [];
  let page = 1;
  while (true) {
    const sep = path.includes('?') ? '&' : '?';
    const batch = await ghRest(token, 'GET', `${path}${sep}per_page=100&page=${page}`);
    if (!Array.isArray(batch) || batch.length === 0) break;
    out.push(...batch);
    if (batch.length < 100) break;
    page++;
  }
  return out;
}

async function ghGraphql(token, query, variables = {}) {
  const res = await fetch(GRAPHQL_URL, {
    method: 'POST',
    headers: ghHeaders(token),
    body: JSON.stringify({ query, variables }),
  });
  const json = await res.json();
  if (!res.ok || json.errors?.length) {
    throw new Error(`GitHub GraphQL error (${res.status}): ${JSON.stringify(json.errors || json).slice(0, 500)}`);
  }
  return json.data;
}

async function ensureLabel(token, repo, name) {
  try {
    await ghRest(token, 'POST', `/repos/${repo}/labels`, {
      name,
      color: '1d76db',
      description: 'Synced from docs/roadmap.toml',
    });
  } catch (err) {
    if (err.status !== 422) throw err;
  }
}

async function fetchOpenPrsWithFiles(token, repo) {
  const prs = await ghPaginate(token, `/repos/${repo}/pulls?state=open`);
  const results = [];
  for (const pr of prs) {
    const files = await ghPaginate(token, `/repos/${repo}/pulls/${pr.number}/files`);
    results.push({
      number: pr.number,
      title: pr.title,
      html_url: pr.html_url,
      files: files.map((f) => f.filename),
    });
  }
  return results;
}

// One GraphQL call: the last 30 PRs merged into pointer-dev with their files, newest first.
// Errors (rate limits included) give [] so the sync itself never fails on this.
export async function fetchRecentMergedPrs(token, repo, gql = ghGraphql) {
  const [owner, name] = String(repo).split('/');
  try {
    const data = await gql(
      token,
      `query($owner: String!, $name: String!) {
        repository(owner: $owner, name: $name) {
          pullRequests(states: MERGED, baseRefName: "pointer-dev", last: 30) {
            nodes { number title url mergedAt files(first: 50) { nodes { path } } }
          }
        }
      }`,
      { owner, name },
    );
    return (data?.repository?.pullRequests?.nodes || [])
      .filter(Boolean)
      .map((pr) => ({
        number: pr.number,
        title: pr.title,
        url: pr.url,
        mergedAt: pr.mergedAt || '',
        files: (pr.files?.nodes || []).map((f) => f.path),
      }))
      .sort((a, b) => b.mergedAt.localeCompare(a.mergedAt));
  } catch (err) {
    console.warn(`warning: recent merged PRs not fetched (${String(err.message).slice(0, 120)}); continuing without them`);
    return [];
  }
}

const PROJECT_FIELDS = `
  projectV2(number: $number) {
    id
    title
    fields(first: 50) {
      nodes {
        ... on ProjectV2SingleSelectField {
          id
          name
          options { id name }
        }
      }
    }
  }`;

// Query user first, fall back to organization only on NOT_FOUND or a null projectV2.
export async function resolveProjectV2(token, owner, number, gql = ghGraphql) {
  let project = null;
  for (const kind of ['user', 'organization']) {
    try {
      const data = await gql(token, `query($login: String!, $number: Int!) { ${kind}(login: $login) { ${PROJECT_FIELDS} } }`, { login: owner, number });
      project = data?.[kind]?.projectV2 || null;
    } catch (err) {
      if (!/NOT_FOUND/.test(err.message)) throw err;
    }
    if (project) break;
  }
  if (!project) {
    throw new Error(`GitHub Project v2 #${number} not found for owner '${owner}'`);
  }
  const fields = project.fields?.nodes || [];
  const statusField = fields.find((f) => f && f.name === 'Status' && Array.isArray(f.options));
  const categoryField = fields.find((f) => f && f.name?.toLowerCase() === 'category' && Array.isArray(f.options));
  const options = new Map((statusField?.options || []).map((o) => [o.name, o.id]));
  return {
    id: project.id,
    title: project.title,
    statusFieldId: statusField?.id || null,
    statusOptions: options,
    categoryFieldId: categoryField?.id || null,
    categoryOptions: new Map((categoryField?.options || []).map((o) => [o.name, o.id])),
  };
}

async function fetchProjectItems(token, projectId) {
  const items = new Map();
  let cursor = null;
  while (true) {
    const data = await ghGraphql(
      token,
      `query($id: ID!, $cursor: String) {
        node(id: $id) {
          ... on ProjectV2 {
            items(first: 100, after: $cursor) {
              pageInfo { hasNextPage endCursor }
              nodes {
                id
                content { ... on Issue { id } }
              }
            }
          }
        }
      }`,
      { id: projectId, cursor },
    );
    const conn = data.node?.items;
    if (!conn) break;
    for (const node of conn.nodes || []) {
      if (node.content?.id) items.set(node.content.id, node.id);
    }
    if (!conn.pageInfo?.hasNextPage) break;
    cursor = conn.pageInfo.endCursor;
  }
  return items;
}

async function setProjectFields(token, project, existingItems, issueNodeId, id, status, category) {
  let projectItemId = existingItems.get(issueNodeId);
  if (!projectItemId) {
    const added = await ghGraphql(
      token,
      `mutation($projectId: ID!, $contentId: ID!) {
        addProjectV2ItemById(input: { projectId: $projectId, contentId: $contentId }) {
          item { id }
        }
      }`,
      { projectId: project.id, contentId: issueNodeId },
    );
    projectItemId = added.addProjectV2ItemById.item.id;
    existingItems.set(issueNodeId, projectItemId);
  }

  const fieldsToSet = [['Status', project.statusFieldId, project.statusOptions, status]];
  if (project.categoryFieldId && category) fieldsToSet.push(['Category', project.categoryFieldId, project.categoryOptions, category]);
  for (const [name, fieldId, opts, value] of fieldsToSet) {
    if (!fieldId) continue;
    const optionId = opts.get(value);
    if (!optionId) {
      console.warn(`note: Project ${name} option '${value}' not found for '${id}'; skipped`);
      continue;
    }
    await ghGraphql(
      token,
      `mutation($projectId: ID!, $itemId: ID!, $fieldId: ID!, $optionId: String!) {
        updateProjectV2ItemFieldValue(input: {
          projectId: $projectId
          itemId: $itemId
          fieldId: $fieldId
          value: { singleSelectOptionId: $optionId }
        }) {
          projectV2Item { id }
        }
      }`,
      { projectId: project.id, itemId: projectItemId, fieldId, optionId },
    );
  }
}

async function main() {
  const args = process.argv.slice(2);
  const dryRun = args.includes('--dry-run');
  const idx = args.indexOf('--roadmap');
  const roadmapPath = idx >= 0 && args[idx + 1] ? args[idx + 1] : 'docs/roadmap.toml';

  const roadmap = loadRoadmap(roadmapPath);
  const token = (process.env.ROADMAP_PROJECT_TOKEN || '').trim();
  const projectNumberRaw = (process.env.ROADMAP_PROJECT_NUMBER || '').trim();
  const repo = (process.env.GITHUB_REPOSITORY || '').trim();

  if (dryRun) {
    const plan = planSync({ features: roadmap.features });
    console.log(`roadmap sync --dry-run: ${plan.length} features from ${roadmapPath}`);
    for (const item of plan) {
      console.log(
        `- [${item.action}] ${item.title} | ${item.marker} | Status: ${item.status} | Category: ${item.category} | labels: ${item.labels.join(', ')} | state: ${item.desiredState}`,
      );
    }
    if (token && repo.includes('/')) {
      const forms = planFormIssues(await ghPaginate(token, `/repos/${repo}/issues?state=open&labels=${ROADMAP_LABEL}`));
      console.log(`form-submitted issues: ${forms.length}`);
      for (const f of forms) console.log(`- [form] #${f.issueNumber} ${f.title} | Status: ${f.status} | Category: ${f.category || '(none)'}`);
    } else {
      console.log('form-submitted issues: not fetched (set ROADMAP_PROJECT_TOKEN and GITHUB_REPOSITORY to list them)');
    }
    return;
  }

  if (!token || !projectNumberRaw) {
    console.log(
      'Roadmap Project sync skipped: set ROADMAP_PROJECT_TOKEN (secret) and ROADMAP_PROJECT_NUMBER (repo variable) to enable GitHub Projects v2 sync.',
    );
    return;
  }

  const projectNumber = Number(projectNumberRaw);
  if (!Number.isInteger(projectNumber) || projectNumber <= 0) {
    throw new Error(`Invalid ROADMAP_PROJECT_NUMBER: '${projectNumberRaw}'`);
  }
  if (!repo || !repo.includes('/')) {
    throw new Error(`Invalid GITHUB_REPOSITORY: '${repo}' (expected owner/repo)`);
  }

  const [owner] = repo.split('/');
  const existingIssues = (await ghPaginate(token, `/repos/${repo}/issues?state=all&labels=${encodeURIComponent(ROADMAP_LABEL)}`))
    .filter((i) => !i.pull_request);
  const forms = planFormIssues(existingIssues);
  const labelNames = new Set([ROADMAP_LABEL, ...roadmap.features.map(categoryLabelFor), ...forms.map((f) => f.label).filter(Boolean)]);
  for (const name of labelNames) {
    await ensureLabel(token, repo, name);
  }
  const openPrsWithFiles = await fetchOpenPrsWithFiles(token, repo);
  const recentMergedPrsWithFiles = await fetchRecentMergedPrs(token, repo);
  const plan = planSync({ features: roadmap.features, existingIssues, openPrsWithFiles, recentMergedPrsWithFiles, repo });

  const project = await resolveProjectV2(token, owner, projectNumber);
  const existingItems = await fetchProjectItems(token, project.id);

  for (const item of plan) {
    let issueNodeId = item.issueNodeId;
    if (item.action === 'create') {
      const created = await ghRest(token, 'POST', `/repos/${repo}/issues`, {
        title: item.title,
        body: item.body,
        labels: item.labels,
      });
      issueNodeId = created.node_id;
      if (item.desiredState === 'closed') {
        await ghRest(token, 'PATCH', `/repos/${repo}/issues/${created.number}`, { state: 'closed', state_reason: 'completed' });
      }
      console.log(`created #${created.number}: ${item.title}`);
    } else if (item.action === 'update') {
      await ghRest(token, 'PATCH', `/repos/${repo}/issues/${item.issueNumber}`, {
        title: item.title,
        body: item.body,
        labels: item.labels,
        ...(item.stateChange
          ? { state: item.desiredState, state_reason: item.desiredState === 'closed' ? 'completed' : 'reopened' }
          : {}),
      });
      console.log(`updated #${item.issueNumber}: ${item.title}`);
    } else {
      console.log(`unchanged #${item.issueNumber}: ${item.title}`);
    }

    await setProjectFields(token, project, existingItems, issueNodeId, item.id, item.status, item.category);
  }

  for (const f of forms) {
    if (f.label && !f.labels.includes(f.label)) {
      await ghRest(token, 'POST', `/repos/${repo}/issues/${f.issueNumber}/labels`, { labels: [f.label] });
    }
    // Fields are seeded once; afterwards the board owns them, so a drag is never reverted.
    const isNew = !existingItems.has(f.issueNodeId);
    if (!isNew) {
      console.log(`form issue #${f.issueNumber}: already on the board, Status/Category left as set there`);
      continue;
    }
    await setProjectFields(token, project, existingItems, f.issueNodeId, `#${f.issueNumber}`, f.status, f.category);
    console.log(`form issue #${f.issueNumber}: added with Status ${f.status}, Category ${f.category || '(none)'}`);
  }
  if (!project.categoryFieldId) {
    console.log("note: Project has no single-select 'Category' field; Category values not set (labels still applied).");
  }

  console.log(`roadmap sync: done (${plan.length} features synced to Project #${projectNumber} '${project.title}')`);
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((err) => {
    console.error(err.message);
    process.exit(1);
  });
}
