#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE="$ROOT/Assets/CoreAppIcon.svg"
OUTPUT="${1:?usage: generate-app-icon.sh OUTPUT.icns}"
ICONSET="$(mktemp -d)/Core.iconset"

cleanup() {
  rm -rf "$(dirname "$ICONSET")"
}
trap cleanup EXIT

command -v magick >/dev/null 2>&1 || {
  printf 'ImageMagick is required to generate the Core app icon.\n' >&2
  exit 1
}

mkdir -p "$ICONSET" "$(dirname "$OUTPUT")"
for spec in \
  '16 icon_16x16.png' \
  '32 icon_16x16@2x.png' \
  '32 icon_32x32.png' \
  '64 icon_32x32@2x.png' \
  '128 icon_128x128.png' \
  '256 icon_128x128@2x.png' \
  '256 icon_256x256.png' \
  '512 icon_256x256@2x.png' \
  '512 icon_512x512.png' \
  '1024 icon_512x512@2x.png'
do
  size="${spec%% *}"
  name="${spec#* }"
  magick -background none "$SOURCE" -resize "${size}x${size}" "$ICONSET/$name"
done

iconutil -c icns "$ICONSET" -o "$OUTPUT"
