#!/usr/bin/env bash
set -euo pipefail

project_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
pkgbuild_dir="${project_root}/packaging/arch"
dist_dir="${project_root}/dist/packages"
pkgver=$(sed -n 's/^pkgver=//p' "${pkgbuild_dir}/PKGBUILD")
archive="hyper-shell-${pkgver}.tar.gz"
work_dir=$(mktemp -d)
trap 'rm -rf -- "${work_dir}"' EXIT

mkdir -p -- "${dist_dir}" "${work_dir}/hyper-shell-${pkgver}"
tar -C "${project_root}" --exclude=.git --exclude=build --exclude=dist --exclude='*.pkg.tar.*' -cf - . | tar -C "${work_dir}/hyper-shell-${pkgver}" -xf -
tar -C "${work_dir}" -czf "${work_dir}/${archive}" "hyper-shell-${pkgver}"
cp -- "${pkgbuild_dir}/PKGBUILD" "${work_dir}/PKGBUILD"

makepkg_args=(--clean --cleanbuild --force --syncdeps --noconfirm)
if [[ -n ${HYPER_REPO_SIGNING_KEY:-} ]]; then
  makepkg_args+=(--sign --key "$HYPER_REPO_SIGNING_KEY")
fi
(cd -- "${work_dir}" && makepkg "${makepkg_args[@]}")

# A package filename is also pacman's cache identity. Keep only the artifacts
# from this build so an older package with the same version cannot be selected
# while assembling the image.
rm -f -- "${dist_dir}"/hyper-shell-*.pkg.tar.zst \
  "${dist_dir}"/hyper-shell-*.pkg.tar.zst.sig
find "${work_dir}" -maxdepth 1 -type f \
  \( -name 'hyper-shell-*.pkg.tar.zst' -o -name 'hyper-shell-*.pkg.tar.zst.sig' \) \
  -exec cp -- {} "${dist_dir}/" \;
printf 'Package written to %s\n' "${dist_dir}"
