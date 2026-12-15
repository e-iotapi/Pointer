#!/usr/bin/env python3
"""Draw every icon used in the trees as a 24x24 SVG from the Flutter SDK's MaterialIcons font.

usage: icons_svg.py <trees folder> <out folder>   (writes <out>/<name>.svg and <out>/icons.json)
"""
import json, os, re, shutil, sys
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
    names = icon_names(src)
    cmap, gs, em = font.getBestCmap(), font.getGlyphSet(), font['head'].unitsPerEm
    s = 24 / em
    os.makedirs(out, exist_ok=True)
    rows = []
    for cp in codepoints(trees):
        name = names.get(cp, f'{cp:x}')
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
        rows.append({'cp': cp, 'name': name, 'file': file})
    with open(os.path.join(out, 'icons.json'), 'w') as fh:
        json.dump(rows, fh, indent=1)
    print(f'{len(rows)} icons -> {out}')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
