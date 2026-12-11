"""Repo rules the code tools enforce (see ../README.md)."""
import fnmatch
import os
import subprocess
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

with open(os.path.join(ROOT, 'pointer.toml'), 'rb') as _f:
    _cfg = tomllib.load(_f)

# Never format these by hand or tool: they are unformatted at HEAD on purpose.
LEGACY = _cfg['repo']['legacy']

# Never committed.
FORBIDDEN = _cfg['repo']['forbidden']

# Committed although they match FORBIDDEN (ui_check's accepted renders: commit them after `accept`).
ALLOWED = _cfg['repo']['allowed']

# Never edited by the edit tool without --allow (docs of record).
PROTECTED = _cfg['repo']['protected']

# The only analyze findings allowed: (file, rule) -> count.
with open(os.path.join(ROOT, 'ratchet.toml'), 'rb') as _f:
    _ratchet = tomllib.load(_f)
KNOWN_ANALYZE = {(b['file'], b['rule']): b['count'] for b in _ratchet['analyzer']['baseline']}

# Deprecated (cloud container): a Claude-Session line; local sessions add none.
def matches(path, patterns):
    return any(fnmatch.fnmatch(path, p) for p in patterns)


def sh(*cmd, check=False, **kw):
    env = dict(os.environ)
    env['PATH'] = os.path.expanduser('~/development/flutter/bin') + ':/opt/flutter/bin:' + env.get('PATH', '')
    return subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True,
                          check=check, env=env, **kw)


def parse_status(out, deleted=False):
    """Paths from `git status --porcelain`; deleted ones only when asked."""
    files = []
    for line in out.splitlines():
        p = line[3:].split(' -> ')[-1].strip('"')
        if deleted or 'D' not in line[:2]:
            files.append(p)
    return files


def changed_files(deleted=False):
    """Tracked files changed against HEAD plus untracked ones, repo-relative.
    Deleted paths are left out unless `deleted` (a move shows as D + new)."""
    return parse_status(sh('git', 'status', '--porcelain', '--untracked-files=all').stdout, deleted)
