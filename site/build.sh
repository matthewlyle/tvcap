#!/bin/bash
# Makes site/dist, the folder that deploys.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p dist/demo
rsync -a --delete --exclude '*.mov' --exclude '*.json' demo/ dist/demo/
sed -e 's|/_blob/aa6f2806a5ea9052cd65e18bd61f22c9|demo/demo.mp4|g' \
  -e 's|/_blob/fc345300eb7bd950854d0f560f64323a|demo/poster.jpg|g' \
  -e '/claude:search/d' -e 's|^:root\[data-theme=light\].*$||' index.html > dist/index.html
if grep -q '_blob\|claude:' dist/index.html; then echo "site: a preview-only reference is left in dist/index.html" >&2; exit 1; fi
echo "built $(pwd)/dist"
