#!/bin/bash
# Signs build/Pocket XR.app: with a Developer ID Application certificate when the keychain has one (for downloads; then
# scripts/notarise.sh), else the "Pocket XR Dev" certificate (scripts/make-cert.sh, this Mac only), else ad hoc.
# scripts/make-app.sh runs this. On GitHub, .github/workflows/release.yml runs it alone, on an app built without keys.
#
#   scripts/sign-app.sh           whichever of the three this Mac has
#   scripts/sign-app.sh --devid   stop unless there is a Developer ID (releases)
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/Pocket XR.app"

IDS="$(security find-identity -v -p codesigning)"
DEVID="$(printf '%s\n' "$IDS" | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"
if [ -n "$DEVID" ]; then
  # For downloads: Apple's Developer ID, with a secure timestamp, which notarisation needs (scripts/notarise.sh).
  # The hardened runtime refuses the camera (hand tracking) without the entitlement.
  codesign --force --deep --timestamp --options runtime --entitlements Resources/PocketXR.entitlements --sign "$DEVID" "$APP"
  echo "Signed with $DEVID."
elif [ "${1:-}" = "--devid" ]; then
  echo "No valid Developer ID Application certificate in the keychain." >&2
  exit 1
elif printf '%s\n' "$IDS" | grep -q "Pocket XR Dev"; then
  codesign --force --deep --options runtime --entitlements Resources/PocketXR.entitlements --sign "Pocket XR Dev" "$APP"
  echo "Signed with Pocket XR Dev (this Mac only)."
else
  codesign --force --deep --sign - "$APP"
  echo "Signed ad hoc (run scripts/make-cert.sh once so Screen Recording permission survives rebuilds)."
fi
