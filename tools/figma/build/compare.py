#!/usr/bin/env python3
"""Compare the app's PNG with the Figma PNG of the same frame.

  compare.py app.png figma.png [out.png] [--thr 40] [--top 8]   # prints JSON
  compare.py --selftest

Prints the share of pixels that differ clearly (largest channel difference
above --thr), the boxes of the largest differences (8 px blocks, joined), and
writes one picture: app | figma | app with the differences boxed in red.
A Figma picture of another size is scaled to the app's size (reported).
"""
import json, os, sys, tempfile
from PIL import Image, ImageChops, ImageDraw

BLOCK = 8


def compare(app_path, fig_path, out_path=None, thr=40, top=8):
    a = Image.open(app_path).convert("RGB")
    f = Image.open(fig_path).convert("RGB")
    scaled = f.size != a.size
    if scaled:
        f = f.resize(a.size, Image.LANCZOS)
    r, g, b = ImageChops.difference(a, f).split()
    m = ImageChops.lighter(ImageChops.lighter(r, g), b).point(lambda v: 255 if v > thr else 0)
    w, h = a.size
    px = m.load()
    total = 0
    bw, bh = (w + BLOCK - 1) // BLOCK, (h + BLOCK - 1) // BLOCK
    cell = [[False] * bw for _ in range(bh)]
    for y in range(h):
        for x in range(w):
            if px[x, y]:
                total += 1
                cell[y // BLOCK][x // BLOCK] = True
    seen = [[False] * bw for _ in range(bh)]
    boxes = []
    for cy in range(bh):
        for cx in range(bw):
            if cell[cy][cx] and not seen[cy][cx]:
                stack, n, x0, y0, x1, y1 = [(cx, cy)], 0, cx, cy, cx, cy
                seen[cy][cx] = True
                while stack:
                    x, y = stack.pop()
                    n += 1
                    x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
                    for dx in (-1, 0, 1):
                        for dy in (-1, 0, 1):
                            nx, ny = x + dx, y + dy
                            if 0 <= nx < bw and 0 <= ny < bh and cell[ny][nx] and not seen[ny][nx]:
                                seen[ny][nx] = True
                                stack.append((nx, ny))
                boxes.append({"x": x0 * BLOCK, "y": y0 * BLOCK, "w": (x1 - x0 + 1) * BLOCK, "h": (y1 - y0 + 1) * BLOCK, "blocks": n})
    boxes = sorted(boxes, key=lambda q: -q["blocks"])[:top]
    if out_path:
        marked = a.copy()
        d = ImageDraw.Draw(marked)
        for q in boxes:
            d.rectangle([q["x"], q["y"], q["x"] + q["w"], q["y"] + q["h"]], outline=(255, 0, 0), width=2)
        sheet = Image.new("RGB", (w * 3 + 20, h), (255, 255, 255))
        sheet.paste(a, (0, 0))
        sheet.paste(f, (w + 10, 0))
        sheet.paste(marked, (2 * w + 20, 0))
        sheet.save(out_path)
    return {"size": [w, h], "scaled_figma": scaled, "differ_share": round(total / float(w * h), 4), "boxes": boxes}


def selftest():
    d = tempfile.mkdtemp()

    def save(img, n):
        p = os.path.join(d, n + ".png")
        img.save(p)
        return p

    a = Image.new("RGB", (100, 80), (255, 255, 255))
    f = a.copy()
    same = compare(save(a, "a"), save(f, "f"))
    assert same["differ_share"] == 0 and same["boxes"] == [], same
    ImageDraw.Draw(f).rectangle([16, 16, 47, 31], fill=(0, 0, 0))  # 32 x 16 = 512 of 8000 px
    res = compare(save(a, "a"), save(f, "f"), os.path.join(d, "o.png"))
    assert abs(res["differ_share"] - 512 / 8000.0) < 1e-4, res
    assert len(res["boxes"]) == 1 and res["boxes"][0]["x"] == 16 and res["boxes"][0]["y"] == 16, res
    assert Image.open(os.path.join(d, "o.png")).size == (320, 80)
    print("selftest ok")


if __name__ == "__main__":
    args = sys.argv[1:]
    if args == ["--selftest"]:
        selftest()
        sys.exit(0)
    thr = int(args[args.index("--thr") + 1]) if "--thr" in args else 40
    top = int(args[args.index("--top") + 1]) if "--top" in args else 8
    pos = [x for i, x in enumerate(args) if not x.startswith("--") and (i == 0 or args[i - 1] not in ("--thr", "--top"))]
    if len(pos) < 2:
        sys.exit(__doc__)
    print(json.dumps(compare(pos[0], pos[1], pos[2] if len(pos) > 2 else None, thr, top)))
