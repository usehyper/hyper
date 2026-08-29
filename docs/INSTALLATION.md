# Hyper Workstation Installation Strategy

Current verified signed, model-integrated artifact:

- Path: `/home/hyper/Hyper-Workstation/hyper-workstation-2026.08.21-x86_64.iso`
- Size: `20,867,094,528` bytes
- SHA-256: `3e4f165dbc7a27acb17fffcc4e48c5f3d91bdc59e92a22f88f203b0a666d9495`
- Hyper Shell package: `0.1.0-6`

The VM disk is a development artifact, not the production installer. Copying
its qcow2 filesystem byte-for-byte onto the workstation would also copy VM
device assumptions, machine identity, stale logs, and storage layout.

## Production path

Build a reproducible Arch ISO using `archiso`. The ISO installs a clean base and
then installs a signed Hyper Shell package plus an explicit workstation package
set:

- Linux kernel and firmware
- NVIDIA proprietary driver, utilities, and DRM modesetting
- SDDM, Hyper Shell, and Hyprland recovery session
- NetworkManager, PipeWire, and xdg-desktop-portal support
- BlueZ, UPower, the wlroots/GTK portal backends, and a graphical polkit agent
- OpenSSH enabled independently of the graphical session
- Sunshine enabled after NVIDIA validation
- llama.cpp built with CUDA and managed by systemd
- a checksum-verified Qwen3.8 27B model and MTP draft provisioner

Keep model artifacts outside ordinary source control. `prepare-archiso.sh` can
embed a locally supplied, checksum-pinned bundle so the installed workstation
is ready on first boot; a model-less integration ISO remains available for
testing the OS layer without duplicating large artifacts.

## Safe rollout

1. Build and test the package and ISO in the VM.
2. Install onto a separate SSD in the RTX 4090 workstation.
3. Keep Hyprland as the default and Hyper Shell selectable in SDDM.
4. Validate NVIDIA DRM/GBM, CUDA inference, NVENC, Sunshine, input, suspend,
   reboot, SSH recovery, and compositor-failure fallback.
5. Promote Hyper Shell to the default only after every acceptance gate passes.

## Build artifacts

Build the native Arch package:

```bash
./scripts/build-arch-package.sh
```

Prepare and build the bootable ISO:

```bash
./scripts/prepare-archiso.sh
sudo mkarchiso -v \
  -w dist/archiso-work \
  -o dist/iso \
  dist/archiso-profile
```

The current development image is not signed for Secure Boot. Disable Secure
Boot in firmware before booting the installer. Secure Boot support requires a
separately protected signing key and enrolled trust chain; it must not be
simulated with a repository-owned private key.

The installed root uses Btrfs subvolumes for `/`, `/home`, `/var/log`, and
snapshot storage. Before every package upgrade or removal, pacman's Hyper hook
creates a root snapshot and copies the matching kernel and initramfs into the
protected EFI partition. The three newest snapshots appear as **Hyper
rollback** entries in the systemd-boot menu, so a broken compositor, shell,
driver, or kernel update can be booted with its matching userspace and kernel.
Create an additional checkpoint manually with:

```bash
sudo hyper-system-snapshot --create before-experiment
```

Production package repositories must be signed. Set
`HYPER_REPO_SIGNING_KEY` to the fingerprint of an offline-controlled GPG key
when running both `build-arch-package.sh` and `prepare-archiso.sh`. The package,
repository database, and exported public key are then bundled together. The
installer enrolls only the public key and configures pacman to reject unsigned
Hyper packages. The private key is never copied into the profile or ISO.

The first verified build produced a BIOS/UEFI bootable ISO containing the
native Hyper compositor, QML shell, SDDM session, Hyprland recovery session,
NVIDIA open kernel modules and userspace driver, CUDA, llama.cpp with the CUDA
GGML backend, SSH, NetworkManager, PipeWire, Firefox, QTerminal, and Thunar.

The full workstation image embeds a checksum-pinned Qwen3.8 27B Q3_K_M model
and Q4_K_M MTP draft. The files are verified while building the image, copied
into `/var/lib/hyper/models` during installation, and verified again before the
inference service is enabled. The llama.cpp service listens only on
`127.0.0.1:8080` and reproduces the host's validated 98,304-token,
continuous-batching, quantized-KV, Flash Attention, GPU-offload, and MTP
speculative-decoding configuration.

The ISO includes a guarded UEFI target-disk installer:

```bash
sudo install-hyper-workstation --disk /dev/nvme0n1
```

The installer refuses non-block devices, mounted disks, disks smaller than
64 GiB, and non-UEFI boots. Before changing a disk it requires the operator to
type the exact target device in an `ERASE` confirmation and to enter the new
user password twice. Hyper Shell is preselected after installation; Hyprland
remains an SDDM recovery session and the Hyper launcher falls back to it when
the compositor fails during startup.

The complete path has been exercised against a disposable 96 GiB qcow2 disk:
the ISO booted under OVMF, partitioned and formatted the disk, resolved both
the embedded Hyper repository and official LizardByte Sunshine repository,
installed the full package set, generated initramfs and systemd-boot, rebooted
from the installed disk, reached SDDM, logged into Hyper Shell, and launched a
managed QTerminal surface with `Ctrl+Alt+T`.

The final `0.1.0-6` model-integrated image repeated that complete test from a
fresh disk. It copied and checksum-verified both embedded GGUF files, enrolled
the package signing key, configured exactly one signature-required Hyper
repository, enabled SSH and the hardware/inference services, rebooted from the
installed disk, started Hyper Shell, launched a managed terminal, and created
bootable Btrfs rollback entries before a signed package reinstall. Sunshine
started automatically in the user session, discovered Hyper Compositor's
Wayland screencopy protocol, selected the Virtio monitor, and exposed its local
configuration UI. Only the intentionally unavailable NVIDIA DRM, NVENC, and
GPU inference gates remain for direct RTX 4090 validation.

Run the installed acceptance preflight with:

```bash
sudo hyper-workstation-verify
```

The verifier checks the compositor, shell, fallback launcher, enabled network,
SSH and display-manager services, NVIDIA visibility and DRM modesetting, GGML
CUDA backend, binary linkage, Sunshine, signed repository configuration, Btrfs
rollback support, and model provisioning. The nested Virtio installation
passes every platform, package, rollback, Sunshine, and model-integrity gate.
It reports only NVIDIA DRM and GPU inference as unavailable; those gates
require the RTX 4090 machine.

Hyper Shell routes generic file/device portals to GTK and screen capture to the
wlroots backend through `hypershell-portals.conf`. The session launcher imports
the actual `wayland-hyper` socket into the user manager before restarting portal
backends and Sunshine, preventing either service from retaining a stale
Hyprland socket after a session switch. The installer globally enables the
polkit authentication agent and enables NetworkManager and Bluetooth at the
system level.

After logging into the direct **Hyper Shell** session on the RTX workstation,
run the strict end-to-end acceptance gate as that desktop user, not through
`sudo`:

```bash
hyper-workstation-acceptance
```

Use `--json` for automation. Each run preserves a JSON summary, compositor and
Sunshine journals, GPU process data, inference request/response, and a real
Wayland screenshot under
`~/.local/state/hyper-shell/acceptance/<UTC timestamp>/`. The command fails
unless the direct DRM/GBM session, RTX 4090 renderer, screencopy path, NVENC,
27B llama.cpp completion, CUDA allocation, SSH, and recovery launcher all pass.

These artifacts—not a cloned VM disk—are the durable way to install and
reproduce Hyper Workstation.
