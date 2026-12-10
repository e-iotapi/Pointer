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
SENSITIVE = ['sensitive_data_NO_COMMIT/*', '*/sensitive_data_NO_COMMIT/*', '*service-account*.json', '*firebase-adminsdk*.json']
NO_EDIT = ['.githooks/*', '.claude/settings.json', 'tools/hooks/*', 'pointer.toml']  # not ratchet.toml, debts.toml, docs/annotations.toml: agents edit those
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


def current_branch():
    r = subprocess.run(['git', 'symbolic-ref', '--short', '-q', 'HEAD'], cwd=ROOT, capture_output=True, text=True)
    return r.stdout.strip()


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
    if args[0] == 'pr' and 'merge' in args[1:2] and any(a == '--admin' for a in args):
        return 'gh pr merge --admin bypasses the required checks and review.'
    if args[0] == 'api':
        rest, method, has_body = args[1:], None, False
        for j, a in enumerate(rest):
            if a in ('-X', '--method') and j + 1 < len(rest):
                method = rest[j + 1].upper()
            elif a.startswith('--method='):
                method = a.split('=', 1)[1].upper()
            elif a.startswith('-X') and len(a) > 2:
                method = a[2:].upper()
            elif a in ('-f', '-F', '--field', '--raw-field', '--input') or a.startswith(('-f', '-F', '--field=', '--raw-field=')):
                has_body = True
        method = method or ('POST' if has_body else 'GET')
        path = (positionals(rest, ('-X', '--method', '-f', '-F', '--field', '--raw-field', '-H', '--header', '-q', '--jq',
                                   '--input', '--hostname', '-t', '--template', '--cache')) or [''])[0].lstrip('/')
        if method != 'GET' and re.search(r'rulesets|protection', path):
            return 'gh api on rulesets or branch protection changes who can merge (owner only).'
        if method in ('PATCH', 'PUT', 'DELETE') and path.startswith('repos/'):
            return f'gh api {method} repos/... changes repository settings (owner only).'
    return None


def check_firebase(args):
    pos = positionals(args, ('--project', '-P', '--only', '--except', '-m', '--message', '--config', '-c'))
    if not pos or pos[0] != 'deploy':
        return None
    proj = None
    for j, a in enumerate(args):
        if a in ('--project', '-P') and j + 1 < len(args):
            proj = args[j + 1]
        elif a.startswith('--project='):
            proj = a.split('=', 1)[1]
    if proj is None or proj in PROD_PROJECTS:
        return 'firebase deploy to the default/prod project is the owner\'s. Use --project staging.'
    return None


def check_wrangler(args):
    pos = positionals(args)
    if pos[:1] in (['deploy'], ['publish'], ['secret']) or pos[:2] == ['pages', 'deploy']:
        return 'wrangler deploy/secret touches production; the Worker and Pages are deployed by the owner.'
    return None


def check_format(args):
    pos = positionals(args)
    if pos[:1] != ['format']:
        return None
    paths = [norm(p) for p in pos[1:]]
    if not paths or any(p in ('.', 'lib') or p in set(legacy_files()) for p in paths):
        return 'dart format on lib/, the whole repo or a legacy file rewrites legacy files wholesale. Name only new files you created.'
    return None


def check_segment(seg, branch, depth=0):
    while seg and (re.match(r'^[A-Za-z_][A-Za-z0-9_]*=', seg[0]) or os.path.basename(seg[0]) in WRAPPERS):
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
    if cmd in ('bash', 'sh', 'zsh', 'eval') and depth < 3:
        inner = args[args.index('-c') + 1] if '-c' in args and args.index('-c') + 1 < len(args) else ' '.join(args) if cmd == 'eval' else None
        if inner:
            return check_command(inner, branch, depth + 1)
    # `npx wrangler deploy`, `pnpm dlx firebase ...`: find the tool in the first words.
    for k, t in enumerate(seg[:4]):
        b = os.path.basename(t)
        tail = seg[k + 1:]
        r = (check_git(tail, branch) if b == 'git' else check_gh(tail) if b == 'gh' else
             check_firebase(tail) if b == 'firebase' else check_wrangler(tail) if b == 'wrangler' else
             check_format(tail) if b in ('dart', 'flutter') else None)
        if r:
            return r
        if k == 0 and b not in ('npx', 'bunx', 'pnpx', 'pnpm', 'yarn', 'npm', 'dlx', 'exec'):
            break
    # Writing a protected file, or touching a secret, from the shell.
    toks = [t for t in seg if not t.startswith('-')]
    if any(matches(t, SENSITIVE) for t in toks):
        return 'That path holds secrets or service-account keys; do not read or touch it.'
    writes = cmd in WRITERS or any(t in ('>', '>>') for t in seg) or (cmd in ('sed', 'perl') and any(
        a.startswith('-') and 'i' in a.split('=')[0][1:] for a in args)) or (cmd == 'git' and 'checkout' in args)
    if writes and any(matches(t, NO_EDIT) for t in toks):
        return 'That file is guarded (.githooks, .claude/settings.json, tools/hooks, pointer.toml): the owner edits it.'
    return None


def check_command(cmd, branch, depth=0):
    for inner in re.findall(r'\$\(([^()]*)\)|`([^`]*)`', cmd):
        for s in inner:
            if s and depth < 3 and not s.lstrip().startswith('cat <<'):
                r = check_command(s, branch, depth + 1)
                if r:
                    return r
    for seg in segments(cmd):
        r = check_segment(seg, branch, depth)
        if r:
            return r
    return None


def check(tool, inp, branch=current_branch):
    if tool == 'Bash':
        return check_command(inp.get('command', ''), branch)
    path = inp.get('file_path') or inp.get('notebook_path') or ''
    if not path:
        return None
    if matches(path, SENSITIVE):
        return 'That path holds secrets or service-account keys; do not read or edit it.'
    if tool in ('Edit', 'Write', 'MultiEdit', 'NotebookEdit') and matches(path, NO_EDIT):
        return 'That file is guarded (.githooks, .claude/settings.json, tools/hooks, pointer.toml): the owner edits it.'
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
