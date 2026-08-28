#!/bin/zsh

set -euo pipefail

repo_root="${0:A:h:h}"
evidence_dir=""
app="$repo_root/dist/Core.app"

function usage() {
  cat <<'EOF'
Usage: scripts/finalize-gate-a-voice.sh --evidence-dir DIR [--app APP]

Snapshots an already-stopped Gate A capture, runs the machine verifier, and
writes a deterministic checksum manifest. It does not stop Core, the
capture shell, or its observers.
EOF
}

while (( $# > 0 )); do
  case "$1" in
    --evidence-dir)
      evidence_dir="${2:?Missing value for --evidence-dir}"
      shift 2
      ;;
    --app)
      app="${2:?Missing value for --app}"
      shift 2
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      print -u2 "Unknown argument: $1"
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$evidence_dir" || ! -d "$evidence_dir" ]]; then
  print -u2 "Missing evidence directory: ${evidence_dir:-<unset>}"
  exit 2
fi
if [[ ! -d "$app" || ! -x "$app/Contents/MacOS/CoreIsland" ]]; then
  print -u2 "Missing Core application: $app"
  exit 2
fi
if [[ ! -f "$evidence_dir/core-island-latency.log" ]]; then
  print -u2 "Missing capture log: $evidence_dir/core-island-latency.log"
  exit 2
fi
if [[ ! -f "$evidence_dir/audio-route-samples.jsonl" ]]; then
  print -u2 "Missing audio-route samples: $evidence_dir/audio-route-samples.jsonl"
  exit 2
fi

tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/core-island-gate-a-finalize.XXXXXX")"
trap 'rm -rf "$tmp_dir"' EXIT

print "Writing Gate A evidence to $evidence_dir"
pgrep -fl CoreIsland > "$tmp_dir/runtime-process.txt" || true
system_profiler SPAudioDataType > "$tmp_dir/audio-routes.txt" 2>&1 || true
codesign --verify --deep --strict --verbose=2 "$app" \
  > "$tmp_dir/codesign-verify.final.txt" 2>&1
codesign -dv --verbose=4 "$app" \
  > "$tmp_dir/codesign-details.final.txt" 2>&1
cp "$app/Contents/Info.plist" "$tmp_dir/bundle-info.plist"
plutil -p "$app/Contents/Info.plist" > "$tmp_dir/bundle-info.txt"
shasum -a 256 "$app/Contents/MacOS/CoreIsland" \
  > "$tmp_dir/bundle-executable.sha256"
runtime_process_status=0
if ! "$repo_root/scripts/observe-core-island-process.py" --app "$app" \
  > "$tmp_dir/capture-final-running-process.json"; then
  runtime_process_status=1
fi

if [[ -f "$app/Contents/Resources/build-identity.json" ]]; then
  cp "$app/Contents/Resources/build-identity.json" \
    "$tmp_dir/bundle-build-identity.json"
else
  rm -f "$evidence_dir/bundle-build-identity.json"
fi

grep 'Core turn latency:' "$evidence_dir/core-island-latency.log" \
  | sed 's/^.*Core turn latency: //' \
  > "$tmp_dir/latency-snapshots.jsonl" || true
grep 'Core run performance:' "$evidence_dir/core-island-latency.log" \
  | sed 's/^.*Core run performance: //' \
  > "$tmp_dir/run-performance.jsonl" || true

cp "$repo_root/scripts/capture-gate-a-voice.sh" \
  "$tmp_dir/capture-gate-a-voice.sh"
cp "$repo_root/scripts/finalize-gate-a-voice.sh" \
  "$tmp_dir/finalize-gate-a-voice.sh"
cp "$repo_root/scripts/observe-default-audio-route.py" \
  "$tmp_dir/observe-default-audio-route.py"
cp "$repo_root/scripts/observe-core-island-process.py" \
  "$tmp_dir/observe-core-island-process.py"
cp "$repo_root/scripts/verify-gate-a-voice.py" \
  "$tmp_dir/verify-gate-a-voice.py"

for artifact in "$tmp_dir"/*; do
  mv "$artifact" "$evidence_dir/${artifact:t}"
done

verification_status="$runtime_process_status"
if ! "$repo_root/scripts/verify-gate-a-voice.py" "$evidence_dir" \
  > "$tmp_dir/machine-verification.json"; then
  verification_status=1
fi
mv "$tmp_dir/machine-verification.json" \
  "$evidence_dir/machine-verification.json"

manifest_tmp="$tmp_dir/manifest.sha256"
(
  cd "$evidence_dir"
  find . -type f ! -name manifest.sha256 | LC_ALL=C sort \
    | while IFS= read -r artifact; do
        shasum -a 256 "$artifact"
      done
) > "$manifest_tmp"
mv "$manifest_tmp" "$evidence_dir/manifest.sha256"

latency_count="$(wc -l < "$evidence_dir/latency-snapshots.jsonl" | tr -d ' ')"
performance_count="$(wc -l < "$evidence_dir/run-performance.jsonl" | tr -d ' ')"
print "Captured $latency_count latency snapshots."
print "Captured $performance_count model performance records."
if (( verification_status == 0 )); then
  print "Machine-observable Gate A voice checks passed."
else
  print -u2 "Machine-observable Gate A voice checks failed."
fi
exit "$verification_status"
