#!/usr/bin/env bash
set -euo pipefail

project_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
package_dir="${project_root}/dist/packages"
repo_dir="${project_root}/dist/repository"
profile_dir="${project_root}/dist/archiso-profile"
package_list="${project_root}/packaging/archiso/packages.x86_64.extra"
model_source=${HYPER_MODEL_SOURCE:-/var/lib/hyper/models}

command -v mkarchiso >/dev/null || { printf 'archiso is required: sudo pacman -S archiso\n' >&2; exit 1; }
command -v repo-add >/dev/null || { printf 'repo-add is required: sudo pacman -S pacman\n' >&2; exit 1; }

shopt -s nullglob
packages=("${package_dir}"/hyper-shell-*.pkg.tar.zst)
if ((${#packages[@]} == 0)); then
  printf 'No Hyper Shell package found; run scripts/build-arch-package.sh first.\n' >&2
  exit 1
fi

rm -rf -- "${repo_dir}" "${profile_dir}"
mkdir -p -- "${repo_dir}"
cp -- "${packages[@]}" "${repo_dir}/"
for package in "${packages[@]}"; do
  [[ -f $package.sig ]] && cp -- "$package.sig" "${repo_dir}/"
done
repo_add_args=()
if [[ -n ${HYPER_REPO_SIGNING_KEY:-} ]]; then
  repo_add_args=(-s -k "$HYPER_REPO_SIGNING_KEY")
  gpg --batch --export "$HYPER_REPO_SIGNING_KEY" \
    >"${repo_dir}/hyper-signing-key.gpg"
  [[ -s ${repo_dir}/hyper-signing-key.gpg ]] || {
    printf 'Unable to export Hyper repository signing key.\n' >&2
    exit 1
  }
fi
repo-add "${repo_add_args[@]}" "${repo_dir}/hyper-local.db.tar.zst" \
  "${repo_dir}"/*.pkg.tar.zst
if [[ -n ${HYPER_REPO_SIGNING_KEY:-} ]]; then
  for package in "${repo_dir}"/*.pkg.tar.zst; do
    gpg --batch --verify "$package.sig" "$package"
  done
  gpg --batch --verify "${repo_dir}/hyper-local.db.tar.zst.sig" \
    "${repo_dir}/hyper-local.db.tar.zst"
fi

cp -a /usr/share/archiso/configs/releng "${profile_dir}"
cat "${package_list}" >> "${profile_dir}/packages.x86_64"
cp -a "${project_root}/packaging/archiso/airootfs/." "${profile_dir}/airootfs/"
install -Dm644 "${project_root}/packaging/archiso/packages.target" "${profile_dir}/airootfs/opt/hyper/packages.target"
install -d "${profile_dir}/airootfs/opt/hyper/repository"
cp -a "${repo_dir}/." "${profile_dir}/airootfs/opt/hyper/repository/"

if [[ -f ${model_source}/model.gguf && -f ${model_source}/draft.gguf ]]; then
  printf 'Verifying the Qwen3.8 27B model bundle...\n'
  [[ $(stat -c %s "${model_source}/model.gguf") == 13301442912 ]]
  [[ $(sha256sum "${model_source}/model.gguf" | awk '{print $1}') == f4f54ae04a67b60a890049b5476579e76bd6d5895f0c391781eeb23dbe499140 ]]
  [[ $(stat -c %s "${model_source}/draft.gguf") == 2059049248 ]]
  [[ $(sha256sum "${model_source}/draft.gguf" | awk '{print $1}') == a120e79f1f517ecb2737005d446649b1d3431864330db2086a26f22b49a2be8d ]]
  install -d "${profile_dir}/airootfs/opt/hyper/models"
  ln "${model_source}/model.gguf" "${profile_dir}/airootfs/opt/hyper/models/model.gguf" \
    || cp --reflink=auto "${model_source}/model.gguf" "${profile_dir}/airootfs/opt/hyper/models/model.gguf"
  ln "${model_source}/draft.gguf" "${profile_dir}/airootfs/opt/hyper/models/draft.gguf" \
    || cp --reflink=auto "${model_source}/draft.gguf" "${profile_dir}/airootfs/opt/hyper/models/draft.gguf"
  printf 'Verified model bundle included in the ArchISO profile.\n'
else
  printf 'WARNING: no model bundle at %s; the ISO will require hyper-model-provision after installation.\n' "$model_source" >&2
fi
cat >> "${profile_dir}/pacman.conf" <<EOF

[hyper-local]
# prepare-archiso verifies signed artifacts before this profile is generated.
# The installed system independently enrolls the public key and requires
# signatures; mkarchiso itself uses the immutable file:// staging repository.
SigLevel = Never
Server = file://${repo_dir}

[lizardbyte]
SigLevel = Optional
Server = https://github.com/LizardByte/pacman-repo/releases/latest/download
EOF

sed -i -e 's/^iso_name=.*/iso_name="hyper-workstation"/' -e 's/^iso_publisher=.*/iso_publisher="Hyper Workstation"/' -e 's/^iso_application=.*/iso_application="Hyper Workstation Installer"/' "${profile_dir}/profiledef.sh"
cat >> "${profile_dir}/profiledef.sh" <<'EOF'
file_permissions["/usr/local/bin/install-hyper-workstation"]="0:0:755"
file_permissions["/usr/local/bin/hyper-workstation-verify"]="0:0:755"
airootfs_image_tool_options+=('-action' 'uncompressed@pathname("opt/hyper/models/*")')
EOF

printf 'ArchISO profile prepared at %s\n' "${profile_dir}"
printf 'Build with: sudo mkarchiso -v -w %q -o %q %q\n' "${project_root}/dist/archiso-work" "${project_root}/dist/iso" "${profile_dir}"
