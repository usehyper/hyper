# Hyper Shell Architecture

## Product boundary

Hyper Shell is the graphical operating environment. The existing TypeScript Hyper runtime remains an application and system-service layer; it is not the compositor and must not run with display-server privileges.

## Runtime layers

1. **Linux and systemd** — boot, devices, users, services, recovery.
2. **wlroots compositor** — display server, outputs, seats, buffers, surfaces, focus.
3. **Hyper Shell QML scene** — navigation, application stage, system overlays, motion, visual language.
4. **Application manager** — allowlisted launch, process identity, lifecycle, crash policy, resource policy.
5. **System broker** — narrowly scoped D-Bus APIs for audio, network, power, notifications, inference, and permissions.
6. **Applications** — unprivileged Wayland clients using XDG Shell initially and a Hyper protocol only where system-owned semantics require it.

## Why wlroots plus QML

- wlroots provides current Wayland protocols, DRM/KMS, libinput, rendering,
  damage tracking, and nested development backends.
- XDG Shell keeps ordinary Linux applications compatible.
- The compositor owns security-sensitive surface, input, focus, and IPC policy.
- QML remains a separate same-UID privileged shell client responsible for the
  visual product experience, not display-server correctness.
- The old Qt Wayland Compositor path remains only as a migration prototype; see
  `ADR-001-COMPOSITOR-CORE.md`.

## Required subsystems

### Compositor core

- Nested Wayland backend for development.
- wlroots DRM/GBM path for direct hardware operation.
- Output discovery, scaling, rotation, hotplug, and multi-output policy.
- Keyboard, pointer, touch, focus, clipboard, drag-and-drop, and text input.
- XDG Shell support and optional XWayland compatibility.
- Frame scheduling, damage tracking, presentation timing, and explicit synchronization.

### Shell

- System bar and command rail.
- Fullscreen application stage with deterministic surface policy.
- Overview, notifications, quick controls, lock screen, and onboarding.
- Unified design tokens, motion curves, accessibility, and safe reduced-motion mode.
- Loading, crash, disconnected, permission, and recovery states.

### Application platform

- Signed application manifests and stable application identifiers.
- Allowlisted launch without shell-string execution.
- Process supervision, startup timeout, crash loop detection, and session restore.
- Per-application permissions and D-Bus policy.
- Sandboxing through systemd scopes initially, then stronger namespaces/portals.

### Operating-system integration

- NetworkManager broker rather than exposing root networking APIs to QML.
- PipeWire audio and media-session integration.
- UPower and logind for power/session controls.
- Notification service and system status models.
- Local llama.cpp health, model state, and inference activity.
- Sunshine-aware remote session behavior.

### Reliability gates

- A compositor crash must return to SDDM or a known fallback session.
- A broken shell update must be rollbackable from the boot menu.
- SSH must remain independent of the graphical stack.
- No system action may rely on arbitrary command execution from QML.
- Direct DRM/KMS mode is forbidden until nested tests, GPU tests, and fallback-session tests pass.

## Current evidence

- Nested XDG compositor runs on `wayland-hyper` inside the Arch VM.
- The installed SDDM session starts the wlroots compositor directly on `seat0`,
  creates `wayland-hyper`, launches the privileged QML shell, receives keyboard
  input, and renders a supervised QTerminal client without Hyprland underneath.
- QTerminal and Firefox/llama.cpp surfaces render, switch, close, and reactivate.
- Applications run in collected systemd user scopes with manifest-defined memory and task limits.
- A client process is associated with its shell application through its systemd cgroup.
- Applications that do not present a surface before their deadline are stopped.
- Three failures inside 60 seconds trigger a 30-second launch cooldown.
- Manifest and crash-policy tests run through CTest.
- The wlroots 0.20.2 TinyWL reference was compiled against the Arch package and
  run nested in the VM. Both Foot 1.27 and QTerminal connected successfully;
  the same Foot build rejects the Qt compositor's core protocol versions.
- The repository wlroots compositor now hosts the QML system shell, QTerminal,
  and Firefox/llama.cpp concurrently with manifest identity, global shortcuts,
  task activation, close, focus fallback, and authoritative lifecycle state
  carried over a same-UID mode-0600 local IPC socket.
- The workstation protocol layer now exposes renderer-managed Linux DMA-BUF,
  legacy and current output-capture paths, export-DMA-BUF, XDG output geometry,
  relative pointer motion, idle notification, and visible-surface idle
  inhibition. Registry assertions cover every advertised interface. A real
  1256x742 PNG was captured from the nested compositor through the current
  `ext-image-copy-capture-v1` path, proving capture rather than only checking
  that the global exists.
- Output management is implemented as policy rather than a registry-only
  global. Hyper publishes current head state and layout coordinates, tests
  requested multi-output states through the backend, commits accepted states,
  and applies enablement and explicit positions to the output and scene
  layouts. `wlr-randr` 0.5.0 confirmed the test path, moved a second nested
  output from `621,0` to `0,742`, disabled it, and observed the updated state;
  the compositor remained active. Re-enabling a disabled nested Wayland output
  can block inside the wlroots Wayland backend and is therefore not accepted as
  evidence for the direct DRM/KMS gate.
- Output power management applies real backend enable/disable state while
  deliberately preserving the logical monitor layout. This keeps the
  `wl_output` addressable so a power-management client can wake it again;
  accepted power changes are reflected back into output-management state. A
  direct Virtio DRM session completed `wlopm --off Virtual-1` followed by
  `wlopm --on Virtual-1`; the output-management view changed from enabled to
  disabled and back to enabled at `0,0` while the compositor stayed active.
- Secure `ext-session-lock-v1` handling now places an opaque compositor-owned
  cover above all application content before acknowledging a lock, configures
  per-output lock surfaces, routes focus to mapped lock UI, blocks compositor
  application shortcuts and ordinary toplevel focus, and restores focus only
  after an authorized unlock request. If the locker crashes, Hyper fails
  closed and keeps the opaque cover active while permitting a replacement
  locker. A direct Virtio DRM test completed a normal protocol lock/unlock,
  held a real Waylock client for five seconds, observed its forced termination
  leave the session locked, and then accepted a replacement locker which
  unlocked successfully. The single-pixel-buffer protocol required by Waylock
  is now advertised as part of the workstation protocol set.
- Native Wayland drag-and-drop validates pointer and touch grab serials before
  starting an implicit grab, rejects forged requests by cancelling their data
  source, renders client drag icons above application content, tracks pointer
  and touchscreen position, and tears the icon layer down with the drag. Active
  drags are cancelled when secure session locking begins. A direct Virtio DRM
  test used Thunar plus a virtual absolute pointer to drag `Drag-Me.txt` into
  `Drop-Here`; the file moved on disk and the compositor recorded a complete
  start/finish lifecycle. A purpose-built client then requested a drag with
  serial `2147483647`; Hyper rejected it and the client received cancellation.
- Client-requested XDG move and resize operations are authorized against the
  active seat, requesting surface, and current pointer-grab serial before the
  compositor enters an interactive mode; all such operations are rejected
  while the session is locked. Direct Virtio DRM probes generated real pointer
  presses and confirmed accepted move serial `39` and resize serial `54`. A
  forged move request using serial `2147483647` was rejected without changing
  compositor state.
- `xdg-activation-v1` provides standards-based, single-use application focus
  tokens alongside Hyper's private shell IPC. wlroots verifies token serials
  and source focus; Hyper additionally requires its active seat, an explicit
  source surface, a mapped managed XDG target, an unlocked session, and a
  ten-second token lifetime. Direct Virtio DRM probes confirmed an authorized
  pointer-generated token activated its target, a token without seat/surface
  authority was rejected, an otherwise valid request was rejected while
  Waylock held the session lock, and an eleven-second-old token was unknown and
  could not activate anything.
- Hyper now owns a lazy, supervised rootless XWayland server for legacy X11
  compatibility rather than depending on Hyprland or another desktop. Managed
  X11 windows join the Hyper application stage, receive keyboard and pointer
  focus, honor output reconfiguration, can be closed by Hyper's system binding,
  and restore focus to native Wayland applications when they leave. Override-
  redirect surfaces retain their requested geometry but cannot steal keyboard
  focus; ordinary X11 activation requests set urgency instead of bypassing
  Hyper's focus policy. Direct Virtio DRM acceptance rendered XTerm visibly,
  delivered `x11input` through a virtual hardware keyboard, closed Xmessage via
  `Ctrl+Alt+W`, restarted the lazy XWayland process, and proved that an Xmessage
  mapped during Waylock remained unfocused and completely hidden behind the
  solid `0x112233` secure-lock surface. The install package and both ISO package
  manifests now require `xorg-xwayland`.
- Relative pointer delivery and compositor-enforced locked/confined pointer
  motion are implemented together: lock requests retain raw relative events
  without moving the cursor, confinement clips both relative and absolute
  motion to the committed surface region, focus transitions activate and
  deactivate constraints, and lock cursor hints are honored on release.
- Cooperative Wayland probe clients confirmed lock activation and confined
  absolute motion. Confinement remained inside the client-provided 20x20 region
  while the host cursor moved far outside it. The nested Wayland backend emits
  absolute motion only, so raw locked-relative delivery remains a direct
  libinput/hardware acceptance item rather than being claimed from this test.
- Swipe, pinch, and hold gestures are forwarded from wlroots cursor events to
  focused clients through pointer-gestures-v1, including activity accounting,
  scale, rotation, finger count, and cancellation state.
- Touchscreens are hotplug-tracked as first-class seat devices. Touch down,
  surface-local motion, release, cancellation, frame grouping, focus, and idle
  activity are forwarded without emulating a mouse. This was tested in the
  direct SDDM Hyper session on `seat0` with a uinput touchscreen and a real
  Wayland touch client: the seat advertised touch capability and the client
  received down, changed motion coordinates, and release before the virtual
  device was cleanly removed. The default SDDM session was restored to
  Hyprland after the acceptance run.
- A seat-scoped text-input-v3/input-method-v2 relay now carries activation,
  surrounding text, content metadata, preedit, committed text, deletion,
  keyboard grabs, and cursor-relative input-method popups. A purpose-built pair
  of Wayland clients verified the complete round trip in the nested VM:
  text-input enter, input-method activation, `relay-ok` commit delivery, serial
  synchronization, and popup cursor-rectangle placement all succeeded.

The direct Arch VM session is now verified as `Type=wayland` and
`Desktop=HyperShell`. wlroots opened `/dev/dri/card0`, created a DRM GBM
allocator, initialized libinput, modeset the Virtio `Virtual-1` output, launched
the QML shell, and launched/closed QTerminal with matching systemd-scope
lifecycle. The guarded launcher fallback was independently verified by forcing
the compositor to exit during startup. Hyprland remains the configured default.

The shell privilege boundary is process-bound rather than app-ID-bound. The
compositor records the PID it launched for the QML system shell, grants the
full-display shell role only to Wayland surfaces from that PID, and accepts its
control IPC connection only when `SO_PEERCRED` reports the same PID and UID.
A same-UID probe was disconnected without receiving the IPC handshake, and a
Foot client claiming `app-id=hyper-shell` was explicitly rejected and retained
as an ordinary managed application. The compositor also supervises the shell
PID through `SIGCHLD`: a purpose-built `/bin/true` shell-crash test terminated
the compositor with status 1, which the guarded session launcher converts into
the Hyprland recovery path without the former socket-wait delay.

The first native system-broker slice now lives in the trusted QML shell
process. It reads NetworkManager and UPower state through the system D-Bus,
subscribes to property and service-owner changes, exposes guarded logind
suspend/reboot/power-off requests, and maintains the default PipeWire/PulseAudio
sink through libpulse rather than parsing command output. The system bar renders
explicit connected/offline/backend-unavailable network states, battery charge,
and live volume/mute state. Nested VM evidence captured the shell at the real
default-sink value, then changed the sink from 100% to 73%; the UI updated from
the PulseAudio subscription without a restart and the original volume was
restored after the test.

Hyper Shell also owns `org.freedesktop.Notifications` in a direct session and
renders bounded, plain-text notification cards with urgency, replacement,
expiry, close reasons, and action buttons. The exported D-Bus surface is
restricted to the four freedesktop methods and two specified signals; internal
QML dismissal/action helpers and inherited item-model methods are not exported.
The VM verified server identity, rendered critical and actionable notifications
through `notify-send`, and introspected the live bus object. A dedicated Qt test
now covers replacement IDs, action invocation, automatic expiry, explicit
closure, and protocol close reasons.

The broker now discovers BlueZ adapters and connected devices through the
standard object-manager API, follows adapter/device property changes, and can
request adapter power changes through `org.freedesktop.DBus.Properties`. A
single quick-settings surface opens from the status pill or `Ctrl+Alt+S` and
provides live volume/mute controls, explicit network and Bluetooth state, plus
two-step suspend/restart/shutdown confirmation. Shared `HyperButton` and
`HyperCheckBox` controls keep contrast, hover, focus, danger styling, and hit
targets consistent instead of relying on unreadable platform-default buttons.
The panel was rendered and captured through Hyper's own screencopy path in the
nested VM; the VM has no Bluetooth adapter, so physical adapter/device behavior
remains a hardware acceptance item.

The direct shell now receives a stable compositor-assigned ID for every native
Wayland toplevel and maintains an authoritative surface model containing title,
application identity, process identity, and focus state. The system bar renders
that model as compact task controls, and the application rail distinguishes the
active application from merely running applications. Clicking either control
uses the process-authenticated compositor channel instead of allowing QML to
manipulate Wayland focus directly. A local-socket lifecycle test covers add,
focus, title update, removal, and reconnect snapshots. That test also exposed
and fixed two lifecycle defects: a coalesced `connected` plus snapshot read
could discard the snapshot, and `QLocalSocket` teardown could invoke reconnect
logic after dependent model members had already been destroyed. Normal and
AddressSanitizer test suites now cover both paths.

The complete model-integrated ISO was booted under non-Secure-Boot OVMF,
installed onto a fresh 96 GiB virtual disk, removed from the virtual optical
drive, and booted from the installed system. SDDM selected Hyper Shell, accepted
the installed user login, launched the direct wlroots session, and
`Ctrl+Alt+T` opened a supervised terminal whose active state appeared in both
the rail and task strip. A Secure-Boot OVMF attempt correctly refused the
unsigned development image; the installation documentation now states this
boundary instead of implying Secure Boot support. The installer exercise also
exposed systemd-boot's warning that a default VFAT mount made its random seed
world-readable. The ESP is now mounted and persisted with `umask=0077`, and the
post-install verifier treats that protection as a required gate.

Fresh installations now use an explicit Btrfs `@` root plus separate `@home`,
`@var_log`, and `@snapshots` subvolumes. A pre-transaction libalpm hook creates
a writable root rollback snapshot before package upgrades/removals and preserves
the exact kernel, initramfs, and available CPU microcode images that belong to
that snapshot on the ESP. It emits a corresponding systemd-boot entry with the
snapshot subvolume in `rootflags` and retains the newest three checkpoints.
The snapshot implementation was exercised against a loop-backed Btrfs volume;
the resulting subvolume, preserved boot payload, and UUID-bound rollback entry
were inspected directly. Legacy ext4 development installs skip the hook rather
than having all package transactions blocked, while the current workstation
verifier requires Btrfs and the hook on new installations.

The package pipeline supports detached package signatures, a signed repository
database, and export of the corresponding public key when
`HYPER_REPO_SIGNING_KEY` is supplied. The installer enrolls that public key in
both the live and target pacman keyrings, changes the installed Hyper repository
from `TrustAll` to mandatory package signatures, and never places private key
material in the image. Unsigned repositories remain an explicit development
mode and are reported as such by workstation verification.

A packaged headless runtime test now boots the real compositor and QML shell on
a wlroots headless output, probes the compatible Wayland protocol subset with
Foot and QTerminal, captures an actual frame, rejects an unauthorized IPC peer,
rejects a forged `hyper-shell` app ID, and kills the trusted shell to prove a
status-1 compositor exit. Its first run exposed two real teardown defects: an
XDG decoration listener retained a freed toplevel, and an XWayland dissociation
path double-destroyed a scene subtree already owned by the Wayland surface.
Both lifetimes were corrected. The complete runtime test now passes in normal
and AddressSanitizer builds, alongside all Qt tests. Full DMA-BUF/export/image-
capture globals remain covered by the normal nested/direct protocol gate; the
headless mode explicitly excludes only globals that cannot exist with a Pixman
headless allocator.

Keyboard-shortcuts-inhibit-v1 is now advertised and enforced per focused
surface and seat. Remote-desktop, VM, and game clients can receive their own
shortcuts while focused; inhibitors deactivate on focus loss and throughout a
secure session lock. Hyper retains only the explicit emergency chord
`Ctrl+Alt+Escape`. The earlier broad `Alt+Escape` compositor exit was removed,
eliminating an unsafe accidental-session-termination path. The protocol is now
part of both full and headless registry acceptance.

These checks prove the direct session path on Virtio, not on NVIDIA. Direct RTX
4090 DRM/GBM, hardware rendering/encoding, Sunshine capture, application-level
pointer-constraint acceptance, real Fcitx/Maliit acceptance, and atomic
update/rollback remain required before hardware acceptance.

The package and image-installation path is now verified separately: a generated
UEFI ArchISO completed a guarded install onto a disposable 70 GiB qcow2 disk,
rebooted through systemd-boot into the installed system, reached SDDM, started
the installed Hyper Shell session, and launched a managed application. The ISO
also embeds Sunshine, NVIDIA/CUDA, llama.cpp, the GGML CUDA backend, SSH, a
local Hyper package repository, and a post-install hardware verifier. Real
NVIDIA and Sunshine capture remain hardware acceptance gates.

## Milestones

1. Nested compositor, one output, XDG clients, deterministic full-screen stage.
2. Application lifecycle, task switching, close/focus behavior, keyboard and touch.
3. System broker, notifications, audio/network/power surfaces, local inference UI.
4. SDDM Hyper Shell session with automatic fallback to Hyprland.
5. NVIDIA direct-display validation, Sunshine streaming, multi-output policy.
6. Signed image integration, atomic updates, rollback, and production acceptance suite.
