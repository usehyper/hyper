#!/usr/bin/env bash
set -Eeuo pipefail

socket=${1:-wayland-hyper}
mode=${2:-full}
[[ $mode == full || $mode == --headless ]] || {
    printf 'Usage: %s [socket] [--headless]\n' "$0" >&2
    exit 2
}
runtime_dir=${XDG_RUNTIME_DIR:-/run/user/"$(id -u)"}
log_dir=$(mktemp -d)

export XDG_RUNTIME_DIR="$runtime_dir"
export WAYLAND_DISPLAY="$socket"

if [[ ! -S "$runtime_dir/$socket" ]]; then
    printf 'Wayland socket is unavailable: %s/%s\n' "$runtime_dir" "$socket" >&2
    exit 1
fi

run_client_probe() {
    local name=$1
    shift
    local status=0
    timeout 3 "$@" >"$log_dir/$name.log" 2>&1 || status=$?
    if (( status != 0 && status != 124 )); then
        printf '%s failed with status %d\n' "$name" "$status" >&2
        cat "$log_dir/$name.log" >&2
        return 1
    fi
    if grep -Eq 'need interface version|invalid version for global|protocol error' "$log_dir/$name.log"; then
        printf '%s reported a Wayland protocol incompatibility\n' "$name" >&2
        cat "$log_dir/$name.log" >&2
        return 1
    fi
    printf '%s: compatible\n' "$name"
}

run_client_probe foot foot
run_client_probe qterminal qterminal

registry_log="$log_dir/registry.log"
registry_status=0
WAYLAND_DEBUG=1 timeout 3 foot >"$registry_log" 2>&1 || registry_status=$?
if (( registry_status != 0 && registry_status != 124 )); then
    printf 'Wayland registry probe failed with status %d\n' "$registry_status" >&2
    cat "$registry_log" >&2
    exit 1
fi

required_globals=(
    zwlr_screencopy_manager_v1
    zxdg_output_manager_v1
    zwlr_output_manager_v1
    zwlr_output_power_manager_v1
    ext_session_lock_manager_v1
    wp_single_pixel_buffer_manager_v1
    xdg_activation_v1
    zwp_relative_pointer_manager_v1
    zwp_pointer_constraints_v1
    zwp_pointer_gestures_v1
    ext_idle_notifier_v1
    zwp_idle_inhibit_manager_v1
    zwp_text_input_manager_v3
    zwp_input_method_manager_v2
    zwp_keyboard_shortcuts_inhibit_manager_v1
)

if [[ $mode == full ]]; then
    required_globals+=(
        zwp_linux_dmabuf_v1
        zwlr_export_dmabuf_manager_v1
        ext_output_image_capture_source_manager_v1
        ext_image_copy_capture_manager_v1
    )
fi

for interface in "${required_globals[@]}"; do
    if ! grep -Fq "\"$interface\"" "$registry_log"; then
        printf 'Required Wayland global is unavailable: %s\n' "$interface" >&2
        exit 1
    fi
    printf '%s: advertised\n' "$interface"
done
