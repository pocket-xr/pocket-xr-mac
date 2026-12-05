#!/bin/bash
# Checks that the committed localizations match Resources/Localization/Source and that their plists are valid.
set -euo pipefail
cd "$(dirname "$0")/.."

GENERATED="Resources/Localization/Generated"
LOCALES=()
while IFS= read -r locale; do
  case "$locale" in ""|\#*) continue ;; esac
  LOCALES+=("$locale")
done < Resources/Localization/locales.txt

scripts/localize.sh --check

for locale in "${LOCALES[@]}"; do
  for file in Localizable.strings Localizable.stringsdict InfoPlist.strings; do
    if [ ! -f "$GENERATED/$locale.lproj/$file" ]; then
      echo "Missing $GENERATED/$locale.lproj/$file." >&2
      exit 1
    fi
  done
done

plutil -lint "$GENERATED"/*/*.strings "$GENERATED"/*/*.stringsdict >/dev/null
xcrun swift scripts/localization-check.swift

REGION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDevelopmentRegion' Resources/Info.plist 2>/dev/null || true)"
if [ "$REGION" != "en" ]; then
  echo "Resources/Info.plist: CFBundleDevelopmentRegion must be en (found '$REGION')." >&2
  exit 1
fi

echo "localization check: ${#LOCALES[@]} locales passed"
