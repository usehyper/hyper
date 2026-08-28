#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH="${1:-}"
NOTARY_PROFILE="${CORE_ISLAND_NOTARY_PROFILE:-}"
ASC_KEY_ID="${ASC_KEY_ID:-}"
ASC_ISSUER_ID="${ASC_ISSUER_ID:-}"
ASC_KEY_PATH="${ASC_KEY_PATH:-}"

if [[ -z "$APP_PATH" || ! -d "$APP_PATH" ]]; then
  printf 'Usage: CORE_ISLAND_NOTARY_PROFILE=<profile> %s /path/to/Core.app\n' "$0" >&2
  printf '%s\n' '   or: ASC_KEY_ID, ASC_ISSUER_ID, and ASC_KEY_PATH must be set.' >&2
  exit 1
fi
if [[ -z "$NOTARY_PROFILE" && ( -z "$ASC_KEY_ID" || -z "$ASC_ISSUER_ID" || -z "$ASC_KEY_PATH" ) ]]; then
  printf '%s\n' 'Notarization credentials are required via CORE_ISLAND_NOTARY_PROFILE or ASC_KEY_ID/ASC_ISSUER_ID/ASC_KEY_PATH.' >&2
  exit 1
fi
if [[ -z "$NOTARY_PROFILE" && ! -f "$ASC_KEY_PATH" ]]; then
  printf '%s\n' 'ASC_KEY_PATH does not point to a readable App Store Connect private key.' >&2
  exit 1
fi

signature="$(codesign -dv --verbose=4 "$APP_PATH" 2>&1)"
authority="$(printf '%s\n' "$signature" | sed -n 's/^Authority=//p' | head -n 1)"
flags="$(printf '%s\n' "$signature" | sed -n 's/^CodeDirectory.*flags=\([^ ]*\).*/\1/p' | head -n 1)"
if [[ "$authority" != Developer\ ID\ Application:* ]]; then
  printf 'Notarization requires Developer ID Application signing; found: %s\n' "$authority" >&2
  exit 1
fi
if [[ "$flags" != *runtime* ]]; then
  printf '%s\n' 'The app is not hardened-runtime signed. Rebuild with scripts/build-app.sh and the Developer ID identity.' >&2
  exit 1
fi

submission_zip="$(mktemp -t core-notary).zip"
trap 'rm -f "$submission_zip"' EXIT
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$submission_zip"
if [[ -n "$NOTARY_PROFILE" ]]; then
  xcrun notarytool submit "$submission_zip" --keychain-profile "$NOTARY_PROFILE" --wait
else
  xcrun notarytool submit "$submission_zip" \
    --key "$ASC_KEY_PATH" \
    --key-id "$ASC_KEY_ID" \
    --issuer "$ASC_ISSUER_ID" \
    --wait
fi
xcrun stapler staple "$APP_PATH"
xcrun stapler validate "$APP_PATH"
spctl --assess --type execute --verbose=4 "$APP_PATH"
"$ROOT/scripts/package-beta.sh" --app "$APP_PATH"
