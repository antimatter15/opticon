#!/bin/sh
# Publishes web/prologue to https://opticon.observer/ (Cloudflare; needs `wrangler login` once).
# The site is copied to build/site with its link to Resources/Prologue followed; the files for working on it
# (README.md, artifact.html) are left out, and so are the symbols it doesn't draw.
set -e
cd "$(dirname "$0")/.."
rm -rf build/site
mkdir -p build/site
# Of the symbols, only the ones the site uses (scripts/web-symbols.py lists them; run it after changing what's drawn).
python3 scripts/web-symbols.py
rsync -aL --exclude README.md --exclude artifact.html --exclude .DS_Store --exclude sym-used.txt --exclude '/sym/' web/prologue/ build/site/
mkdir -p build/site/sym
rsync -a --files-from=web/prologue/sym-used.txt web/prologue/sym/ build/site/sym/
echo "$(find build/site -type f | wc -l | tr -d ' ') files, $(du -sh build/site | cut -f1)"
cd web && npx wrangler deploy
