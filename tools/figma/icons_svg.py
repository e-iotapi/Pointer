#!/usr/bin/env python3
"""Draw every icon used in the trees as a 24x24 SVG from the Flutter SDK's MaterialIcons font.

usage: icons_svg.py <trees folder> <out folder>   (writes <out>/<name>.svg and <out>/icons.json)
"""
import json, os, re, shutil, subprocess, sys
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen


def flutter_root():
    root = os.environ.get('FLUTTER_ROOT')
    if root:
        return root
    exe = shutil.which('flutter')
    if not exe:
        sys.exit('flutter not found: set FLUTTER_ROOT')
    return os.path.dirname(os.path.dirname(os.path.realpath(exe)))


def icon_names(src):
    """codepoint -> name from icons.dart; an entry may span lines (matchTextDirection)."""
    names = {}
    for m in re.finditer(r"static const IconData (\w+) = IconData\(\s*0x([0-9a-fA-F]+)", src):
        names.setdefault(int(m.group(2), 16), m.group(1))
    return names


def icon_aliases(src):
    """name -> codepoint for every IconData in icons.dart (aliases share a codepoint)."""
    return {m.group(1): int(m.group(2), 16) for m in re.finditer(r"static const IconData (\w+) = IconData\(\s*0x([0-9a-fA-F]+)", src)}


def pick_names(src, used):
    """codepoint -> (name, also). The name lib uses wins (alphabetically first if lib uses two); else the first in icons.dart."""
    first, al = icon_names(src), icon_aliases(src)
    by_cp = {}
    for n in sorted(used):
        if n in al:
            by_cp.setdefault(al[n], []).append(n)
    return {cp: ((by_cp[cp][0], by_cp[cp][1:]) if cp in by_cp else (name, [])) for cp, name in first.items()}


def wanted_cps(tree_cps, used, aliases):
    """Codes in the rendered trees plus every code lib uses by name."""
    return sorted(set(tree_cps) | {aliases[n] for n in used if n in aliases})


def lib_icon_uses(repo):
    """Every `Icons.x` name used in git-tracked lib/ dart files."""
    files = subprocess.check_output(['git', 'ls-files', 'lib'], cwd=repo, text=True).split()
    used = set()
    for f in files:
        if f.endswith('.dart'):
            with open(os.path.join(repo, f)) as fh:
                used.update(re.findall(r'\bIcons\.(\w+)', fh.read()))
    return used


def codepoints(folder):
    found = set()

    def walk(n):
        cp = (n.get('icon') or {}).get('cp')
        if cp is not None:
            found.add(int(cp, 0) if isinstance(cp, str) else int(cp))
        for c in n.get('c', []):
            walk(c)

    for f in sorted(os.listdir(folder)):
        if f.endswith('.json'):
            with open(os.path.join(folder, f)) as fh:
                walk(json.load(fh))
    return sorted(found)


def main(trees, out):
    root = flutter_root()
    font = TTFont(os.path.join(root, 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'))
    with open(os.path.join(root, 'packages/flutter/lib/src/material/icons.dart')) as fh:
        src = fh.read()
    repo = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
    used = lib_icon_uses(repo)
    picked = pick_names(src, used)
    al = icon_aliases(src)
    for n in sorted(used - set(al)):
        print(f'warning: Icons.{n} is not in icons.dart', file=sys.stderr)
    wanted = wanted_cps(codepoints(trees), used, al)
    cmap, gs, em = font.getBestCmap(), font.getGlyphSet(), font['head'].unitsPerEm
    s = 24 / em
    os.makedirs(out, exist_ok=True)
    rows = []
    for cp in wanted:
        name, also = picked.get(cp, (f'{cp:x}', []))
        glyph = cmap.get(cp)
        file = None
        if glyph:
            pen = SVGPathPen(gs)
            gs[glyph].draw(TransformPen(pen, (s, 0, 0, -s, 0, 24)))  # font y is up
            file = f'{name}.svg'
            with open(os.path.join(out, file), 'w') as fh:
                fh.write(f'<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path fill="#000" d="{pen.getCommands()}"/></svg>\n')
        else:
            print(f'warning: no glyph for 0x{cp:x}', file=sys.stderr)
        rows.append({'cp': cp, 'name': name, 'also': also, 'file': file})
    with open(os.path.join(out, 'icons.json'), 'w') as fh:
        json.dump(rows, fh, indent=1)
    print(f'{len(rows)} icons -> {out}')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
