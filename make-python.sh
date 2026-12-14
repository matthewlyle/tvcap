#!/bin/bash
# Assembles python-bundle/, the Python that ships inside TVCap.app.
#   TVCAP_PYTHON  a relocatable Python 3.13 install (python-build-standalone)
set -euo pipefail
cd "$(dirname "$0")"
SRC="${TVCAP_PYTHON:-}"
if [ -z "$SRC" ]; then
  for found in "$HOME"/.local/share/mise/installs/python/3.13.* "$HOME"/.local/share/uv/python/cpython-3.13.*-macos-aarch64-none; do
    [ -x "$found/bin/python3.13" ] && SRC="$found"
  done
fi
[ -n "$SRC" ] || { echo "make-python: no relocatable Python 3.13 found; install one (mise install python@3.13) or set TVCAP_PYTHON" >&2; exit 1; }
V=3.13
OUT=python-bundle.partial

[ -x "$SRC/bin/python$V" ] || { echo "make-python: no Python $V at $SRC" >&2; exit 1; }
# A relocatable build links libpython statically or through @executable_path.
if otool -L "$SRC/bin/python$V" | grep -E 'libpython|Python\.framework' | grep -qv '@executable_path'; then
  echo "make-python: $SRC is not a relocatable build" >&2; exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT/bin" "$OUT/lib/python$V/site-packages"
cp "$SRC/bin/python$V" "$OUT/bin/"
ln -s "python$V" "$OUT/bin/python3"
cp "$SRC/lib/libpython$V.dylib" "$OUT/lib/"
rsync -a \
  --exclude '__pycache__' --exclude 'site-packages' --exclude 'test' --exclude 'idlelib' \
  --exclude 'tkinter' --exclude 'turtledemo' --exclude 'ensurepip' --exclude 'pydoc_data' \
  --exclude 'config-*' --exclude '_tkinter*' --exclude '_test*' --exclude '_ctypes_test*' \
  --exclude '_xxtestfuzz*' --exclude 'xxlimited*' \
  "$SRC/lib/python$V/" "$OUT/lib/python$V/"
"$SRC/bin/python$V" -m pip install --quiet --disable-pip-version-check --no-compile --only-binary :all: \
  --target "$OUT/lib/python$V/site-packages" -r Resources/requirements.txt
rm -rf "$OUT/lib/python$V/site-packages/bin"

sed -i '' "s|$SRC|/python|g; s|$HOME|/build|g" "$OUT/lib/python$V/_sysconfigdata__darwin_darwin.py"
# A signed app can't write .pyc files into itself.
"$OUT/bin/python$V" -I -B -m compileall -q -f --invalidation-mode unchecked-hash -s "$OUT" -p python "$OUT/lib" >/dev/null || true

"$OUT/bin/python$V" -I -B -c 'import pyatv, cryptography, asyncio; print("python-bundle ok: pyatv", pyatv.const.MAJOR_VERSION, pyatv.const.MINOR_VERSION)'
du -sh "$OUT" | cut -f1
rm -rf python-bundle
mv "$OUT" python-bundle
