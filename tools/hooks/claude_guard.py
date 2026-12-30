#!/usr/bin/env python3
"""Claude Code PreToolUse hook (.claude/settings.json). Reads the tool call as JSON on stdin and
exits 2 with a reason on stderr when it breaks a repo rule. The permissions.deny list catches the
common spellings; this parses the command string, so flag order, `&&`, `;`, `|`, `bash -c "..."`
and `$(...)` do not hide a command. Ceiling: it does not follow variables, scripts or aliases.
Purposes of every rule: docs/topics/07_testing_and_tooling.md."""
import fnmatch
import json
import os
import re
import shlex
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PROTECTED_BRANCHES = {'master', 'pointer-beta'}
LANDING = 'pointer-dev'
LAND_MSG = 'git push to pointer-dev: land work through a PR (agent_toolchains/code/commit.py pushes an agent/ branch and opens one).'
PROD_PROJECTS = {'default', 'prod', 'production', 'cgpa-calculator-fb90c'}
SENSITIVE = ['sensitive_data_NO_COMMIT', 'sensitive_data_NO_COMMIT/*', '*/sensitive_data_NO_COMMIT', '*/sensitive_data_NO_COMMIT/*',
             'test/fixtures/transcript.csv', 'test/fixtures/performance_sheet.json', '*service-account*.json', '*firebase-adminsdk*.json']
NO_EDIT = ['.githooks/*', '.claude/settings.json', '.agents/hooks.json', 'tools/hooks/*', 'pointer.toml']  # not ratchet.toml, debts.toml, docs/annotations.toml: agents edit those
FLOW_GATE_PREFIXES = ('lib/features/', 'lib/admin/')
FLOW_PREREG_PATHS = ('contracts/flows.toml', 'test/journeys/')
WRAPPERS = {'sudo', 'env', 'command', 'nohup', 'time', 'exec', 'nice', 'builtin'}
WRITERS = {'tee', 'mv', 'cp', 'rm', 'truncate', 'chmod', 'install', 'ln', 'touch'}
# Wrapper flags that take a separate value (`sudo -u x`, `nice -n 5`, `env -u X`).
WRAPPER_VALUE_FLAGS = {'sudo': 'ugphCDRTU', 'nice': 'n', 'env': 'uCS', 'time': 'fo', 'nohup': '', 'exec': 'a', 'command': ''}
PUNCT = re.compile(r'^[&|;]+$')


def legacy_files():
    try:
        sys.path.insert(0, os.path.join(ROOT, 'tools', 'state'))
        import config
        return config.load(ROOT)['repo']['legacy']
    except Exception:
        return ['lib/main.dart', 'lib/home_page.dart', 'lib/script.dart', 'lib/course.dart',
                'lib/mastercourselist.dart', 'lib/sync.dart', 'lib/features/settings/settings_page.dart']


def current_branch(cwd=None):
    r = subprocess.run(['git', 'symbolic-ref', '--short', '-q', 'HEAD'], cwd=cwd or ROOT, capture_output=True, text=True)
    return r.stdout.strip()


def repo_changed_files(cwd=None):
    """Files changed on this branch vs origin/pointer-dev plus staged/unstaged/untracked."""
    base = cwd or ROOT
    out = set()
    for args in (['diff', '--name-only', 'origin/pointer-dev...HEAD'],
                 ['diff', '--name-only', 'HEAD'],
                 ['diff', '--cached', '--name-only'],
                 ['ls-files', '--others', '--exclude-standard']):
        r = subprocess.run(['git', *args], cwd=base, capture_output=True, text=True)
        if r.returncode == 0:
            out.update(line.strip() for line in r.stdout.splitlines() if line.strip())
    return out


def _repo_rel(path, cwd=None):
    base = os.path.realpath(cwd or ROOT)
    p = os.path.normpath(path)
    if os.path.isabs(p):
        rp = os.path.realpath(p)
        if rp.startswith(base + os.sep):
            return os.path.relpath(rp, base).replace(os.sep, '/')
        if p.startswith(ROOT + os.sep):
            return os.path.relpath(p, ROOT).replace(os.sep, '/')
        return p.replace(os.sep, '/')
    return p.lstrip('./').replace(os.sep, '/')


def check_flow_prereg(path, cwd=None, changed_files=None):
    rel = _repo_rel(path, cwd)
    if not rel.startswith(FLOW_GATE_PREFIXES):
        return None
    if os.environ.get('POINTER_FLOW_UNAFFECTED') == '1':
        return None
    changed = changed_files() if callable(changed_files) else (changed_files if changed_files is not None else repo_changed_files(cwd))
    if any(f == FLOW_PREREG_PATHS[0] or f.startswith(FLOW_PREREG_PATHS[1]) for f in changed):
        return None
    return (f'Flow pre-registration required before editing {rel}: register or update the user flow in '
            'contracts/flows.toml and write a failing test in test/journeys/ first (or set '
            'POINTER_FLOW_UNAFFECTED=1 for a pure refactor and add a Flow-Unaffected: commit trailer).')


def norm(p):
    p = os.path.normpath(p)
    if os.path.isabs(p):
        p = os.path.relpath(p, ROOT) if p.startswith(ROOT + os.sep) else p
    return p


def matches(path, pats):
    p = norm(path)
    return any(fnmatch.fnmatch(p, x) or fnmatch.fnmatch('/' + p, '*/' + x) for x in pats)


def segments(cmd):
    """Split a command line into [tokens] per simple command (on && || ; | & and newlines)."""
    lex = shlex.shlex(cmd.replace('\n', ' ; '), posix=True, punctuation_chars=True)
    lex.whitespace_split = True
    try:
        toks = list(lex)
    except ValueError:
        toks = cmd.split()
    segs, cur = [], []
    for t in toks:
        if PUNCT.match(t):
            segs.append(cur)
            cur = []
        elif t not in ('(', ')'):
            cur.append(t)
    segs.append(cur)
    return [s for s in segs if s]


def short_flags(tok, takes_arg=''):
    """Letters of a short-flag cluster (-nm), stopping at the first one that takes an argument."""
    out = ''
    for c in tok[1:]:
        out += c
        if c in takes_arg:
            break
    return out


def positionals(args, with_value=()):
    out, skip = [], False
    for a in args:
        if skip:
            skip = False
        elif a in with_value:
            skip = True
        elif not a.startswith('-'):
            out.append(a)
    return out


def check_git(args, branch):
    i = 0
    while i < len(args) and args[i].startswith('-'):
        if args[i] == '-c' and i + 1 < len(args) and args[i + 1].lower().startswith('core.hookspath'):
            return 'git -c core.hooksPath turns the hooks off. Leave core.hooksPath at .githooks.'
        i += 2 if args[i] in ('-C', '-c', '--git-dir', '--work-tree', '--namespace') else 1
    if i >= len(args):
        return None
    sub, rest = args[i], args[i + 1:]
    if sub in ('commit', 'push', 'merge') and ('--no-verify' in rest or (
            sub == 'commit' and any(a.startswith('-') and not a.startswith('--') and 'n' in short_flags(a, 'mFCcu') for a in rest))):
        return f'git {sub} --no-verify skips the hooks. Fix what the hook prints instead.'
    if sub == 'push':
        if '--all' in rest or '--mirror' in rest:
            return 'git push --all/--mirror would push master and pointer-beta; only release.yml moves them.'
        pos = positionals(rest, ('--repo', '--receive-pack', '--push-option', '-o'))
        refs = pos[1:]
        for r in refs:
            dst = r.lstrip('+').split(':')[-1]
            dst = dst[len('refs/heads/'):] if dst.startswith('refs/heads/') else dst
            if dst in PROTECTED_BRANCHES or (dst == 'HEAD' and branch() in PROTECTED_BRANCHES):
                return f'git push to {dst}: master and pointer-beta only move through release.yml.'
        if not refs and branch() in PROTECTED_BRANCHES:
            return 'git push from master/pointer-beta: only release.yml moves them.'
        for r in refs:
            dst = r.lstrip('+').split(':')[-1].removeprefix('refs/heads/')
            if dst == LANDING or (dst == 'HEAD' and branch() == LANDING):
                return LAND_MSG
        if not refs and branch() == LANDING:
            return LAND_MSG
    if sub == 'commit':
        flags = [a for a in rest if a.startswith('-')]
        if any(a == '--all' or (not a.startswith('--') and 'a' in short_flags(a, 'mFCcu')) for a in flags) or \
                any(p in ('.', './') for p in positionals(rest, ('-m', '-F', '-C', '-c', '-u', '--message', '--file', '--author', '--date'))):
            return 'git commit -a / . stages every tracked change. git add the named files, then commit.'
    if sub == 'add':
        flags = [a for a in rest if a.startswith('-')]
        if any(a == '--all' or (not a.startswith('--') and 'A' in a) for a in flags) or \
                any(p in ('.', './', ':/', '*') for p in positionals(rest)):
            return 'git add -A / . / --all stages everything (untracked bugs/, keys). Name the files.'
    return None


def check_gh(args):
    if not args:
        return None
    if args[0] == 'auth':
        return 'gh auth: agents must not switch or change the owner\'s GitHub login.'
    if args[0] == 'repo' and len(args) > 1 and args[1] in ('edit', 'delete', 'rename', 'archive'):
        return f'gh repo {args[1]} changes repository settings (owner only).'
    if args[0] == 'pr' and args[1:2] == ['merge']:
        if '--admin' in args:
            return 'gh pr merge --admin bypasses the required checks and review.'
        if '--auto' not in args:
            return 'gh pr merge needs --auto: it waits for the checks and the owner\'s review.'
    if args[0] == 'pr' and args[1:2] == ['review'] and any(
            a == '--approve' or (a.startswith('-') and not a.startswith('--') and 'a' in a[1:]) for a in args[2:]):
        return 'gh pr review --approve: approving is the owner\'s job.'
    if args[0] == 'api':
        rest, method, has_body = args[1:], 'GET', False
        for j, a in enumerate(rest):
            if a in ('-X', '--method') and j + 1 < len(rest):
                method = rest[j + 1].upper()
            elif a.startswith('--method='):
                method = a.split('=', 1)[1].upper()
            elif a.startswith('-X') and len(a) > 2:
                method = a[2:].upper()
            elif a in ('-f', '-F', '--field', '--raw-field', '--input') or a.startswith(('-f', '-F', '--field=', '--raw-field=', '--input=')):
                has_body = True
        path = (positionals(rest, ('-X', '--method', '-f', '-F', '--field', '--raw-field', '-H', '--header', '-q', '--jq',
                                   '--input', '--hostname', '-t', '--template', '--cache')) or [''])[0].lstrip('/')
        if method != 'GET' or has_body or path.startswith('graphql'):
            return 'gh api is read-only for agents: no -X/--method other than GET, no -f/-F/--field/--input, no graphql.'
    return None


def check_firebase(args):
    pos = positionals(args, ('--project', '-P', '--only', '--except', '-m', '--message', '--config', '-c'))
    cmd = pos[0] if pos else ''
    if cmd.startswith(('emulators:', 'setup:emulators:')) or cmd in ('help', 'login:list', 'projects:list') or \
            (not pos and any(a in ('--version', '-V') for a in args)):
        return None
    return 'firebase is limited to emulators:*, setup:emulators:*, --version, help, login:list, projects:list; deploys are the owner\'s.'


def check_wrangler(args):
    pos = positionals(args)
    if pos[:1] in (['dev'], ['types'], ['whoami']) or (pos[:1] == ['deploy'] and '--dry-run' in args) or \
            (not pos and any(a in ('--version', '-v') for a in args)):
        return None
    return 'wrangler is limited to dev, deploy --dry-run, types, whoami, --version; deploys and secrets are the owner\'s.'


def check_format(args):
    pos = positionals(args, ('-o', '--output', '-l', '--line-length'))
    if pos[:1] != ['format']:
        return None
    if '--output=none' in args or any(a in ('-o', '--output') and args[j + 1:j + 2] == ['none'] for j, a in enumerate(args)):
        return None
    paths = [norm(p) for p in pos[1:]]
    leg = legacy_files()
    # a path hits a legacy file when it is that file, a directory above it, or a glob matching it
    if not paths or any(p == '.' or any(l == p or l.startswith(p + '/') or fnmatch.fnmatch(l, p) for l in leg) for p in paths):
        return 'dart format on a directory holding a legacy file (lib/, lib/features, test/settings, .) or on one rewrites it wholesale. Name only new files you created.'
    return None


def _match(s, i):
    """Index of the ')' that closes the body starting at s[i] (len(s) if unbalanced); respects quotes."""
    q = None
    while i < len(s):
        c = s[i]
        if q == "'":
            q = None if c == "'" else q
        elif c == '\\':
            i += 1
        elif c == "'" and q is None:
            q = "'"
        elif c == '"':
            q = None if q else '"'
        elif (c == '$' and s[i + 1:i + 2] == '(') or (q is None and c == '('):
            i = _match(s, i + 2 if c == '$' else i + 1)
        elif c == ')' and q is None:
            return i
        i += 1
    return i


def subshells(s):
    """Bodies of the outermost $( ), backtick, <( ), >( ) and bare ( ) groups; nested ones surface on recursion."""
    out, i, q = [], 0, None
    while i < len(s):
        c = s[i]
        if q == "'":
            q = None if c == "'" else q
        elif c == '\\':
            i += 1
        elif c == "'" and q is None:
            q = "'"
        elif c == '"':
            q = None if q else '"'
        elif c == '`':
            j = s.find('`', i + 1)
            j = len(s) if j < 0 else j
            out.append(s[i + 1:j])
            i = j
        elif (c == '$' and s[i + 1:i + 2] == '(') or (q is None and c == '('):
            st = i + 2 if c == '$' else i + 1
            j = _match(s, st)
            out.append(s[st:j])
            i = j
        i += 1
    return out


def check_segment(seg, branch, depth=0):
    while seg and (re.match(r'^[A-Za-z_][A-Za-z0-9_]*=', seg[0]) or os.path.basename(seg[0]) in WRAPPERS):
        if seg[0].startswith('GIT_CONFIG'):
            return 'GIT_CONFIG_* overrides git settings (hooks); do not set it.'
        w = os.path.basename(seg[0])
        seg = seg[1:]
        if w not in WRAPPERS:
            continue
        while seg and seg[0].startswith('-') and seg[0] != '--':  # the wrapper's own flags
            f = seg[0]
            takes = not f.startswith('--') and f[-1:] in WRAPPER_VALUE_FLAGS.get(w, '') and len(f) > 1
            seg = seg[2:] if takes else seg[1:]
        if seg and seg[0] == '--':
            seg = seg[1:]
    if not seg:
        return None
    cmd, args = os.path.basename(seg[0]), seg[1:]
    if cmd == 'export' and any(a.startswith('GIT_CONFIG') for a in args):
        return 'GIT_CONFIG_* overrides git settings (hooks); do not set it.'
    if cmd in ('bash', 'sh', 'zsh', 'dash', 'ksh', 'eval') and depth < 3:
        inner = ' '.join(args) if cmd == 'eval' else None
        for j, a in enumerate(args):  # -c, or a cluster such as -xc / -lc
            if a.startswith('-') and not a.startswith('--') and 'c' in a[1:] and j + 1 < len(args):
                inner = args[j + 1]
                break
        if inner:
            return check_command(inner, branch, depth + 1)
    # `npx wrangler deploy`, `pnpm dlx firebase ...`: find the tool in the first words.
    for k, t in enumerate(seg[:4]):
        b = os.path.basename(t).split('@')[0]
        tail = seg[k + 1:]
        r = (check_git(tail, branch) if b == 'git' else check_gh(tail) if b == 'gh' else
             check_firebase(tail) if b in ('firebase', 'firebase-tools') else check_wrangler(tail) if b == 'wrangler' else
             check_format(tail) if b in ('dart', 'flutter') else None)
        if r:
            return r
        if k == 0 and b not in ('npx', 'bunx', 'pnpx', 'pnpm', 'yarn', 'npm', 'dlx', 'exec'):
            break
    # Writing a protected file, or touching a secret, from the shell.
    toks = [t for t in seg if not t.startswith('-')]
    if any(matches(t, SENSITIVE) for t in toks):
        return 'That path holds secrets or service-account keys; do not read or touch it.'
    # Write targets: the token after > / >>, and every argument of a writer command (tee, mv, rm, sed -i, ...).
    targets = [seg[k + 1] for k, t in enumerate(seg[:-1]) if t in ('>', '>>')]
    if cmd in WRITERS or (cmd in ('sed', 'perl') and any(a.startswith('-') and 'i' in a.split('=')[0][1:] for a in args)) or (
            cmd == 'git' and 'checkout' in args):
        targets += toks
    if any(matches(t, NO_EDIT) for t in targets):
        return 'That file is guarded (.githooks, .claude/settings.json, .agents/hooks.json, tools/hooks, pointer.toml): the owner edits it.'
    return None


def check_command(cmd, branch, depth=0):
    for s in subshells(cmd):
        if s.strip() and depth < 3 and not s.lstrip().startswith('cat <<'):
            r = check_command(s, branch, depth + 1)
            if r:
                return r
    for seg in segments(cmd):
        r = check_segment(seg, branch, depth)
        if r:
            return r
    return None


def check(tool, inp, branch=current_branch, cwd=None, changed_files=None):
    if branch is current_branch and cwd:
        branch = lambda: current_branch(cwd)  # noqa: E731
    if tool == 'Bash':
        return check_command(inp.get('command', ''), branch)
    path = inp.get('file_path') or inp.get('notebook_path') or ''
    if not path:
        return None
    if matches(path, SENSITIVE):
        return 'That path holds secrets or service-account keys; do not read or edit it.'
    if tool in ('Edit', 'Write', 'MultiEdit', 'NotebookEdit'):
        if matches(path, NO_EDIT):
            return 'That file is guarded (.githooks, .claude/settings.json, .agents/hooks.json, tools/hooks, pointer.toml): the owner edits it.'
        return check_flow_prereg(path, cwd=cwd, changed_files=changed_files)
    return None


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return 0
    reason = check(data.get('tool_name', ''), data.get('tool_input') or {})
    if reason:
        print(f'Blocked by tools/hooks/claude_guard.py: {reason}', file=sys.stderr)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main())
