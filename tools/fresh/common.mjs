// Shared helpers for tools/fresh and tools/state: git, pointer.toml (via config.py), globs.
import { execFileSync } from 'node:child_process';
import { readFileSync, existsSync } from 'node:fs';

export const sh = (cmd, args, input) =>
  execFileSync(cmd, args, { encoding: 'utf8', input, maxBuffer: 1 << 28, stdio: ['pipe', 'pipe', 'ignore'] });
export const lines = (s) => s.split('\n').filter(Boolean);
// FRESH_UNTRACKED=1 also counts new, not-yet-added files (for checking a tree before it is committed).
export const tracked = () => lines(sh('git', ['ls-files', ...(process.env.FRESH_UNTRACKED ? ['--cached', '--others', '--exclude-standard'] : [])])).filter((f) => existsSync(f)).sort();
export const read = (p) => readFileSync(p, 'utf8');
export const lineCount = (t) => (t.match(/\n/g) || []).length + (t && !t.endsWith('\n') ? 1 : 0);

// `python3 tools/state/config.py get <key>` -> parsed JSON.
export const config = (key) => JSON.parse(sh('python3', ['tools/state/config.py', 'get', key]));

// glob -> RegExp: `**` any depth, `*` within a segment, `?` one char; a trailing `/` means the dir.
export function globRe(g) {
  if (g.endsWith('/')) g += '**';
  let re = '';
  for (let i = 0; i < g.length; i++) {
    const c = g[i];
    if (c === '*' && g[i + 1] === '*') { re += '.*'; i++; if (g[i + 1] === '/') i++; }
    else if (c === '*') re += '[^/]*';
    else if (c === '?') re += '[^/]';
    else re += c.replace(/[.+^${}()|[\]\\]/g, '\\$&');
  }
  return new RegExp(`^${re}$`);
}
export const matches = (globs, p) => globs.some((g) => globRe(g).test(p));

// `covers:` front matter of a topic doc: `covers: [a, b]` or a `- a` list. null when absent.
export function coversOf(text) {
  const fm = text.match(/^---\n([\s\S]*?)\n---\n/);
  if (!fm) return null;
  const inline = fm[1].match(/^covers:\s*\[([^\]]*)\]/m);
  if (inline) return inline[1].split(',').map((s) => s.trim()).filter(Boolean);
  const blk = fm[1].match(/^covers:\s*\n((?:\s+-\s+.*\n?)+)/m);
  if (blk) return blk[1].split('\n').map((l) => l.replace(/^\s+-\s+/, '').trim()).filter(Boolean);
  return null;
}
