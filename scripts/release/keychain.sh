#!/bin/bash
# Puts the signing certificate in a keychain of its own on a GitHub Mac, for .github/workflows/release.yml.
#   P12_BASE64, P12_PASSWORD   the certificate and its key, from the release environment's secrets
# Only for a machine that is thrown away afterwards: it changes the keychain search list.
set -euo pipefail
cd "$(dirname "$0")"
: "${RUNNER_TEMP:?only for a GitHub runner}" "${P12_BASE64:?missing}" "${P12_PASSWORD:?missing}"
KEYCHAIN="$RUNNER_TEMP/signing.keychain-db"
P12="$RUNNER_TEMP/signing.p12"
KEYCHAIN_PASSWORD="$(openssl rand -hex 24)"
trap 'rm -f "$P12"' EXIT
umask 077
printf '%s' "$P12_BASE64" | tr -d ' \r\n' | openssl base64 -d -A > "$P12"

security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 7200 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
# Apple's own intermediate certificate, so the chain to Apple's root is complete whatever the machine has.
security import DeveloperIDG2CA.pem -k "$KEYCHAIN" >/dev/null || echo "Apple's intermediate certificate was not added."
security import "$P12" -k "$KEYCHAIN" -P "$P12_PASSWORD" -f pkcs12 -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
security list-keychains -d user -s "$KEYCHAIN" "$HOME/Library/Keychains/login.keychain-db"
echo "The signing certificate is ready."
