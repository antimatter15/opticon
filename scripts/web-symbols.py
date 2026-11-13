#!/usr/bin/env python3
"""Lists the symbol files the web history actually uses, in web/prologue/sym-used.txt (one "name@weight.svg" a line; ".png" for the few kept as pictures).
scripts/web-deploy.sh publishes only those, not everything the app's symbol export made (web/prologue/sym: 355
symbols in 9 weights each).

Two ways of finding them, and the list is both together:
  - drawing everything (scripts/web-symbols.js, in a page with build/webshot) and noting what's asked for;
  - reading the scripts for P.Sym('name', {weight: '…'}) written out in full, in case a state wasn't drawn.
A P.Sym whose name is written out but whose weight isn't keeps every weight of that symbol."""
import json, os, re, subprocess, sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
site = os.path.join(root, 'web/prologue')
weights = ['ultraLight', 'thin', 'light', 'regular', 'medium', 'semibold', 'bold', 'heavy', 'black']
have = set(os.listdir(os.path.join(site, 'sym')))
files = {os.path.splitext(n)[0]: n for n in have}  # name@weight: its file (.svg, or .png)

env = dict(os.environ, WEBSHOT_EVAL=open(os.path.join(root, 'scripts/web-symbols.js')).read())
shot = os.path.join(root, 'build/web-symbols.png')
run = subprocess.run([os.path.join(root, 'build/webshot'), os.path.join(site, 'index.html') + '?p=5', '1440', '900', shot], env=env, capture_output=True, text=True)
lines = [l for l in (run.stdout + '\n' + run.stderr).splitlines() if l.startswith('"[')]
if not lines: sys.exit('the page gave no list:\n' + run.stdout[-2000:] + run.stderr[-2000:])
drawn = set(p[len('sym/'):] for p in json.loads(json.loads(lines[-1])))

written = set()
for name in sorted(os.listdir(os.path.join(site, 'js'))):
    text = open(os.path.join(site, 'js', name)).read()
    for m in re.finditer(r"""\bSym\(\s*'([a-z0-9.]+)'\s*(?:,\s*\{([^{}]*)\})?""", text):
        symbol, options = m.group(1), m.group(2) or ''
        w = re.search(r"\bweight:\s*([^,}]+)", options)
        if not w: stems = [f'{symbol}@regular']
        elif re.fullmatch(r"'(\w+)'", w.group(1).strip()): stems = [f"{symbol}@{w.group(1).strip()[1:-1]}"]
        else: stems = [f'{symbol}@{x}' for x in weights]
        written.update(files.get(x, x + '.svg') for x in stems)

used = sorted((drawn | written) & have)
missing = sorted((drawn | written) - have)
with open(os.path.join(site, 'sym-used.txt'), 'w') as f: f.write('\n'.join(used) + '\n')
size = sum(os.path.getsize(os.path.join(site, 'sym', n)) for n in used)
print(f'{len(drawn)} drawn, {len(written - drawn)} more written out; {len(used)} files of {len(have)} kept ({size / 1e6:.1f} MB)')
if missing: print('named but not exported (ignored):', ', '.join(missing[:20]), '…' if len(missing) > 20 else '')
