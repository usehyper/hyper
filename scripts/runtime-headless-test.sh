#!/usr/bin/env bash
set -Eeuo pipefail

compositor=${1:?hyper-compositor path is required}
shell_client=${2:?hyper-shell path is required}
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

for command in grim foot qterminal python timeout; do
    command -v "$command" >/dev/null || {
        printf 'Required runtime-test command is missing: %s\n' "$command" >&2
        exit 77
    }
done

runtime_dir=$(mktemp -d /tmp/hyper-runtime.XXXXXX)
evidence_dir=$(mktemp -d /tmp/hyper-runtime-evidence.XXXXXX)
chmod 0700 "$runtime_dir"
socket=wayland-hyper-test
compositor_pid=''

cleanup() {
    if [[ -n $compositor_pid ]] && kill -0 "$compositor_pid" 2>/dev/null; then
        kill -TERM "$compositor_pid" 2>/dev/null || true
        wait "$compositor_pid" 2>/dev/null || true
    fi
}
trap cleanup EXIT INT TERM

env -u WAYLAND_DISPLAY -u DISPLAY \
    XDG_RUNTIME_DIR="$runtime_dir" \
    WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_RENDERER=pixman \
    QT_QUICK_BACKEND=software \
    "$compositor" -S "$socket" -c "$shell_client" \
    >"$evidence_dir/compositor.log" 2>&1 &
compositor_pid=$!

for _ in {1..100}; do
    [[ -S $runtime_dir/$socket ]] && break
    kill -0 "$compositor_pid" 2>/dev/null || break
    sleep 0.05
done
[[ -S $runtime_dir/$socket ]] || {
    cat "$evidence_dir/compositor.log" >&2
    printf 'Headless compositor socket did not become ready.\n' >&2
    exit 1
}

shell_pid=$(pgrep -P "$compositor_pid" -f "$(basename "$shell_client") --client" | head -1 || true)
[[ -n $shell_pid ]] || {
    cat "$evidence_dir/compositor.log" >&2
    printf 'Compositor-launched shell client was not found.\n' >&2
    exit 1
}

XDG_RUNTIME_DIR="$runtime_dir" \
    "$script_dir/protocol-smoke-test.sh" "$socket" \
    --headless \
    >"$evidence_dir/protocol.log"

XDG_RUNTIME_DIR="$runtime_dir" WAYLAND_DISPLAY="$socket" \
    foot --app-id=runtime-client -T "Runtime surface" \
    >"$evidence_dir/runtime-client.log" 2>&1 &
runtime_client_pid=$!
for _ in {1..40}; do
    grep -q 'Runtime surface' "$evidence_dir/compositor.log" && break
    sleep 0.05
done
sleep 0.25
XDG_RUNTIME_DIR="$runtime_dir" WAYLAND_DISPLAY="$socket" \
    grim "$evidence_dir/capture.png"
[[ -s $evidence_dir/capture.png ]]
kill "$runtime_client_pid" 2>/dev/null || true
wait "$runtime_client_pid" 2>/dev/null || true

XDG_RUNTIME_DIR="$runtime_dir" python - "$runtime_dir/hyper-shell-ipc-v1.sock" <<'PY'
import socket
import sys

client = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
client.settimeout(1)
client.connect(sys.argv[1])
reply = client.recv(256)
if reply:
    raise SystemExit(f"unauthorized IPC client received: {reply!r}")
PY
grep -q 'rejected unauthorized Hyper compositor IPC client' \
    "$evidence_dir/compositor.log"

XDG_RUNTIME_DIR="$runtime_dir" WAYLAND_DISPLAY="$socket" \
    foot --app-id=hyper-shell -T hyper-role-spoof \
    >"$evidence_dir/spoof-client.log" 2>&1 &
spoof_pid=$!
for _ in {1..40}; do
    grep -q 'rejected hyper-shell role claim' "$evidence_dir/compositor.log" && break
    sleep 0.05
done
kill "$spoof_pid" 2>/dev/null || true
wait "$spoof_pid" 2>/dev/null || true
grep -q 'rejected hyper-shell role claim' "$evidence_dir/compositor.log"

kill -TERM "$shell_pid"
set +e
wait "$compositor_pid"
status=$?
set -e
compositor_pid=''
[[ $status -eq 1 ]] || {
    printf 'Compositor returned %d after shell termination, expected 1.\n' "$status" >&2
    exit 1
}
grep -q 'Hyper shell client terminated by signal' "$evidence_dir/compositor.log"

printf 'headless-runtime=PASS capture_sha256=%s evidence=%s\n' \
    "$(sha256sum "$evidence_dir/capture.png" | awk '{print $1}')" \
    "$evidence_dir"
