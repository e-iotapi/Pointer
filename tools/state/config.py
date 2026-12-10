#!/usr/bin/env python3
"""Read and validate pointer.toml, ratchet.toml, docs/annotations.toml, debts.toml.  get <dotted.key> | codeowners | check."""
import glob
import json
import os
import re
import sys
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

REQUIRED = {  # section -> {key: type}
    'project': {'name': str, 'description': str, 'campuses': list, 'staging_url': str, 'prod_paths': dict},
    'channels': {'dev': str, 'beta': str, 'stable': str, 'promotion': list},
    'toolchain': {'flutter': str, 'java': str},
    'budget': {'spark_daily_reads': int, 'spark_daily_writes': int},
    'repo': {'dev_only': list, 'legacy': list, 'forbidden': list, 'allowed': list, 'protected': list},
    'analyzer': {'baseline': list},
    'deploy': {'staging': str, 'site': str, 'prod_rules_indexes_worker': str},
    'github': {'owner': str, 'locked_paths': list},
    'test_ratchet': {'allow_removed': list},
    'ratchet': dict,
    'docs': {'caps': dict, 'commands': list, 'annotations': dict},
    'debts': list,
    'features_in_progress': list,
}
# file -> top-level keys it owns (owner policy / agent-edited baselines / doc facts / debts).
FILES = {
    'pointer.toml': {'project', 'channels', 'toolchain', 'budget', 'repo', 'deploy', 'release', 'github', 'test_ratchet', 'docs'},
    'ratchet.toml': {'ratchet', 'analyzer'},
    'docs/annotations.toml': {'docs'},
    'debts.toml': {'debts', 'features_in_progress'},
}


def read_toml(root, name):
    with open(os.path.join(root, name), 'rb') as f:
        return tomllib.load(f)


def merge(a, b):
    for k, v in b.items():
        a[k] = merge(a[k], v) if isinstance(v, dict) and isinstance(a.get(k), dict) else v
    return a


def load(root=ROOT):
    cfg = {}
    for name in FILES:
        merge(cfg, read_toml(root, name))
    return cfg


def codeowner_pattern(path):
    p = path.replace(' ', '\\ ')
    if p.endswith('/**'):
        p = p[:-3] + '/'  # a directory pattern already covers everything below it
    return '/' + p


def codeowners(cfg):
    g = cfg['github']
    return ''.join(f"{codeowner_pattern(p)} @{g['owner']}\n" for p in g['locked_paths'])


def dev_only(root):
    """Word list of DEV_ONLY in release.yml (the indented block after `DEV_ONLY: >-`)."""
    with open(os.path.join(root, '.github/workflows/release.yml')) as f:
        lines = f.read().splitlines()
    for i, l in enumerate(lines):
        if re.match(r'\s*DEV_ONLY:', l):
            indent = len(l) - len(l.lstrip())
            words = []
            for b in lines[i + 1:]:
                if not b.strip() or len(b) - len(b.lstrip()) <= indent:
                    break
                words += b.split()
            return words
    return None


def check_schema(cfg):
    out = []
    for sec, spec in REQUIRED.items():
        if sec not in cfg:
            out.append(f'missing section/key: {sec}')
        elif isinstance(spec, type):
            if not isinstance(cfg[sec], spec):
                out.append(f'{sec}: expected {spec.__name__}')
        else:
            for k, t in spec.items():
                if k not in cfg[sec]:
                    out.append(f'missing key: {sec}.{k}')
                elif not isinstance(cfg[sec][k], t):
                    out.append(f'{sec}.{k}: expected {t.__name__}')
    return out


def check_flutter_pins(cfg, root):
    want = cfg['toolchain']['flutter']
    out = []
    for f in sorted(glob.glob(os.path.join(root, '.github/workflows/*.yml'))):
        with open(f) as fh:
            lines = fh.read().splitlines()
        for i, l in enumerate(lines):
            if 'subosito/flutter-action' not in l:
                continue
            m = None
            for b in lines[i + 1:i + 8]:  # the step's `with:` block
                if re.match(r'\s*-\s', b):
                    break
                m = m or re.match(r'\s*flutter-version:\s*[\'"]?([^\'"\s#]+)', b)
            name = os.path.relpath(f, root)
            if not m:
                out.append(f'{name}:{i + 1}: flutter-action has no flutter-version (want {want})')
            elif m.group(1) != want:
                out.append(f'{name}:{i + 1}: flutter-version {m.group(1)} != {want}')
    return out


def check_node_pins(cfg, root):
    want = cfg['toolchain']['node']
    out = []
    for f in sorted(glob.glob(os.path.join(root, '.github/workflows/*.yml'))):
        with open(f) as fh:
            for i, l in enumerate(fh.read().splitlines()):
                m = re.match(r'\s*node-version:\s*[\'"]?([^\'"\s#]+)', l)
                if m and m.group(1) != want:
                    out.append(f'{os.path.relpath(f, root)}:{i + 1}: node-version {m.group(1)} != {want}')
    return out


def check_dev_only(cfg, root):
    got = dev_only(root)
    if got is None:
        return ['release.yml: DEV_ONLY not found']
    if got != cfg['repo']['dev_only']:
        return [f"[repo].dev_only differs from release.yml DEV_ONLY: {sorted(set(got) ^ set(cfg['repo']['dev_only']))}"]
    return []


def check_codeowners(cfg, root):
    p = os.path.join(root, '.github/CODEOWNERS')
    if not os.path.exists(p):
        return ['.github/CODEOWNERS missing']
    with open(p) as f:
        same = f.read() == codeowners(cfg)
    return [] if same else ['.github/CODEOWNERS differs from `config.py codeowners`']


def check_debts(cfg):
    ids = [d.get('id') for d in cfg['debts']]
    return [f'debts.toml: duplicate debt id {i}' for i in sorted({i for i in ids if ids.count(i) > 1})]


def check_files(root):
    """Each file parses and holds only its own top-level keys (so a baseline cannot hide in the owner file)."""
    out = []
    for name, keys in FILES.items():
        try:
            data = read_toml(root, name)
            got = set(data)
        except (OSError, tomllib.TOMLDecodeError) as e:
            out.append(f'{name}: {e}')
            continue
        out += [f'{name}: key {k} belongs in {next(n for n, ks in FILES.items() if k in ks and n != name)}'
                for k in sorted(got - keys) if any(k in ks for ks in FILES.values())]
        out += [f'{name}: unknown top-level key {k}' for k in sorted(got - keys) if not any(k in ks for ks in FILES.values())]
        want = {'pointer.toml': {'caps'}, 'docs/annotations.toml': {'commands', 'annotations'}}.get(name)
        if want is not None and set(data.get('docs', {})) != want:
            out.append(f'{name}: [docs] must hold exactly {sorted(want)}, has {sorted(data.get("docs", {}))}')
    return out


def check(root=ROOT):
    out = check_files(root)
    if out:
        return out
    cfg = load(root)
    out = check_schema(cfg)
    if out:
        return out
    return check_debts(cfg) + check_flutter_pins(cfg, root) + check_node_pins(cfg, root) + check_dev_only(cfg, root) + check_codeowners(cfg, root)


def main(argv):
    cmd = argv[1] if len(argv) > 1 else ''
    if cmd == 'get' and len(argv) == 3:
        v = load()
        for k in argv[2].split('.'):
            v = v[k]
        print(json.dumps(v))
    elif cmd == 'codeowners':
        sys.stdout.write(codeowners(load()))
    elif cmd == 'check':
        problems = check()
        print('\n'.join(problems))
        return 1 if problems else 0
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
