#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Core"
DECLARED_LIVE_APP="$ROOT/dist/$APP_NAME.app"
RELEASE_VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
BUILD_NUMBER="$(tr -d '[:space:]' < "$ROOT/BUILD_NUMBER")"
SOURCE_DIGEST="$($ROOT/scripts/compute-source-identity.sh)"
BUILD_ID="core.source.sha256.$SOURCE_DIGEST"
RELEASE_ID="${CORE_ISLAND_RELEASE_ID:-core.$RELEASE_VERSION.$BUILD_NUMBER.${SOURCE_DIGEST:0:12}}"
APP_DIR="${CORE_ISLAND_APP_DIR:-$DECLARED_LIVE_APP}"

if [[ ! "$RELEASE_VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
  printf 'Invalid VERSION: %s\n' "$RELEASE_VERSION" >&2
  exit 1
fi
if [[ ! "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
  printf 'Invalid BUILD_NUMBER: %s\n' "$BUILD_NUMBER" >&2
  exit 1
fi
if [[ ! "$RELEASE_ID" =~ ^[A-Za-z0-9._-]+$ ]]; then
  printf 'Invalid CORE_ISLAND_RELEASE_ID: %s\n' "$RELEASE_ID" >&2
  exit 1
fi

running_from_target() {
  local target_executable="$1"
  local pid=''
  local command=''

  while IFS= read -r pid; do
    [[ -n "$pid" ]] || continue
    command="$(ps -p "$pid" -o command= 2>/dev/null || true)"
    case "$command" in
      "$target_executable"*) return 0 ;;
    esac
  done < <(pgrep -x CoreIsland || true)
  return 1
}

if running_from_target "$APP_DIR/Contents/MacOS/CoreIsland"; then
  if [[ -n "${CORE_ISLAND_APP_DIR:-}" ]]; then
    printf 'Refusing to replace a Core bundle that is currently running: %s\n' "$APP_DIR" >&2
    printf '%s\n' 'Choose a different CORE_ISLAND_APP_DIR and use the signed cutover procedure.' >&2
    exit 1
  fi
  APP_DIR="$ROOT/dist/candidates/$RELEASE_ID/$APP_NAME.app"
  printf 'Declared live bundle is running; building an isolated candidate instead.\n' >&2
fi

if running_from_target "$APP_DIR/Contents/MacOS/CoreIsland"; then
  printf 'Refusing to replace a running candidate bundle: %s\n' "$APP_DIR" >&2
  exit 1
fi

CONTENTS="$APP_DIR/Contents"

cd "$ROOT"
swift build -c release

rm -rf "$APP_DIR"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$ROOT/.build/release/CoreIsland" "$CONTENTS/MacOS/CoreIsland"
"$ROOT/scripts/generate-app-icon.sh" "$CONTENTS/Resources/Core.icns"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>CoreIsland</string>
  <key>CFBundleIdentifier</key><string>com.hyper.core-island</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Core</string>
  <key>CFBundleIconFile</key><string>Core.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$RELEASE_VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>com.hyper.core-island.auth</string>
      <key>CFBundleURLSchemes</key><array><string>hypercore</string></array>
    </dict>
  </array>
  <key>HyperBuildID</key><string>$BUILD_ID</string>
  <key>HyperReleaseID</key><string>$RELEASE_ID</string>
  <key>HyperSourceDigest</key><string>$SOURCE_DIGEST</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key>
  <string>Core connects to your authorized Hyper runtime on the local network.</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>Core uses the microphone when you choose pure voice mode.</string>
  <key>NSSpeechRecognitionUsageDescription</key>
  <string>Core turns your spoken request into text for Core.</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>Core controls media playback when you use its now-playing controls.</string>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>Core uses your calendar to understand upcoming commitments and propose events you approve.</string>
  <key>NSLocationUsageDescription</key>
  <string>Core uses your approximate location to answer local weather questions. Exact coordinates are not shared with the model.</string>
  <key>NSLocationWhenInUseUsageDescription</key>
  <string>Core uses your approximate location to answer local weather questions. Exact coordinates are not shared with the model.</string>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsLocalNetworking</key><true/>
    <!-- The development runtime currently exposes Core over the private
         hyper-lan interface. Production must replace this with authenticated
         TLS through platform-api before distribution. -->
    <key>NSAllowsArbitraryLoads</key><true/>
  </dict>
</dict>
</plist>
PLIST

cat > "$CONTENTS/Resources/build-identity.json" <<JSON
{
  "build_id": "$BUILD_ID",
  "release_id": "$RELEASE_ID",
  "source_digest": "$SOURCE_DIGEST",
  "version": "$RELEASE_VERSION",
  "build_number": "$BUILD_NUMBER"
}
JSON

SIGNING_MODE="${CORE_ISLAND_SIGNING_MODE:-development}"
SIGNING_IDENTITY="${CORE_ISLAND_SIGNING_IDENTITY:-}"

case "$SIGNING_MODE" in
  development|distribution) ;;
  *)
    printf 'Invalid CORE_ISLAND_SIGNING_MODE: %s (expected development or distribution)\n' "$SIGNING_MODE" >&2
    exit 1
    ;;
esac

if [[ -z "$SIGNING_IDENTITY" ]]; then
  if [[ "$SIGNING_MODE" == distribution ]]; then
    SIGNING_IDENTITY="$({ security find-identity -v -p codesigning 2>/dev/null || true; } \
      | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' \
      | head -n 1)"
  else
    SIGNING_IDENTITY="$({ security find-identity -v -p codesigning 2>/dev/null || true; } \
      | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' \
      | head -n 1)"
  fi
fi

if [[ -z "$SIGNING_IDENTITY" ]]; then
  printf 'No %s signing identity is available.\n' "$SIGNING_MODE" >&2
  printf '%s\n' \
    'Set CORE_ISLAND_SIGNING_IDENTITY explicitly; ad-hoc signing is intentionally disabled because it invalidates persistent microphone and speech permissions.' >&2
  exit 1
fi

if [[ "$SIGNING_MODE" == distribution && "$SIGNING_IDENTITY" != Developer\ ID\ Application:* ]]; then
  printf 'Distribution builds require a Developer ID Application identity, received: %s\n' "$SIGNING_IDENTITY" >&2
  exit 1
fi

SIGNING_ARGS=(--force --deep --sign "$SIGNING_IDENTITY" --entitlements "$ROOT/Resources/Core.entitlements")
if [[ "$SIGNING_IDENTITY" == Developer\ ID\ Application:* ]]; then
  SIGNING_ARGS+=(--options runtime --timestamp)
fi

codesign "${SIGNING_ARGS[@]}" "$APP_DIR" >/dev/null
codesign --verify --deep --strict "$APP_DIR"
printf 'Built %s\nSigned as %s\nBuild ID %s\nRelease ID %s\n' \
  "$APP_DIR" "$SIGNING_IDENTITY" "$BUILD_ID" "$RELEASE_ID"
