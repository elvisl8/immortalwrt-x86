#!/usr/bin/env bash
# Build Elvis's custom ImmortalWrt x86/64 firmware with the official ImageBuilder.
#
# Spec (2026-12-26):
#   - target x86/64, profile generic
#   - PassWall, OpenClash, HomeProxy, Docker (dockerman + docker + dockerd + docker-compose)
#   - all zh-cn LuCI language packs for the installed components
#     (OpenClash ships its own Chinese UI and has no separate i18n package)
#   - rootfs partition = upstream default + 2 GiB (25.12.2: 300 + 2048 = 2348 MiB)
#   - only combined .img.gz images (ext4/squashfs x UEFI/Legacy BIOS);
#     no VM images (qcow2/vdi/vmdk/vhdx), no ISO, no rootfs tarball
#
# Usage: ./build.sh <version> [output-dir]
set -euo pipefail
umask 022

VERSION="${1:?usage: build.sh <version> [output-dir]}"
OUT="${2:-dist}"
BASE="https://downloads.immortalwrt.org/releases/${VERSION}/targets/x86/64"
IB_FILE="immortalwrt-imagebuilder-${VERSION}-x86-64.Linux-x86_64.tar.zst"

PACKAGES="luci-app-passwall luci-app-openclash luci-app-homeproxy luci-app-dockerman"
PACKAGES="${PACKAGES} docker dockerd docker-compose"
PACKAGES="${PACKAGES} luci-i18n-base-zh-cn luci-i18n-firewall-zh-cn"
PACKAGES="${PACKAGES} luci-i18n-package-manager-zh-cn luci-i18n-passwall-zh-cn"
PACKAGES="${PACKAGES} luci-i18n-homeproxy-zh-cn luci-i18n-dockerman-zh-cn"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"

cd "${WORK}"
echo "Downloading ImageBuilder for ImmortalWrt ${VERSION} ..."
curl -fLO "${BASE}/${IB_FILE}"
curl -fsSL "${BASE}/sha256sums" -o sha256sums
grep " \*${IB_FILE}\$" sha256sums | sed 's/ \*/  /' | sha256sum -c -

tar --zstd -xf "${IB_FILE}"
cd "immortalwrt-imagebuilder-${VERSION}-x86-64.Linux-x86_64"

DEFAULT_ROOTFS="$(sed -n 's/^CONFIG_TARGET_ROOTFS_PARTSIZE=//p' .config)"
ROOTFS_PARTSIZE="$((DEFAULT_ROOTFS + 2048))"
echo "Rootfs partition: default ${DEFAULT_ROOTFS} MiB + 2048 MiB = ${ROOTFS_PARTSIZE} MiB"

# Only combined .img.gz images: no VM formats, no ISO, no rootfs tarball.
sed -i -E \
  -e 's/^CONFIG_(ISO|QCOW2|VDI|VMDK|VHDX)_IMAGES=y/# CONFIG_\1_IMAGES is not set/' \
  -e 's/^CONFIG_TARGET_ROOTFS_TARGZ=y/# CONFIG_TARGET_ROOTFS_TARGZ is not set/' \
  .config

make image PROFILE=generic ROOTFS_PARTSIZE="${ROOTFS_PARTSIZE}" PACKAGES="${PACKAGES}"

cd bin/targets/x86/64

# Verify every required package really landed in the image manifest.
MANIFEST="immortalwrt-${VERSION}-x86-64-generic.manifest"
for pkg in luci-app-passwall luci-app-openclash luci-app-homeproxy luci-app-dockerman \
           docker dockerd docker-compose \
           luci-i18n-base-zh-cn luci-i18n-firewall-zh-cn \
           luci-i18n-package-manager-zh-cn luci-i18n-passwall-zh-cn \
           luci-i18n-homeproxy-zh-cn luci-i18n-dockerman-zh-cn; do
  grep -q "^${pkg} - " "${MANIFEST}" || { echo "ERROR: ${pkg} missing from manifest" >&2; exit 1; }
done

shopt -s nullglob
IMAGES=("immortalwrt-${VERSION}-x86-64-generic-"*-combined*.img.gz)
if [ "${#IMAGES[@]}" -ne 4 ]; then
  echo "ERROR: expected 4 combined .img.gz images, got ${#IMAGES[@]}: ${IMAGES[*]}" >&2
  exit 1
fi

cp "${IMAGES[@]}" "${MANIFEST}" "${OUT}/"
cd "${OUT}"
sha256sum immortalwrt-"${VERSION}"-x86-64-generic-*-combined*.img.gz > sha256sums.txt

{
  echo "Custom ImmortalWrt **${VERSION}** firmware for x86/64 (built with the official ImageBuilder)."
  echo
  echo "**Included:** PassWall, OpenClash, HomeProxy, Docker (dockerman + docker + dockerd + docker-compose), all zh-cn LuCI language packs for the installed components (base, firewall, package-manager, PassWall, HomeProxy, dockerman; OpenClash ships its own Chinese UI)."
  echo
  echo "**Rootfs partition:** ${ROOTFS_PARTSIZE} MiB (default ${DEFAULT_ROOTFS} MiB + 2 GiB)."
  echo
  echo "**Default login:** 192.168.1.1, user \`root\`, no password (set one immediately)."
  echo
  echo "| File | Filesystem | Boot | SHA256 |"
  echo "| --- | --- | --- | --- |"
  while read -r hash file; do
    case "${file}" in
      *ext4*efi*)    fs="ext4";     boot="UEFI" ;;
      *ext4*)        fs="ext4";     boot="Legacy BIOS" ;;
      *squashfs*efi*) fs="squashfs"; boot="UEFI" ;;
      *squashfs*)    fs="squashfs"; boot="Legacy BIOS" ;;
      *)             fs="?";        boot="?" ;;
    esac
    echo "| ${file} | ${fs} | ${boot} | \`${hash}\` |"
  done < sha256sums.txt
  echo
  echo "Notes:"
  echo
  echo "- Only enable one proxy app at a time."
  echo "- Writing the combined image rewrites the whole disk partition table. Back up any extra partitions (e.g. /opt Docker data) and configs first."
  echo "- Upgrading from 23.05.x: do not keep settings across the two major versions (opkg -> apk); flash clean and restore configs manually."
} > RELEASE_NOTES.md

ls -lh "${OUT}"
echo "Done: ImmortalWrt ${VERSION} x86/64, rootfs ${ROOTFS_PARTSIZE} MiB"
