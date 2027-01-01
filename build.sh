#!/usr/bin/env bash
# Build Elvis's custom ImmortalWrt x86/64 firmware with the official ImageBuilder.
#
# Spec (2026-12-26):
#   - target x86/64, profile generic
#   - PassWall, OpenClash, HomeProxy, Docker (dockerman + docker + dockerd + docker-compose),
#     Docker CE LuCI app (luci-app-docker), DDNSTO (official linkease apk
#     packages fetched at build time; not in the ImmortalWrt feed),
#     OpenSSH SFTP server, Argon theme, ttyd, DiskMan, ZeroTier
#   - all zh-cn LuCI language packs for the installed components
#     (OpenClash ships its own Chinese UI and has no separate i18n package)
#   - rootfs partition = upstream default + 2 GiB (25.12.2: 300 + 2048 = 2348 MiB)
#   - only combined .img.gz images (ext4/squashfs x UEFI/Legacy BIOS);
#     no VM images (qcow2/vdi/vmdk/vhdx), no ISO, no rootfs tarball
#   - plus a "pure" variant: official default packages only, no added
#     plugins, same +2 GiB rootfs expansion, files named *-pure.img.gz
#     (about 20 MB; install plugins online after flashing if needed)
#   - default LAN IP 192.168.5.1 (both variants, via uci-defaults;
#     applies on fresh flash / factory reset, not when keeping settings)
#
# Usage: ./build.sh <version> [output-dir]
set -euo pipefail
umask 022

VERSION="${1:?usage: build.sh <version> [output-dir]}"
OUT="${2:-dist}"
BASE="https://downloads.immortalwrt.org/releases/${VERSION}/targets/x86/64"
IB_FILE="immortalwrt-imagebuilder-${VERSION}-x86-64.Linux-x86_64.tar.zst"

PACKAGES="luci-app-passwall luci-app-openclash luci-app-homeproxy luci-app-dockerman"
PACKAGES="${PACKAGES} docker dockerd docker-compose luci-app-docker"
PACKAGES="${PACKAGES} ddnsto luci-app-ddnsto luci-compat luci-lua-runtime"
PACKAGES="${PACKAGES} openssh-sftp-server luci-theme-argon luci-app-ttyd"
PACKAGES="${PACKAGES} luci-app-diskman zerotier luci-app-zerotier"
PACKAGES="${PACKAGES} luci-i18n-base-zh-cn luci-i18n-firewall-zh-cn"
PACKAGES="${PACKAGES} luci-i18n-package-manager-zh-cn luci-i18n-passwall-zh-cn"
PACKAGES="${PACKAGES} luci-i18n-homeproxy-zh-cn luci-i18n-dockerman-zh-cn"
PACKAGES="${PACKAGES} luci-i18n-docker-zh-cn luci-i18n-ddnsto-zh-cn"
PACKAGES="${PACKAGES} luci-i18n-argon-config-zh-cn luci-i18n-ttyd-zh-cn"
PACKAGES="${PACKAGES} luci-i18n-diskman-zh-cn luci-i18n-zerotier-zh-cn"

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

# DDNSTO is not in the ImmortalWrt feed; fetch the official linkease
# apk packages (standard build, x86_64) into the ImageBuilder package
# directory. apk repositories expect canonical <name>-<version>.apk
# filenames, so index once, read versions back, rename, re-index.
DDNSTO_BASE="https://fw.koolcenter.com/binary/ddnsto/openwrt"
DDNSTO_VERSION="$(curl -fsSL --retry 3 "${DDNSTO_BASE}/VERSION" | tr -d '[:space:]')"
echo "Fetching DDNSTO ${DDNSTO_VERSION} apk packages ..."
curl -fsSL --retry 3 "${DDNSTO_BASE}/standard-apk/${DDNSTO_VERSION}/ddnsto_x86_64.apk" \
  -o packages/ddnsto_x86_64.apk
curl -fsSL --retry 3 "${DDNSTO_BASE}/luci-app-ddnsto.apk" -o packages/luci-app-ddnsto.apk
curl -fsSL --retry 3 "${DDNSTO_BASE}/luci-i18n-ddnsto-zh-cn.apk" \
  -o packages/luci-i18n-ddnsto-zh-cn.apk
# A fresh ImageBuilder has no local apk signing key yet (it is normally
# generated during make image); package_index signing fails without it.
if [ ! -s keys/local-private-key.pem ] || [ ! -s keys/local-public-key.pem ]; then
  staging_dir/host/bin/openssl ecparam -name prime256v1 -genkey -noout \
    -out keys/local-private-key.pem
  sed -i '1s/^/untrusted comment: Local build key\n/' keys/local-private-key.pem
  staging_dir/host/bin/openssl ec -in keys/local-private-key.pem -pubout \
    > keys/local-public-key.pem
  sed -i '1s/^/untrusted comment: Local build key\n/' keys/local-public-key.pem
fi
make package_index
APK_BIN="staging_dir/host/bin/apk"
APK_ROOT="${WORK}/apk-root"
mkdir -p "${APK_ROOT}"
# apk refuses to create a database as non-root without --usermode
# (GitHub runners are non-root), and refuses --usermode as root.
APK_USERMODE=""
if [ "$(id -u)" -ne 0 ]; then
  APK_USERMODE="--usermode"
fi
"${APK_BIN}" --root "${APK_ROOT}" add --initdb ${APK_USERMODE} \
  --allow-untrusted > /dev/null
for pair in "ddnsto ddnsto_x86_64.apk" \
            "luci-app-ddnsto luci-app-ddnsto.apk" \
            "luci-i18n-ddnsto-zh-cn luci-i18n-ddnsto-zh-cn.apk"; do
  set -- ${pair}
  pkg_version="$("${APK_BIN}" --root "${APK_ROOT}" --allow-untrusted \
    --repository packages/packages.adb query --format json "$1" \
    | sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' | head -n 1)"
  if [ -z "${pkg_version}" ]; then
    echo "ERROR: could not read version of $1 from package index" >&2
    exit 1
  fi
  mv "packages/$2" "packages/$1-${pkg_version}.apk"
  echo "DDNSTO package: $1 ${pkg_version}"
done
make package_index

# Default LAN IP 192.168.5.1 on fresh flash / factory reset.
mkdir -p "${WORK}/files/etc/uci-defaults"
cat > "${WORK}/files/etc/uci-defaults/99-default-lan-ip" <<'EOF'
#!/bin/sh
uci -q set network.lan.ipaddr='192.168.5.1'
uci -q commit network
exit 0
EOF
chmod +x "${WORK}/files/etc/uci-defaults/99-default-lan-ip"

echo "Building plugin version ..."
make image PROFILE=generic ROOTFS_PARTSIZE="${ROOTFS_PARTSIZE}" \
  PACKAGES="${PACKAGES}" FILES="${WORK}/files"

# Pure version: official default packages only, no added plugins,
# same rootfs expansion. Built into a separate output directory.
echo "Building pure version (no added plugins) ..."
make image PROFILE=generic ROOTFS_PARTSIZE="${ROOTFS_PARTSIZE}" PACKAGES="" \
  FILES="${WORK}/files" BIN_DIR="${WORK}/pure-bin"

cd bin/targets/x86/64

# Verify every required package really landed in the image manifest.
MANIFEST="immortalwrt-${VERSION}-x86-64-generic.manifest"
for pkg in luci-app-passwall luci-app-openclash luci-app-homeproxy luci-app-dockerman \
           docker dockerd docker-compose luci-app-docker \
           ddnsto luci-app-ddnsto openssh-sftp-server luci-theme-argon \
           luci-app-ttyd luci-app-diskman zerotier luci-app-zerotier \
           luci-i18n-base-zh-cn luci-i18n-firewall-zh-cn \
           luci-i18n-package-manager-zh-cn luci-i18n-passwall-zh-cn \
           luci-i18n-homeproxy-zh-cn luci-i18n-dockerman-zh-cn \
           luci-i18n-docker-zh-cn luci-i18n-ddnsto-zh-cn \
           luci-i18n-argon-config-zh-cn luci-i18n-ttyd-zh-cn \
           luci-i18n-diskman-zh-cn luci-i18n-zerotier-zh-cn; do
  grep -q "^${pkg} - " "${MANIFEST}" || { echo "ERROR: ${pkg} missing from manifest" >&2; exit 1; }
done

shopt -s nullglob
IMAGES=("immortalwrt-${VERSION}-x86-64-generic-"*-combined*.img.gz)
if [ "${#IMAGES[@]}" -ne 4 ]; then
  echo "ERROR: expected 4 combined .img.gz images, got ${#IMAGES[@]}: ${IMAGES[*]}" >&2
  exit 1
fi

cp "${IMAGES[@]}" "${MANIFEST}" "${OUT}/"

# Pure images get a -pure suffix so they can sit in the same Release.
PURE_MANIFEST_SRC="${WORK}/pure-bin/immortalwrt-${VERSION}-x86-64-generic.manifest"
for pkg in luci-app-passwall luci-app-openclash luci-app-homeproxy \
           luci-app-dockerman luci-app-docker ddnsto luci-app-ddnsto \
           openssh-sftp-server luci-theme-argon luci-app-ttyd \
           luci-app-diskman zerotier luci-app-zerotier \
           docker dockerd; do
  if grep -q "^${pkg} - " "${PURE_MANIFEST_SRC}"; then
    echo "ERROR: ${pkg} unexpectedly present in pure manifest" >&2
    exit 1
  fi
done
PURE_IMAGES=("${WORK}/pure-bin/immortalwrt-${VERSION}-x86-64-generic-"*-combined*.img.gz)
if [ "${#PURE_IMAGES[@]}" -ne 4 ]; then
  echo "ERROR: expected 4 pure combined .img.gz images, got ${#PURE_IMAGES[@]}" >&2
  exit 1
fi
for img in "${PURE_IMAGES[@]}"; do
  base="$(basename "${img}" .img.gz)"
  cp "${img}" "${OUT}/${base}-pure.img.gz"
done
cp "${PURE_MANIFEST_SRC}" "${OUT}/immortalwrt-${VERSION}-x86-64-generic-pure.manifest"
cd "${OUT}"
sha256sum immortalwrt-"${VERSION}"-x86-64-generic-*-combined*.img.gz > sha256sums.txt

print_table() {
  # $1 = "plugin" or "pure"
  echo "| File | Filesystem | Boot | SHA256 |"
  echo "| --- | --- | --- | --- |"
  while read -r hash file; do
    case "${file}" in
      *-pure.img.gz) [ "$1" = "pure" ] || continue ;;
      *)             [ "$1" = "plugin" ] || continue ;;
    esac
    case "${file}" in
      *ext4*efi*)    fs="ext4";     boot="UEFI" ;;
      *ext4*)        fs="ext4";     boot="Legacy BIOS" ;;
      *squashfs*efi*) fs="squashfs"; boot="UEFI" ;;
      *squashfs*)    fs="squashfs"; boot="Legacy BIOS" ;;
      *)             fs="?";        boot="?" ;;
    esac
    echo "| ${file} | ${fs} | ${boot} | \`${hash}\` |"
  done < sha256sums.txt
}

{
  echo "Custom ImmortalWrt **${VERSION}** firmware for x86/64 (built with the official ImageBuilder). Two variants, both with the rootfs partition expanded by 2 GiB."
  echo
  echo "**Rootfs partition (both variants):** ${ROOTFS_PARTSIZE} MiB (default ${DEFAULT_ROOTFS} MiB + 2 GiB)."
  echo
  echo "**Default login:** 192.168.5.1, user \`root\`, no password (set one immediately). The LAN IP is set via uci-defaults and applies on fresh flash / factory reset, not when keeping settings on upgrade."
  echo
  echo "## Plugin version"
  echo
  echo "**Included:** PassWall, OpenClash, HomeProxy, Docker (dockerman + docker + dockerd + docker-compose), Docker CE LuCI app, DDNSTO, OpenSSH SFTP server, Argon theme, ttyd, DiskMan, ZeroTier, all zh-cn LuCI language packs for the installed components (base, firewall, package-manager, PassWall, HomeProxy, dockerman, Docker CE, DDNSTO, Argon config, ttyd, DiskMan, ZeroTier; OpenClash ships its own Chinese UI)."
  echo
  print_table plugin
  echo
  echo "## Pure version (\`-pure\` files)"
  echo
  echo "Official default packages only, no added plugins; the only changes from upstream are the +2 GiB rootfs expansion and the default LAN IP above. About 20 MB per file. Install plugins online after flashing if needed."
  echo
  print_table pure
  echo
  echo "Notes:"
  echo
  echo "- Only enable one proxy app at a time (plugin version)."
  echo "- Writing the combined image rewrites the whole disk partition table. Back up any extra partitions (e.g. /opt Docker data) and configs first."
  echo "- Upgrading from 23.05.x: do not keep settings across the two major versions (opkg -> apk); flash clean and restore configs manually."
  echo "- Automation: a scheduled workflow checks weekly for a new stable ImmortalWrt release. If this version already has a Release here, the check ends without rebuilding or overwriting it; a new Release is published only for a new upstream stable version. Existing assets are replaced only by a manual workflow run with force checked."
} > RELEASE_NOTES.md

ls -lh "${OUT}"
echo "Done: ImmortalWrt ${VERSION} x86/64, rootfs ${ROOTFS_PARTSIZE} MiB"
