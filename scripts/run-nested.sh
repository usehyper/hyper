#!/usr/bin/env bash
set -Eeuo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
binary="$repo_dir/build/hyper-shell"

if [[ ! -x "$binary" ]]; then
  printf 'Hyper Shell is not built. Run: cmake -S . -B build -G Ninja && cmake --build build\n' >&2
  exit 1
fi

export HYPER_APP_WAYLAND_DISPLAY=wayland-hyper
exec "$binary" -platform wayland
