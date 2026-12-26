#!/bin/bash
# Checks build/Pocket XR.app before it goes any further: both architectures, the version, the languages.
set -euo pipefail
cd "$(dirname "$0")/../.."
APP="build/Pocket XR.app"
BIN="$APP/Contents/MacOS/PocketXR"
lipo "$BIN" -verify_arch arm64 x86_64
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$2"; }
VERSION="$(plist CFBundleShortVersionString Resources/Info.plist)"
[ "$(plist CFBundleShortVersionString "$APP/Contents/Info.plist")" = "$VERSION" ]
[ -f "docs/release-notes-$VERSION.md" ] || { echo "docs/release-notes-$VERSION.md is missing." >&2; exit 1; }
[ -d "$APP/Contents/Resources/en.lproj" ] && [ -d "$APP/Contents/Resources/fr.lproj" ]
xcrun vtool -show-build "$BIN" | grep -E 'architecture|minos|sdk'
codesign --verify --deep --strict "$APP"
echo "Pocket XR $VERSION (build $(plist CFBundleVersion "$APP/Contents/Info.plist")), Apple Silicon and Intel."
