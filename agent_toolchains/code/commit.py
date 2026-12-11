#!/usr/bin/env python3
"""Commit named files (no co-author trailer: the owner's rule), push, and open a PR into pointer-dev
with auto-merge (squash). On pointer-dev it first switches to agent/<slug>-<yyyymmdd>; agents never
push pointer-dev. Refuses forbidden files, paths with no change (a deleted path is a change) and a failing verify.py. A taken
branch name (local or origin) gets -2, -3, ... Never passes --admin.

  python3 agent_toolchains/code/commit.py -m "T7.2: …" lib/a.dart test/b_test.dart
  python3 agent_toolchains/code/commit.py -m "…" --no-push --fast README.md

Never stages anything it was not given by name. Warns about other changed
files so nothing is forgotten, but does not add them.
"""
import argparse
import datetime
import fnmatch
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rules import ALLOWED, FORBIDDEN, ROOT, changed_files, matches, sh  # noqa: E402

BASE = 'pointer-dev'
AUTO_OFF = 'auto-merge is off: run tools/state/github_rules.sh --apply (owner)'
NEVER = ('pointer-beta', 'master')  # reached only through release.yml


def slug(msg):
    s = re.sub(r'[^a-z0-9]+', '-', msg.splitlines()[0].lower()).strip('-')[:40].strip('-')
    return f'{s or "change"}-{datetime.date.today():%Y%m%d}'


def free_branch(name):
    """name, or name-2, name-3, ... when a local or origin branch already has it."""
    taken = lambda b: sh('git', 'rev-parse', '--verify', '-q', f'refs/heads/{b}').returncode == 0 or \
        bool(sh('git', 'ls-remote', '--heads', 'origin', b).stdout.strip())
    n, b = 1, name
    while taken(b):
        n += 1
        b = f'{name}-{n}'
    return b


def owner_paths(files):
    """Files matched by a CODEOWNERS line (the owner must review those)."""
    try:
        with open(os.path.join(ROOT, '.github', 'CODEOWNERS')) as f:
            lines = f.read().splitlines()
    except OSError:
        return []
    pats = [re.split(r'(?<!\\)\s+', l.strip())[0].replace('\\ ', ' ').lstrip('/') for l in lines if l.strip() and not l.startswith('#')]
    return [f for f in files if any(f == p or (p.endswith('/') and f.startswith(p)) or fnmatch.fnmatch(f, p) for p in pats)]


def open_pr(branch, msg, files):
    """Create the PR unless one is open, then ask for auto-merge. Returns an exit code."""
    r = sh('gh', 'pr', 'list', '--head', branch, '--state', 'open', '--json', 'url', '--jq', '.[0].url')
    url = r.stdout.strip()
    if not url:
        body = msg + '\n\nFiles:\n' + '\n'.join(f'- {f}' for f in files)
        r = sh('gh', 'pr', 'create', '--base', BASE, '--head', branch, '--title', msg.splitlines()[0], '--body', body)
        if r.returncode:
            print('PR FAILED: ' + (r.stderr or r.stdout).strip())
            return 1
        url = r.stdout.strip().splitlines()[-1]
    r = sh('gh', 'pr', 'merge', '--auto', '--squash', branch)
    if r.returncode:
        print(AUTO_OFF if 'auto' in (r.stderr + r.stdout).lower() else 'auto-merge failed: ' + (r.stderr or r.stdout).strip())
    print(f'PR: {url}')
    held = owner_paths(files)
    if held:
        print(f'touches CODEOWNERS paths ({", ".join(held[:5])}): waits for the owner')
    return 0


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument('files', nargs='+')
    ap.add_argument('-m', '--message', required=True)
    ap.add_argument('--fast', action='store_true', help='verify without the test suite')
    ap.add_argument('--no-push', action='store_true')
    ap.add_argument('--no-pr', action='store_true', help='push the branch but open no PR')
    a = ap.parse_args(argv)

    changed = set(changed_files(deleted=True))  # a move commits as delete + add
    bad = [f for f in a.files if matches(f, FORBIDDEN) and not matches(f, ALLOWED)]
    stale = [f for f in a.files if f not in changed]
    if bad or stale:
        for f in bad:
            print(f'REFUSED: {f} must never be committed')
        for f in stale:
            print(f'REFUSED: {f} has no change')
        return 2
    branch = sh('git', 'rev-parse', '--abbrev-ref', 'HEAD').stdout.strip()
    if branch in NEVER or branch == 'HEAD':
        print(f'REFUSED: never commit on {branch}')
        return 2
    r = sh('python3', 'agent_toolchains/code/verify.py', *(['--fast'] if a.fast else []))
    print(r.stdout.rstrip())
    if r.returncode:
        print('REFUSED: verify failed')
        return 1
    if branch == BASE:
        branch = free_branch('agent/' + slug(a.message))
        r = sh('git', 'switch', '-c', branch)  # carries the working tree
        if r.returncode:
            print(r.stdout + r.stderr)
            return 1
    sh('git', 'add', '--', *a.files, check=True)
    r = sh('git', 'commit', '-q', '-m', a.message, '--', *a.files)  # only these paths, never someone else's staged files
    if r.returncode:
        print(r.stdout + r.stderr)
        return 1
    print(sh('git', 'log', '--oneline', '-1').stdout.strip())
    left = sorted(changed - set(a.files))
    if left:
        print(f'not committed (still changed): {", ".join(left[:10])}')
    if not a.no_push:
        for _ in range(4):
            if sh('git', 'push', '-q', '-u', 'origin', branch).returncode == 0:
                print('pushed')
                break
        else:
            print('PUSH FAILED')
            return 1
        if not a.no_pr and branch != BASE:
            return open_pr(branch, a.message, a.files)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
