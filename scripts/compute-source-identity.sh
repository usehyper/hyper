#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
manifest="$(mktemp)"
trap 'rm -f "$manifest"' EXIT

cd "$ROOT"
find Package.swift VERSION BUILD_NUMBER Resources Sources scripts/build-app.sh scripts/compute-source-identity.sh \
  -type f ! -name .DS_Store -print \
  | LC_ALL=C sort \
  | while IFS= read -r file; do
      printf '%s  %s\n' "$(shasum -a 256 "$file" | awk '{print $1}')" "$file"
    done > "$manifest"

awk '{print $1}' < <(shasum -a 256 "$manifest")
