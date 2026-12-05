#!/bin/bash
# Compiles the String Catalogs in Resources/Localization/Source into the .lproj files in
# Resources/Localization/Generated, which are committed so that scripts/make-app.sh direct works without Xcode.
#
#   scripts/localize.sh           regenerate Generated
#   scripts/localize.sh --check   regenerate to a temporary folder and compare with Generated
set -euo pipefail
cd "$(dirname "$0")/.."

SOURCE="Resources/Localization/Source"
GENERATED="Resources/Localization/Generated"
MODE="${1:-generate}"

if [ ! -f "$SOURCE/Localizable.xcstrings" ]; then
  echo "Missing $SOURCE/Localizable.xcstrings." >&2
  exit 1
fi
if ! xcrun --find xcstringstool >/dev/null 2>&1; then
  echo "xcstringstool not found. Install Xcode 15 or later to regenerate localizations." >&2
  echo "The committed files in $GENERATED are still used by scripts/make-app.sh." >&2
  exit 1
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/pocketxr-localize.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

xcrun xcstringstool installloc "$SOURCE" --output-directory "$TMP" --no-binary
if [ ! -f "$TMP/en.lproj/InfoPlist.strings" ]; then
  echo "xcstringstool did not produce InfoPlist.strings from InfoPlist.xcstrings." >&2
  exit 1
fi

if [ "$MODE" = "--check" ]; then
  if [ ! -d "$GENERATED" ]; then
    echo "$GENERATED is missing: run scripts/localize.sh." >&2
    exit 1
  fi
  diff -r "$TMP" "$GENERATED"
  echo "localizations: Generated matches Source"
  exit 0
fi

mkdir -p "$GENERATED"
# Source and Generated are both in this repository; replace only the generated tree.
rsync -a --delete "$TMP/" "$GENERATED/"
echo "localizations: wrote $GENERATED"
find "$GENERATED" -maxdepth 1 -name '*.lproj' -type d -print | sort
