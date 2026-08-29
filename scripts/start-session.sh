#!/usr/bin/env bash
set -uo pipefail

compositor=${HYPER_COMPOSITOR_BINARY:-/usr/bin/hyper-compositor}
shell_client=${HYPER_SHELL_BINARY:-/usr/bin/hyper-shell}
fallback=${HYPER_SHELL_FALLBACK_COMMAND:-/usr/bin/start-hyprland}
fallback_window_seconds=${HYPER_SHELL_FALLBACK_WINDOW_SECONDS:-30}
state_dir=${XDG_STATE_HOME:-"$HOME/.local/state"}/hyper-shell
log_file="$state_dir/session.log"

mkdir -p "$state_dir"
exec >>"$log_file" 2>&1

if [[ ! -x "$compositor" || ! -x "$shell_client" ]]; then
    printf '%s Hyper Shell executable is unavailable: compositor=%s shell=%s\n' \
        "$(date --iso-8601=seconds)" "$compositor" "$shell_client"
    if [[ -x "$fallback" ]]; then
        exec "$fallback"
    fi
    exit 127
fi

unset WAYLAND_DISPLAY
export XDG_SESSION_TYPE=wayland
export XDG_CURRENT_DESKTOP=HyperShell

started_at=$(date +%s)
printf '%s Starting wlroots Hyper Shell session\n' "$(date --iso-8601=seconds)"
"$compositor" -S wayland-hyper -c "$shell_client" &
compositor_pid=$!

forward_signal() {
    kill -TERM "$compositor_pid" 2>/dev/null || true
}
trap forward_signal INT TERM

compositor_is_running() {
    local process_id=$1 process_state
    kill -0 "$process_id" 2>/dev/null || return 1
    if [[ -r /proc/$process_id/stat ]]; then
        read -r _ _ process_state _ <"/proc/$process_id/stat" || return 1
        [[ $process_state != Z ]]
    fi
}

wayland_socket=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/wayland-hyper
for _ in {1..100}; do
    [[ -S "$wayland_socket" ]] && break
    compositor_is_running "$compositor_pid" || break
    sleep 0.1
done

if [[ -S "$wayland_socket" ]] && command -v systemctl >/dev/null 2>&1; then
    export WAYLAND_DISPLAY=wayland-hyper
    systemctl --user import-environment \
        WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XDG_RUNTIME_DIR || true
    for service in xdg-desktop-portal.service \
            xdg-desktop-portal-wlr.service xdg-desktop-portal-gtk.service; do
        if systemctl --user cat "$service" >/dev/null 2>&1; then
            systemctl --user restart "$service" || true
        fi
    done
    sunshine_service=app-dev.lizardbyte.app.Sunshine.service
    if systemctl --user cat "$sunshine_service" >/dev/null 2>&1; then
        printf '%s Restarting Sunshine on the Hyper Wayland socket\n' \
            "$(date --iso-8601=seconds)"
        systemctl --user restart "$sunshine_service" || true
    fi
fi

wait "$compositor_pid"
status=$?
trap - INT TERM
runtime_seconds=$(( $(date +%s) - started_at ))
printf '%s Hyper Shell exited with status %d after %d seconds\n' \
    "$(date --iso-8601=seconds)" "$status" "$runtime_seconds"

if (( status != 0 && runtime_seconds < fallback_window_seconds )) && [[ -x "$fallback" ]]; then
    printf '%s Starting recovery session: %s\n' "$(date --iso-8601=seconds)" "$fallback"
    exec "$fallback"
fi

exit "$status"
