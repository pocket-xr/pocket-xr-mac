#!/bin/bash
# Builds the bridge for Apple Silicon and puts it in one folder with VITURE's libraries, signed and ready to zip.
#   package.sh SDK OUT [IDENTITY]
# SDK: a copy of VITURE's Mac SDK (aarch64/*.dylib, LICENSE, NOTICE). OUT: the folder to make. IDENTITY: a Developer ID
# Application certificate in the keychain; without one it is signed ad hoc, to try the steps only.
set -euo pipefail
SDK="$(cd "$1" && pwd)"
mkdir -p "$2"
OUT="$(cd "$2" && pwd)"
IDENTITY="${3:--}"
cd "$(dirname "$0")"

cc -Wall -Wextra -Werror -O2 -arch arm64 -mmacosx-version-min=14.0 -sectcreate __TEXT __info_plist Info.plist \
  glasses_bridge.c -o "$OUT/glasses-bridge"
cp "$SDK/aarch64/libglasses.dylib" "$SDK/aarch64/libcarina_vio.dylib" "$SDK/aarch64/libusb-1.0.0.dylib" "$OUT/"
cp "$SDK/LICENSE" "$OUT/VITURE-LICENSE.txt"
cp "$SDK/NOTICE" "$OUT/VITURE-NOTICE.txt"
cp LICENSE "$OUT/LICENSE.txt"
cp READ-ME-FIRST.txt "$OUT/"

# One team signs all four: the hardened runtime loads no library signed by anyone else.
SIGN=(--force --options runtime --sign "$IDENTITY")
if [ "$IDENTITY" != "-" ]; then SIGN+=(--timestamp); fi
codesign "${SIGN[@]}" "$OUT"/*.dylib
codesign "${SIGN[@]}" --entitlements bridge.entitlements "$OUT/glasses-bridge"
for f in "$OUT"/*.dylib "$OUT/glasses-bridge"; do
  codesign --verify --strict "$f"
  test "$(lipo -archs "$f")" = arm64
done
ls -l "$OUT"
