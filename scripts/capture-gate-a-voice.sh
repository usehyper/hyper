#!/bin/zsh

set -euo pipefail

repo_root="${0:A:h:h}"
app="$repo_root/dist/Core.app"
stamp="$(date +%s)"
evidence_dir="${1:-/private/tmp/core-island-gate-a-voice-$stamp}"
log_file="$evidence_dir/core-island-latency.log"
route_file="$evidence_dir/audio-route-samples.jsonl"

mkdir -p "$evidence_dir"

if [[ ! -d "$app" ]]; then
  print -u2 "Missing signed app: $app"
  print -u2 "Run ./scripts/build-app.sh first."
  exit 1
fi

codesign --verify --deep --strict --verbose=2 "$app" \
  > "$evidence_dir/codesign-verify.txt" 2>&1
codesign -dv --verbose=4 "$app" \
  > "$evidence_dir/codesign-details.txt" 2>&1
shasum -a 256 "$app/Contents/MacOS/CoreIsland" \
  > "$evidence_dir/capture-start-executable.sha256"
cp "$app/Contents/Info.plist" "$evidence_dir/capture-start-bundle-info.plist"
print "$$" > "$evidence_dir/capture-process.pid"

if ! pgrep -x CoreIsland >/dev/null; then
  open -na "$app"
  sleep 2
fi

if ! "$repo_root/scripts/observe-core-island-process.py" --app "$app" \
  > "$evidence_dir/capture-start-running-process.json"; then
  print -u2 "The running Core process does not match the signed bundle at $app."
  print -u2 "Gate A capture was not armed; normalize the native release state first."
  exit 1
fi

cat <<'EOF'

Gate A voice capture is armed.

1. Select AirPods as the Mac input and output route.
2. Hold Option and speak for at least 60 seconds. Include natural pauses,
   one correction, and one unfinished clause. Release Option once.
3. Let Core begin speaking, then tap Option once and interrupt it.
4. Speak the second turn hands-free, then pause until it commits
   automatically and wait for speech to finish.
5. Return here and press Control-C.

Core must receive one committed first turn, stop the exact speaking turn
on interruption, and begin listening again without duplicating text or speech.

EOF

finalized=false
log_pid=""
route_pid=""

function stop_observers() {
  if [[ -n "$log_pid" ]]; then
    kill "$log_pid" 2>/dev/null || true
    wait "$log_pid" 2>/dev/null || true
    log_pid=""
  fi
  if [[ -n "$route_pid" ]]; then
    kill "$route_pid" 2>/dev/null || true
    wait "$route_pid" 2>/dev/null || true
    route_pid=""
  fi
}

function finalize_capture() {
  [[ "$finalized" == true ]] && return
  finalized=true
  stop_observers
  if ! "$repo_root/scripts/finalize-gate-a-voice.sh" \
    --evidence-dir "$evidence_dir" \
    --app "$app"; then
    print -u2 "Gate A evidence was sealed, but machine checks did not pass."
  fi
}

function stop_capture() {
  finalize_capture
  exit 130
}

trap finalize_capture EXIT
trap stop_capture INT TERM

"$repo_root/scripts/observe-default-audio-route.py" --interval 2 \
  > "$route_file" 2> "$evidence_dir/audio-route-observer.log" &
route_pid=$!
print "$route_pid" > "$evidence_dir/audio-route-observer.pid"
/usr/bin/log stream --style compact --level info \
  --predicate 'process == "CoreIsland"' \
  > "$log_file" 2>&1 &
log_pid=$!
print "$log_pid" > "$evidence_dir/log-observer.pid"
wait "$log_pid"
