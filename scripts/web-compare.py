#!/usr/bin/env python3
"""Compares a window of the web history with the same window in the app.

    scripts/web-compare.py 18 12 0.9          one window (chapter, event, moment 0…1)
    scripts/web-compare.py 18 12              that window at 0.1, 0.35, 0.6 and 0.9
    scripts/web-compare.py --all [0.9]        every window, a line each, worst first
    scripts/web-compare.py --scene 13 0 0.6   the whole desktop at a moment (needs build/web-ref/scene/13-00@0.60.png)
    scripts/web-compare.py --ui 13 0 0.5      the desktop with the timeline and search bar (build/web-ref/ui/…)
    scripts/web-compare.py --setup 3 0 0.6    the Setup Assistant's window (build/web-ref/setup/…)
    scripts/web-compare.py --view NAME 'JSON args' W H path/to/reference.png   any view in P.views against any picture

Needs the app's pictures (build/web-ref/art, from `OPTICON_WEB_EXPORT=1 swift test --filter
WebExportTests/testRenderReference`) and the screenshot tool (build/webshot, from scripts/webshot.swift).
Writes build/web-cmp/<chapter>-<event>@<t>.png: the app | the web | where they differ, and prints the
mean difference (0…255) and the share of pixels that differ visibly."""
import json, re, subprocess, sys, pathlib
import io
from PIL import Image, ImageChops, ImageCms

srgb = ImageCms.createProfile('sRGB')
def load(path):
    """A picture in sRGB, whatever profile it was saved with."""
    im = Image.open(path); icc = im.info.get('icc_profile'); im = im.convert('RGB')
    return ImageCms.profileToProfile(im, ImageCms.ImageCmsProfile(io.BytesIO(icc)), srgb) if icc else im

root = pathlib.Path(__file__).resolve().parent.parent
ref, out, web = root / "build/web-ref/art", root / "build/web-cmp", root / "build/web-shot/art"
out.mkdir(parents=True, exist_ok=True); web.mkdir(parents=True, exist_ok=True)
src = (root / "web/prologue/data/prologue-data.js").read_text()
data = json.loads(src[src.index("P.data = ") + 9:].rstrip().rstrip(";"))

def compare(url, w, h, reference, name, label, quiet=False):
    (out / name).parent.mkdir(parents=True, exist_ok=True); (web.parent / name).parent.mkdir(parents=True, exist_ok=True)
    shot = web.parent / name
    r = subprocess.run([str(root / "build/webshot"), url, str(int(w)), str(int(h)), str(shot)], cwd=root, capture_output=True, text=True)
    if r.stderr.strip() and not quiet: print(r.stderr.strip())
    if not pathlib.Path(reference).exists(): print("no reference", reference); return None
    A = load(reference); B = load(shot)
    if B.size != A.size: B = B.resize(A.size)
    d = ImageChops.difference(A, B)
    px = list(d.convert("L").tobytes()); n = len(px)
    mean = sum(px) / n; share = sum(1 for v in px if v > 24) / n
    sheet = Image.new("RGB", (A.width * 3 + 20, A.height), (255, 0, 255))
    sheet.paste(A, (0, 0)); sheet.paste(B, (A.width + 10, 0)); sheet.paste(d.point(lambda v: min(255, v * 4)), (A.width * 2 + 20, 0))
    sheet.save(out / name)
    if not quiet: print(f"{name}  {label:<18} mean {mean:5.2f}  differing {share * 100:5.1f}%   {out / name}")
    return mean, share, label, name

def one(c, e, t, quiet=False):
    a = data["artifacts"][str(c)][str(e)]
    name = "art/%02d-%02d@%.2f.png" % (c, e, t)
    return compare(f"web/prologue/artifact.html?c={c}&e={e}&t={t}&scheme=dark", a["size"][0], a["size"][1], ref / ("%02d-%02d@%.2f.png" % (c, e, t)), name, a["case"], quiet)

args = sys.argv[1:]
if args and args[0] == "--all":
    t = float(args[1]) if len(args) > 1 else 0.9
    rows = []
    for c in sorted(data["artifacts"], key=int):
        for e in sorted(data["artifacts"][c], key=int):
            r = one(int(c), int(e), t, quiet=True)
            if r: rows.append(r)
    for mean, share, case, name in sorted(rows, reverse=True):
        print(f"{name}  {case:<18} mean {mean:5.2f}  differing {share * 100:5.1f}%")
elif args and args[0] in ("--scene", "--ui", "--setup"):
    kind = args[0][2:]; c, e, f = int(args[1]), int(args[2]), float(args[3]) if len(args) > 3 else (0.5 if kind == "ui" else 0.6)
    name = "%s/%02d-%02d@%.2f.png" % (kind, c, e, f)
    if kind == "setup":
        import urllib.parse
        compare("web/prologue/artifact.html?view=setupAssistant&w=660&h=480&scheme=dark&args=" + urllib.parse.quote(json.dumps([c, e, f])), 660, 480, root / "build/web-ref" / name, name, kind)
    else:
        compare(f"web/prologue/index.html?c={c}&e={e}&lu={f}&scheme=dark" + ("&bare=1" if kind == "scene" else ""), 1440, 900, root / "build/web-ref" / name, name, kind)
elif args and args[0] == "--view":
    import urllib.parse
    w, h = int(args[3]), int(args[4])
    compare(f"web/prologue/artifact.html?view={args[1]}&w={w}&h={h}&scheme=dark&args=" + urllib.parse.quote(args[2]), w, h, args[5], "view/" + args[1] + ".png", args[1])
elif len(args) >= 2:
    for t in ([float(args[2])] if len(args) > 2 else [0.1, 0.35, 0.6, 0.9]): one(int(args[0]), int(args[1]), t)
else:
    print(__doc__)
