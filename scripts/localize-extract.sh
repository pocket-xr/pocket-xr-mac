#!/bin/bash
# Updates the String Catalog from the localizable strings in the Swift sources. Run this after adding or editing an
# L10n entry, then run scripts/localize.sh and review the diff.
#
# Only the modern APIs are extracted (String(localized:) and LocalizedStringResource). SwiftUI Text("literal") is not
# extracted on purpose: user-facing text goes through L10n, and the catalog's comments and plural variations are kept
# under review rather than regenerated from every literal in the app.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! xcrun --find xcstringstool >/dev/null 2>&1; then
  echo "xcstringstool not found. Install Xcode 15 or later." >&2
  exit 1
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/pocketxr-extract.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

xcrun xcstringstool extract \
  --modern-localizable-strings \
  Sources/PocketXR \
  --output-directory "$TMP"

xcrun xcstringstool sync \
  Resources/Localization/Source/Localizable.xcstrings \
  --stringsdata "$TMP"/*.stringsdata

echo "localizations: updated Resources/Localization/Source/Localizable.xcstrings"
