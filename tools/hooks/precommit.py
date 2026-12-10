#!/usr/bin/env python3
"""Pre-commit logic (called by .githooks/pre-commit). Prints `path:line: message`, exits 1 on any problem.
Checks: forbidden paths, secrets/PII in the staged diff, legacy-file reformat."""
import fnmatch
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'state'))

REFORMAT_RATIO = 0.4
# Each pattern is written so its own source line does not match it.
SECRETS = [
    (re.compile(r'-----BEGIN [A-Z ]*PRIVATE KEY-----'), 'private key'),
    (re.compile('"private_' + 'key"'), 'service-account private-key field'),
    (re.compile(r'AIza[0-9A-Za-z_-]{35}'), 'Google API key (AIza...)'),
    (re.compile(r'\bghp_[0-9A-Za-z]{30,}'), 'GitHub token (ghp_...)'),
    (re.compile(r'\bgithub_pat_[0-9A-Za-z_]{30,}'), 'GitHub token (github_pat_...)'),
    (re.compile(r'\bsk-[0-9A-Za-z_-]{20,}'), 'API key (sk-...)'),
]
STUDENT_EMAIL = re.compile(r'\b[fhp]\d{4,}@[\w.-]*bits-pilani\.ac\.in', re.I)
PII_OK = ('test/', 'test_env/', 'tools/test_env/', 'tools/prod_mirror/fixtures/', 'tools/backtest/', 'agent_toolchains/ui_check/baseline/',
          'lib/core/env/test_accounts.g.dart')
# Public client keys (Firebase web config) and code that only names a private-key header.
SECRET_OK = ('lib/firebase_options.dart', 'lib/firebase_options_staging.dart', 'web/index.html', 'server/src/google.ts',
             'server/test/google.test.ts', 'tools/e2e/specs/helpers.mjs')  # exact files, no prefixes
LINE_OK = 'pii-ok'  # per-line marker for deliberate addresses (owner allowlist, doc examples); honoured on comment lines only
COMMENT = ('//', '#', '*', '/*', '<!--')
HINT = 'Fix: remove it from the commit (git restore --staged <file>) and keep it out of the repo.'


def forbidden_files(files, forbidden, allowed):
    """Staged paths that match [repo].forbidden and not [repo].allowed."""
    m = lambda p, pats: any(fnmatch.fnmatch(p, x) for x in pats)
    return [f'{f}:1: forbidden file (pointer.toml [repo].forbidden)' for f in files
            if m(f, forbidden) and not m(f, allowed)]


def added_lines(diff):
    """Yield (path, line_no, text) for each added line of a `git diff -U0` text."""
    path, n = None, 0
    for l in diff.splitlines():
        if l.startswith('+++ '):
            path = l[6:] if l.startswith('+++ b/') else None
        elif l.startswith('@@'):
            m = re.match(r'@@ -\S+ \+(\d+)', l)
            n = int(m.group(1)) if m else 0
        elif l.startswith('+') and path:
            yield path, n, l[1:]
            n += 1


def scan_diff(diff):
    """Findings for the added lines of a diff."""
    out = []
    for path, n, text in added_lines(diff):
        for rx, what in SECRETS:
            if rx.search(text) and path not in SECRET_OK:
                out.append(f'{path}:{n}: {what} in the staged diff')
        if STUDENT_EMAIL.search(text) and not (LINE_OK in text and text.strip().startswith(COMMENT)) and not path.startswith(PII_OK):
            out.append(f'{path}:{n}: BITS student email outside test fixtures')
    return out


def reformat_problems(numstat, totals, legacy):
    """numstat: `git diff --cached --numstat` text; totals: {path: line count}."""
    out = []
    for l in numstat.splitlines():
        a, d, p = (l.split('\t') + ['', '', ''])[:3]
        if p in legacy and a.isdigit() and d.isdigit():
            total = max(totals.get(p, 0), 1)
            ratio = max(int(a), int(d)) / total
            if ratio > REFORMAT_RATIO:
                out.append(f'{p}:1: legacy file: {ratio:.0%} of its lines changed, looks like a reformat '
                           '(edit legacy files by hand; never run dart format on them)')
    return out


def git(*a):
    return subprocess.run(['git', *a], cwd=ROOT, capture_output=True, text=True).stdout


def range_problems(rng, repo):
    """CI mode: forbidden paths and added-line findings for `git diff <rng>` (e.g. origin/pointer-dev...HEAD)."""
    files = [f for f in git('diff', '--name-only', '--diff-filter=ACMR', rng).splitlines() if f]
    return forbidden_files(files, repo['forbidden'], repo['allowed']) + scan_diff(git('diff', '-U0', '--no-color', rng))


def main(argv=()):
    import config
    repo = config.load(ROOT)['repo']
    if len(argv) == 2 and argv[0] == '--range':
        problems = range_problems(argv[1], repo)
        if problems:
            print('\n'.join(problems))
            print(HINT)
            return 1
        return 0
    files = [f for f in git('diff', '--cached', '--name-only', '--diff-filter=ACMR').splitlines() if f]
    if not files:
        return 0
    problems = forbidden_files(files, repo['forbidden'], repo['allowed'])
    problems += scan_diff(git('diff', '--cached', '-U0', '--no-color'))
    legacy = set(repo['legacy']) & set(files)
    totals = {p: len(git('show', f':{p}').splitlines()) for p in legacy}
    problems += reformat_problems(git('diff', '--cached', '--numstat'), totals, legacy)
    if problems:
        print('\n'.join(problems))
        print(HINT)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
