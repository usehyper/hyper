#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH=""
OUTPUT_DIR="${CORE_ISLAND_RELEASE_DIR:-$ROOT/dist/releases}"

usage() {
  printf 'Usage: %s --app /exact/path/to/Core.app\n' "$0" >&2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app)
      [[ $# -ge 2 ]] || { usage; exit 2; }
      APP_PATH="$2"
      shift 2
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    --*)
      printf 'Unknown option: %s\n' "$1" >&2
      usage
      exit 2
      ;;
    *)
      if [[ -n "$APP_PATH" ]]; then
        printf 'Only one app bundle may be packaged.\n' >&2
        usage
        exit 2
      fi
      APP_PATH="$1"
      shift
      ;;
  esac
done

if [[ -z "$APP_PATH" ]]; then
  printf '%s\n' 'An exact app bundle is required; refusing to package an implicit or stale dist/Core.app.' >&2
  usage
  exit 2
fi

if [[ ! -d "$APP_PATH" ]]; then
  printf 'Missing app bundle: %s\n' "$APP_PATH" >&2
  exit 1
fi

for tool in codesign plutil ditto shasum python3 xcrun spctl; do
  command -v "$tool" >/dev/null || { printf 'Missing required tool: %s\n' "$tool" >&2; exit 1; }
done

codesign --verify --deep --strict --verbose=2 "$APP_PATH"
info="$APP_PATH/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw "$info")"
build="$(plutil -extract CFBundleVersion raw "$info")"
release_id="$(plutil -extract HyperReleaseID raw "$info")"
build_id="$(plutil -extract HyperBuildID raw "$info")"
signature="$(codesign -dv --verbose=4 "$APP_PATH" 2>&1)"
authority="$(printf '%s\n' "$signature" | sed -n 's/^Authority=//p' | head -n 1)"
team_id="$(printf '%s\n' "$signature" | sed -n 's/^TeamIdentifier=//p' | head -n 1)"
cdhash="$(printf '%s\n' "$signature" | sed -n 's/^CDHash=//p' | head -n 1)"
developer_id_signed=false
notarized=false
gatekeeper_accepted=false
if [[ "$authority" == Developer\ ID\ Application:* ]]; then
  developer_id_signed=true
fi
if xcrun stapler validate "$APP_PATH" >/dev/null 2>&1; then
  notarized=true
fi
if spctl --assess --type execute "$APP_PATH" >/dev/null 2>&1; then
  gatekeeper_accepted=true
fi

slug="Core-macOS-${version}-beta-build${build}"
archive="$OUTPUT_DIR/$slug.zip"
manifest="$OUTPUT_DIR/$slug.json"
mkdir -p "$OUTPUT_DIR"
rm -f "$archive" "$manifest"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$archive"
checksum="$(shasum -a 256 "$archive" | awk '{print $1}')"

python3 - "$manifest" "$archive" "$checksum" "$version" "$build" "$release_id" "$build_id" "$authority" "$team_id" "$cdhash" "$developer_id_signed" "$notarized" "$gatekeeper_accepted" <<'PY'
import json, sys
from pathlib import Path
manifest, archive, checksum, version, build, release_id, build_id, authority, team_id, cdhash, developer_id_signed, notarized, gatekeeper_accepted = sys.argv[1:]
developer_id_signed = developer_id_signed == 'true'
notarized = notarized == 'true'
gatekeeper_accepted = gatekeeper_accepted == 'true'
distribution_ready = developer_id_signed and notarized and gatekeeper_accepted
Path(manifest).write_text(json.dumps({
    'product': 'Core for macOS',
    'channel': 'private-beta',
    'version': version,
    'build': build,
    'release_id': release_id,
    'build_id': build_id,
    'archive': Path(archive).name,
    'sha256': checksum,
    'signing_authority': authority,
    'team_id': team_id,
    'cdhash': cdhash,
    'developer_id_signed': developer_id_signed,
    'notarized': notarized,
    'gatekeeper_accepted': gatekeeper_accepted,
    'distribution_ready': distribution_ready,
    'notarization_required': developer_id_signed and not notarized,
}, indent=2) + '\n')
PY

printf 'Staged %s\nManifest %s\nSHA-256 %s\n' "$archive" "$manifest" "$checksum"
if [[ "$developer_id_signed" != true ]]; then
  printf '%s\n' 'BLOCKED FOR PUBLIC DISTRIBUTION: a Developer ID Application certificate and notarization are still required.' >&2
elif [[ "$notarized" != true || "$gatekeeper_accepted" != true ]]; then
  printf '%s\n' 'BLOCKED FOR PUBLIC DISTRIBUTION: notarize, staple, and pass Gatekeeper assessment first.' >&2
fi
