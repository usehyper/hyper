# Hyper Shell

Hyper Shell is a controlled Wayland compositor and product shell for the Hyper X workstation. It is not a theme for an existing desktop. It owns application surfaces, navigation, focus, lifecycle, and system UI.

The production compositor core uses wlroots 0.20 while the Qt Quick/QML shell
runs as its privileged system UI. The earlier Qt Wayland compositor is retained
only as a prototype during the migration. See
`docs/ADR-001-COMPOSITOR-CORE.md`.

## Current milestone

The current milestone is a selectable direct SDDM session that owns DRM and
input, launches the privileged shell, and hosts ordinary Wayland applications
on its own `wayland-hyper` socket. A guarded launcher falls back to Hyprland
when the compositor fails during startup.

The current implementation also provides manifest-driven application launch,
per-application systemd scopes, startup deadlines, process-to-surface identity,
existing-surface activation, and crash-loop cooldown protection.

```bash
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Debug
cmake --build build
ctest --test-dir build --output-on-failure
./scripts/run-nested.sh
./scripts/protocol-smoke-test.sh wayland-hyper
```

The build produces two executables during migration:

- `hyper-shell` — the QML product shell/client, plus the legacy Qt compositor
  prototype.
- `hyper-compositor` — the modular wlroots production compositor core.

Run the new compositor nested while the shell/client split is under development:

```bash
WLR_BACKENDS=wayland WLR_RENDERER=pixman \
  ./build/hyper-compositor -S wayland-hyper-next \
  -s 'HYPER_EXTERNAL_COMPOSITOR=1 QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software ./build/hyper-shell --client'
./scripts/protocol-smoke-test.sh wayland-hyper-next
```

Inside Hyper Shell:

- Click the application rail to launch AI, browser, files, or terminal.
- `Ctrl+Alt+T` launches the terminal.
- `Ctrl+Alt+A` opens the local llama.cpp interface.
- `Ctrl+Alt+Tab` switches to the next application.
- `Ctrl+Alt+Shift+Tab` switches to the previous application.
- `Ctrl+Alt+W` closes the active application.

## Verified VM gates

On the Arch VM, the direct SDDM session has been verified as a real Wayland
session using the Virtio DRM/GBM device and libinput. The compositor and shell
remain active together; `Ctrl+Alt+T` launches a managed terminal surface and
`Ctrl+Alt+W` closes it and its systemd scope. The startup wrapper's Hyprland
fallback has also been exercised with an intentional compositor failure.

This proves the session path on Virtio graphics. It does **not** prove direct
NVIDIA GBM/DRM, hardware encoding, or Sunshine capture on the RTX 4090.

## Installable session

The project installs a non-default SDDM Wayland session and a guarded session
launcher. A startup failure within 30 seconds returns to `start-hyprland` when
that recovery command is available.

```bash
cmake --install build --prefix /usr
```

Select **Hyper Shell** from SDDM for direct-display testing. Do not change the
configured default session until the DRM, input, Sunshine, and recovery gates
in `docs/ARCHITECTURE.md` have passed.

## Arch package and ISO

The compositor and shell build as a native Arch package, and the repository can
prepare a BIOS/UEFI ArchISO profile with the Hyper workstation package set:

```bash
./scripts/build-arch-package.sh
./scripts/prepare-archiso.sh
```

See `docs/INSTALLATION.md` for the ISO build and safe rollout path.

The model-integrated ISO contains the pinned Qwen3.8 27B Q3_K_M model, its MTP
draft model, the exact CUDA-aware llama.cpp runtime configuration validated on
the RTX 4090 host, and checksum-based post-install acceptance checks.
