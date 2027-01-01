# immortalwrt-x86

Custom ImmortalWrt x86/64 firmware builds. See Releases for downloads.

## Spec

Two variants in every Release, both with the rootfs partition expanded
by 2 GiB (upstream default + 2048 MiB; 25.12.2: 300 + 2048 = 2348 MiB):

- **Plugin version** (no suffix): PassWall, OpenClash, HomeProxy, Docker
  (dockerman + docker + dockerd + docker-compose), Docker CE LuCI app,
  DDNSTO, OpenSSH SFTP server, Argon theme, ttyd, DiskMan, ZeroTier,
  plus all zh-cn LuCI language packs for the installed components
  (base, firewall, package-manager, PassWall, HomeProxy, dockerman,
  Docker CE, DDNSTO, Argon config, ttyd, DiskMan, ZeroTier; OpenClash
  ships its own Chinese UI).
  DDNSTO is not in the ImmortalWrt feed; `build.sh` fetches the
  official linkease apk packages at build time
- **Pure version** (`-pure` suffix): official default packages only, no
  added plugins; the only changes from upstream are the +2 GiB rootfs
  expansion and the default LAN IP below. About 20 MB per file;
  install plugins online after flashing if needed

Common to both:

- Target: x86/64, profile `generic`, built with the official ImageBuilder
- Only combined `.img.gz` images (ext4/squashfs x UEFI/Legacy BIOS);
  no VM images, no ISO
- Default login: 192.168.5.1, user `root`, no password
  (LAN IP set via uci-defaults; applies on fresh flash / factory
  reset, not when keeping settings on upgrade)

## Automation

`.github/workflows/build.yml` runs every Monday ~10:23 Beijing time
as a check only. It looks up the latest stable ImmortalWrt release:

- If that version already has a Release in this repo, the run ends
  there: nothing is rebuilt and the existing Release is **not**
  overwritten.
- Only when upstream publishes a new stable version with no Release
  here yet does it build with `build.sh` and publish `v<version>`.
  Older Releases stay untouched. Snapshot builds are ignored.

Manual run: Actions -> "Weekly ImmortalWrt x86/64 check and build" ->
Run workflow. Without `force` it behaves like the weekly check (an
existing Release is skipped). Checking `force` rebuilds and replaces
the assets of the same version's Release; that is the only way an
existing Release gets overwritten.

## Build locally

```sh
./build.sh 25.12.2 dist
```
