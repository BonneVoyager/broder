#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
# Keep the development port separate until the migration parity gate passes.
TARGET="${TARGET:-debug}"
case "$TARGET" in
  debug) OPTIMIZE=debug ;;
  release) OPTIMIZE=fast ;;
  *) printf 'TARGET must be debug or release\n' >&2; exit 2 ;;
esac
BUNDLE_DIR="${BRODER_BUNDLE_DIRECTORY:-$PWD/zig-out/Broder Zig.app}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
mkdir -p "$(dirname "$BUNDLE_DIR")" .zig-cache
BUNDLE_TEMP="$(mktemp -d "$(dirname "$BUNDLE_DIR")/.broder-zig-bundle.XXXXXX")"
trap 'rm -rf "$BUNDLE_TEMP"' EXIT
STAGED_BUNDLE_DIR="$BUNDLE_TEMP/Broder.app"
zig build -Doptimize="$OPTIMIZE" -Dstrip="${STRIP:-false}" -p "$BUNDLE_TEMP/build"
ICON_SOURCE=../Sources/App/Resources/AppIcon.png
ICON_CACHE=.zig-cache/AppIcon.icns
if [ ! -s "$ICON_CACHE" ] || [ "$ICON_SOURCE" -nt "$ICON_CACHE" ]; then
  ICONSET="$BUNDLE_TEMP/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ICON_SOURCE" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" "$ICON_SOURCE" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$BUNDLE_TEMP/AppIcon.icns"
  mv "$BUNDLE_TEMP/AppIcon.icns" "$ICON_CACHE"
fi
mkdir -p "$STAGED_BUNDLE_DIR/Contents/MacOS" "$STAGED_BUNDLE_DIR/Contents/Resources"
cp "$BUNDLE_TEMP/build/bin/broder" "$STAGED_BUNDLE_DIR/Contents/MacOS/Broder"
cp "$ICON_CACHE" "$STAGED_BUNDLE_DIR/Contents/Resources/AppIcon.icns"
cp src/unicode/LICENSE.txt "$STAGED_BUNDLE_DIR/Contents/Resources/Unicode-LICENSE.txt"
cp ../THIRD_PARTY_NOTICES.md "$STAGED_BUNDLE_DIR/Contents/Resources/THIRD_PARTY_NOTICES.md"
python3 - ../Sources/App/Resources/Info.plist "$STAGED_BUNDLE_DIR/Contents/Info.plist" <<'PY'
import plistlib
import sys
with open(sys.argv[1], 'rb') as f:
    info = plistlib.load(f)
info.update(CFBundleIdentifier='org.libred.broder.zig', CFBundleName='Broder Zig', CFBundleDisplayName='Broder Zig')
# Development bundle must not register as an HTTP/HTTPS handler.
info.pop('CFBundleURLTypes', None)
with open(sys.argv[2], 'wb') as f:
    plistlib.dump(info, f)
PY
printf 'APPL????' > "$STAGED_BUNDLE_DIR/Contents/PkgInfo"
codesign --force --sign "$SIGN_IDENTITY" --identifier org.libred.broder.zig \
  --entitlements ../Sources/App/Resources/Broder.entitlements \
  --options runtime --timestamp=none "$STAGED_BUNDLE_DIR"
codesign --verify --strict "$STAGED_BUNDLE_DIR"
python3 - "$STAGED_BUNDLE_DIR" "$BUNDLE_DIR" <<'PY'
import ctypes
import os
import sys
staged, installed = map(os.fsencode, sys.argv[1:])
if os.path.lexists(installed):
    rename = ctypes.CDLL(None, use_errno=True).renameatx_np
    rename.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint]
    rename.restype = ctypes.c_int
    if rename(-2, staged, -2, installed, 2) != 0:
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error))
else:
    os.rename(staged, installed)
PY
printf 'Built %s (%s)\n' "$BUNDLE_DIR" "$TARGET"
