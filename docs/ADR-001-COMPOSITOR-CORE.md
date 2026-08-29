# ADR 001: Move the compositor core to wlroots

## Status

Accepted for migration. The Qt/QML shell remains the product UI, but Qt Wayland
Compositor will not be the production display-server core.

## Evidence

The Qt compositor successfully proved the shell layout, direct SDDM session,
seat ownership, XDG surface management, lifecycle supervision, and clipboard.
It advertises `wl_data_device_manager` version 1 and `wl_seat` version 4 on the
current Arch/Qt 6.11.2 build. Foot 1.27 requires versions 3 and 5 respectively;
Kitty also rejects the data-device version. These protocol versions are created
inside Qt Wayland Compositor and cannot be upgraded safely from QML.

## Decision

Use wlroots 0.20 as the production compositor foundation:

- `hyper-compositor`: C compositor core owning DRM/KMS, libinput, outputs,
  Wayland protocols, XDG surfaces, focus, rendering, and capture protocols.
- `hyper-shell`: Qt Quick/QML system UI running as a privileged Wayland client.
- A private, versioned Unix-domain IPC channel connects shell actions and
  compositor state. It will not accept arbitrary shell commands.
- The existing manifest/application supervisor remains C++ and moves behind
  the IPC boundary rather than being duplicated.

The initial wlroots implementation will be derived from the upstream 0.20.2
TinyWL reference, then split by responsibility instead of retaining a single
large reference file.

## Migration gates

1. Nested wlroots compositor renders QTerminal, Firefox, Foot, and Kitty.
2. Keyboard, pointer, focus, clipboard, text input, decorations, and popups pass.
3. QML shell runs as the system background and reserves the application stage.
4. Manifest launch, activation, close, resource limits, and crash policy work
   through authenticated local IPC.
5. Direct Virtio DRM and then NVIDIA GBM/DRM pass with hardware rendering.
6. PipeWire capture and Sunshine work without compositor-specific bypasses.
7. Only then remove the Qt compositor implementation.

## Implementation progress

- `hyper-compositor` is now a first-class CMake target split into server,
  input, output, and XDG modules.
- It uses a deterministic `wayland-hyper-next` socket with an explicit `-S`
  override rather than relying on the next available Wayland socket.
- It publishes modern data-device, primary-selection, data-control,
  viewporter, fractional-scale, and presentation-time globals.
- It runs nested through wlroots' Wayland backend and uses the scene graph for
  rendering and damage handling.
- Its current deterministic policy maximizes application surfaces to the
  output and retains Alt+F1 task cycling from the bootstrap implementation.
- Foot and QTerminal pass the repository protocol smoke test against it.
- `hyper-shell --client` now runs as the identified system-shell surface on the
  wlroots compositor. The compositor keeps it at the bottom of the scene and
  reserves its 54 px system bar and 88 px command rail for application layout.
- The QML shell launches the supervised QTerminal through its existing
  manifest/application manager, and the wlroots compositor renders that client
  in the reserved stage while leaving shell controls visible.
- XDG application IDs are tracked after clients set them, and an XDG decoration
  policy removes client-side chrome from the system shell.

The compositor and shell now communicate over versioned JSON messages on
`$XDG_RUNTIME_DIR/hyper-shell-ipc-v1.sock`. The socket is mode `0600`, accepts
only a peer with the compositor user's UID, rejects a second active compositor,
and exposes only allowlisted activation and close commands.

Verified IPC behavior includes:

- Surface add, remove, focus, title, PID, and manifest application identity.
- Authoritative shell surface count and application-ready notification.
- Global compositor shortcuts forwarded as allowlisted launch requests.
- Launching terminal and AI from any focused application.
- Activating the existing terminal without spawning a duplicate process.
- Closing the focused application and collecting its systemd scope.
- Refocusing the next application after the active surface closes.
- Shell reconnect state instead of a permanently hardcoded online indicator.

The temporary external-compositor readiness bypass has been removed. Managed
applications now become ready only after the compositor reports their surface.

## Rollback

The installed SDDM default remains Hyprland throughout migration. The current
Qt compositor remains available as a nested development baseline until gate 4.
