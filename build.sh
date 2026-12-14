#!/bin/bash
# Builds TVCap.app next to this script.
#   TVCAP_SIGN_IDENTITY  a signing certificate's name or hash (default: ad hoc)
set -euo pipefail
cd "$(dirname "$0")"
FROM_ENV="${TVCAP_SIGN_IDENTITY:-}"
[ -f local.env ] && . ./local.env
IDENTITY="${FROM_ENV:-${TVCAP_SIGN_IDENTITY:--}}"
# Hardened runtime refuses libraries with no team ID. Ad-hoc signatures have none.
RUNTIME=(); [ "$IDENTITY" = "-" ] || RUNTIME=(--options runtime)
mkdir -p TVCap.app/Contents/MacOS TVCap.app/Contents/Resources
cp Resources/Info.plist TVCap.app/Contents/Info.plist
if [ ! -f Resources/AppIcon.icon/Assets/tv.png ] || [ Resources/make-icon.swift -nt Resources/AppIcon.icon/Assets/tv.png ]; then
  swift Resources/make-icon.swift Resources/AppIcon.icon/Assets
fi
ICON_LOG="$(xcrun actool Resources/AppIcon.icon --compile TVCap.app/Contents/Resources --platform macosx \
  --minimum-deployment-target 26.0 --app-icon AppIcon --output-partial-info-plist /dev/null 2>&1)" || {
  echo "build: the icon failed to compile (actool):" >&2
  echo "$ICON_LOG" | sed -n 's|.*<string>\(.*\)</string>.*|  \1|p' >&2
  exit 1
}
swift build -c release --arch arm64 -Xswiftc -file-prefix-map -Xswiftc "$PWD=." -Xcc "-ffile-prefix-map=$PWD=." 2>&1 | grep -E "error:" || true
BIN="$(swift build -c release --arch arm64 --show-bin-path)/TVCap"
[ -x "$BIN" ] || { echo "build: swift build failed; run it for the errors" >&2; exit 1; }
cp "$BIN" TVCap.app/Contents/MacOS/TVCap
strip -x TVCap.app/Contents/MacOS/TVCap
[ -d python-bundle ] || ./make-python.sh

cp Resources/remote.py tvcap TVCap.app/Contents/Resources/
rsync -a --delete python-bundle/ TVCap.app/Contents/Resources/python/
PY=TVCap.app/Contents/Resources/python
find "$PY" -type f \( -name '*.so' -o -name '*.dylib' \) -print0 | xargs -0 codesign --force ${RUNTIME[@]+"${RUNTIME[@]}"} -s "$IDENTITY" 2>/dev/null
codesign --force ${RUNTIME[@]+"${RUNTIME[@]}"} -s "$IDENTITY" "$PY/bin/python3.13" 2>/dev/null
codesign --force ${RUNTIME[@]+"${RUNTIME[@]}"} --entitlements Resources/entitlements.plist -s "$IDENTITY" TVCap.app
echo "built $(pwd)/TVCap.app"
