# immortalwrt-x86

Custom ImmortalWrt x86/64 firmware builds. See Releases for downloads.

## Spec

- Target: x86/64, profile `generic`, built with the official ImageBuilder
- Included: PassWall, OpenClash, HomeProxy, Docker
  (dockerman + docker + dockerd + docker-compose)
- All zh-cn LuCI language packs for the installed components
  (base, firewall, package-manager, PassWall, HomeProxy, dockerman;
  OpenClash ships its own Chinese UI)
- Rootfs partition: upstream default + 2 GiB (25.12.2: 300 + 2048 = 2348 MiB)
- Only combined `.img.gz` images (ext4/squashfs x UEFI/Legacy BIOS);
  no VM images, no ISO
- Default login: 192.168.1.1, user `root`, no password

## Automation

`.github/workflows/build.yml` runs every Monday ~10:23 Beijing time.
It checks the latest stable ImmortalWrt release; if that version has no
Release in this repo yet, it builds the firmware with `build.sh` and
publishes it as `v<version>`. Snapshot builds are ignored.

Manual run: Actions -> "Weekly ImmortalWrt x86/64 check and build" ->
Run workflow (optionally set a version, or force a rebuild).

## Build locally

```sh
./build.sh 25.12.2 dist
```
