# UFI Debian13 Kernel & Image Builder

[![build](https://github.com/bbllmaster/ufi-debian13-kernel-build/actions/workflows/build.yml/badge.svg)](https://github.com/bbllmaster/ufi-debian13-kernel-build/actions/workflows/build.yml)
[![release](https://img.shields.io/github/v/release/bbllmaster/ufi-debian13-kernel-build?display_name=tag)](https://github.com/bbllmaster/ufi-debian13-kernel-build/releases)
[![license](https://img.shields.io/github/license/bbllmaster/ufi-debian13-kernel-build)](LICENSE)
![kernel](https://img.shields.io/badge/kernel-6.19%20%7C%207.0-blue)

Builder for Debian 13 images on MSM8916 based 4G modem dongles. It compiles one kernel
`Image.gz`, assembles **multiple boot images** from readable device-tree sources, and
builds a Debian `rootfs`. Output is published as compressed release assets together with
the kernel `linux-image` / `linux-headers` packages.

> The design goal is: **one kernel + one rootfs + many boot variants**, so the same build
> can serve several boards and both overclocked / non-overclocked configurations.

## Supported kernels

| Kernel | Kernel ref (`msm8916-mainline/linux`) | Config | Release tag |
|---|---|---|---|
| 6.19 (default) | `wip/msm8916/6.19` | `configs/ufi001c-debian13-6.19-rc6.config` | `v1.0.x` |
| 7.0 | `wip/msm8916/7.0` | `configs/ufi001c-debian13-7.0.config` | `v1.1.0-linux7.0` |

Both kernels use the same device trees, boot variants, rootfs and deb packaging; only the
kernel source and config differ. The 7.0 config was produced by running `olddefconfig` on the
6.19 config against 7.0 and committing the result, so the two builds differ only in changes
that 7.0 itself requires.

## Supported devices

| Board | DTS prefix |
|---|---|
| UFI-001C / UFI-001B / UFI-W | `ufi001c`, `ufi001b` |
| UZ801 | `uz801` |
| SP970 | `sp970` |
| JZ02V10 | `jz02v10` |
| WF2 | `wf2` |

Each board ships in up to four boot variants:

- `<board>` — overclocked, full GPS/modem
- `<board>-nooc` — stock clocks, full GPS/modem
- `<board>-n-gps-modem` — overclocked, GPS/modem disabled (saves RAM)
- `<board>-n-gps-modem-nooc` — stock clocks, GPS/modem disabled

The differences live entirely in the device tree (`dtbs/*.dts`): the OPP table defines the
CPU frequencies and the reserved-memory nodes define whether modem/GPS memory is reserved.
The kernel binary itself is identical across all variants.

## Build Instructions

### Build locally

Tested on Debian 13 (arm64) and Ubuntu 24.04 (arm64). Cross-compiling from x86_64 also
works with an `aarch64-linux-gnu-` toolchain.

#### Quick

```bash
git clone https://github.com/bbllmaster/ufi-debian13-kernel-build.git
cd ufi-debian13-kernel-build
sudo ./build.sh
```

Everything is written to `out/` (22 `boot*.img`, `rootfs.img`), plus kernel debs in `kernel-debs/`.

For Linux 7.0, point the build at the 7.0 branch and config:

```bash
sudo KERNEL_REF=wip/msm8916/7.0 \
  KERNEL_CONFIG="$PWD/configs/ufi001c-debian13-7.0.config" ./build.sh
```

#### Detailed

1. Install dependencies:

   ```bash
   sudo apt install build-essential libncurses-dev libssl-dev bc flex bison libelf-dev \
     cpio rsync kmod wget xz-utils debootstrap e2fsprogs device-tree-compiler \
     dpkg-dev debhelper libdw-dev dwarves fakeroot zstd \
     android-sdk-libsparse-utils mkbootimg
   ```

2. Get the kernel source (pin a commit for reproducible builds):

   ```bash
   git clone https://github.com/msm8916-mainline/linux.git
   cd linux && git checkout wip/msm8916/6.19   # 7.0: wip/msm8916/7.0
   ```

3. Configure and compile:

   ```bash
   export ARCH=arm64
   # native arm64:
   export CC=gcc HOSTCC=gcc
   # cross compile from x86_64:
   # export CROSS_COMPILE=aarch64-linux-gnu- CC=aarch64-linux-gnu-gcc

   cp ../configs/ufi001c-debian13-6.19-rc6.config .config   # 7.0: configs/ufi001c-debian13-7.0.config
   sed -i 's/^CONFIG_LOCALVERSION=.*/CONFIG_LOCALVERSION="-lkiuyu-compile"/' .config
   make olddefconfig
   make -j"$(nproc)" Image.gz
   make -j"$(nproc)" KDEB_PKGVERSION=1.0.0 KBUILD_DEBARCH=arm64 bindeb-pkg
   ```

4. Assemble boot images (`dtc` compiles `dtbs/*.dts` to dtb on the fly):

   ```bash
   cd .. && ./build-boot-imgs.sh linux/arch/arm64/boot/Image.gz out
   ```

5. Build the rootfs:

   ```bash
   sudo ./rootfs/build-rootfs.sh out/rootfs.img kernel-debs
   ```

   The rootfs is bootstrapped from the live Debian 13 (`trixie`) mirror and runs
   `apt full-upgrade`, so every build carries the latest point release available at
   build time. `/etc/ufi-image` records the build date, Debian version and kernel version.

### On the cloud using GitHub Actions

1. Fork this repository.
2. Open the **build-ufi-kernel** workflow and click **Run workflow**.
   - `kernel_repo` / `kernel_ref` — kernel source and ref (use a commit SHA for reproducibility)
   - `kernel_config` — config file in this repo (default: the 6.19 config)
   - `kernel_label` — kernel version used for the release name and for a version check
   - `localversion` — `CONFIG_LOCALVERSION` (default `-lkiuyu-compile`)
   - `release_tag` — release tag to publish (e.g. `v1.0.0`, `v1.1.0-linux7.0`)
3. When the run finishes, download the assets from the created **Release**.

The default run builds Linux 6.19. A 7.0 run must be dispatched with the 7.0 ref, config and
its own release tag so the 6.19 release is never overwritten:

```bash
gh workflow run build.yml \
  -f kernel_ref=wip/msm8916/7.0 \
  -f kernel_config=configs/ufi001c-debian13-7.0.config \
  -f kernel_label=7.0 \
  -f release_tag=v1.1.0-linux7.0
```

The build fails early if `kernelversion` does not match `kernel_label`, and it refuses to
publish unless `boot-images.tar.xz`, `rootfs.img.xz` and the `linux-headers` / `linux-image`
debs are all present.

## Customizations

### Packages

Add or remove userspace packages in [`rootfs/packages.txt`](rootfs/packages.txt). The list is
installed inside the `debootstrap` chroot.

### Rootfs overlay

Files under [`rootfs/files/`](rootfs/files) are copied over the freshly bootstrapped rootfs:

- `openstick-expanddisk-startup.{service,sh}` — resize the root filesystem on first boot
- `sim-active.service`, `sim-active.sh`, `openstick-sim-changer.sh` — SIM activation/selection
- `linux-adbd-utils.service`, `usr/sbin/linux-usb-gadget`, `usr/bin/gc` — USB gadget (RNDIS + adb)
- `usr/local/bin/restart-gc.sh`, `usr/local/bin/usb-role`, `rc-local.service`, `/etc/rc.local`
- NetworkManager connections: `WIFI` (AP), `usb`, `modem`
- `ufi-ssh-keygen.service` — generate per-device SSH host keys on first boot

### Boot variants and device trees

Device trees are stored as readable DTS in [`dtbs/`](dtbs):

- CPU frequencies: edit the `opp-hz` entries.
- GPS/modem: add/remove the `mpss` / `gps` reserved-memory nodes.
- `dtbs/manifest.tsv` maps each DTS to its output boot image and flags (overclock / mpss).

Edit a DTS and rebuild; `build-boot-imgs.sh` recompiles it with `dtc` automatically.

### Kernel configuration

The kernel configs are [`configs/ufi001c-debian13-6.19-rc6.config`](configs) (6.19, default) and
[`configs/ufi001c-debian13-7.0.config`](configs) (7.0). Adjust the matching one and re-run the
build if you need different drivers or features. The 7.0 file is machine-generated from the
6.19 file by `make olddefconfig` against `wip/msm8916/7.0`; regenerate it the same way when
you change the 6.19 config.

## Firmware Installation

> **Warning**
> The following commands can brick your device. Back up the original firmware first and
> proceed at your own risk.

### Prerequisites

- [EDL](https://github.com/bkerler/edl) (`edl` / `qdl`)
- Optional: Android `fastboot`

### Steps

1. Enter Qualcomm EDL (9008) mode (hold the EDL key while powering on).
2. Back up the original partitions (skip if you already have them):

   ```bash
   for n in fsc fsg modemst1 modemst2 sec devinfo; do edl r "$n" "$n.bin"; done
   ```

3. Confirm the partition layout matches the images: `boot` at sector `526336`,
   `rootfs` at sector `659456`, rootfs `PARTUUID=a7ab80e8-e9d1-e8cd-f157-93f69b1d141e`.
   Use the matching GPT for your eMMC size (some boards use a smaller eMMC).

4. Flash boot and rootfs (decompress the release assets first):

   ```bash
   tar -xJf boot-images.tar.xz
   xz -d rootfs.img.xz

   edl w boot boot-ufi001c.img
   edl w rootfs rootfs.img
   edl reset
   ```

   Or with fastboot:

   ```bash
   fastboot flash boot boot-ufi001c.img
   fastboot -S 200M flash rootfs rootfs.img
   fastboot reboot
   ```

## Post-Install

- Network
  - Wi-Fi AP: SSID `4G-WIFI`, password `12345678`, `192.168.69.1`
  - USB: `usb0` = `192.168.68.1`
- Login: user `root`, password `1313144`
- The root filesystem is resized automatically on first boot. To do it manually:

  ```bash
  resize2fs /dev/disk/by-partlabel/rootfs
  ```

- Kernel headers (for building modules) are shipped in the release:

  ```bash
  dpkg -i linux-headers-*.deb
  ```

- WLAN calibration: copy `WCNSS_qcom_wlan_nv.bin` into `/lib/firmware/wlan/prima/`.
- Modem firmware must be placed manually in the rootfs.
- USB identity: the gadget advertises `18d1:4ee7` (Nexus/Pixel charging + debug) with product
  string `UFI Debian`, so `lsusb` no longer shows the misleading "Nexus 4 (fastboot)" name.
  `adb` keeps working (it matches the ADB interface, not the VID/PID).

### USB role (host / device)

The stick uses the chipidea (`ci_hdrc`) dual-role controller. Upstream v6.19, v7.0 and
v7.4-rc5 all keep `DEVICE_ATTR_RW(role)` in `drivers/usb/chipidea/core.c` and register a
`usb_role_switch` (`allow_userspace_control = true`) when the DT node has `usb-role-switch`,
which `dtbs/` already sets. So both interfaces exist on 7.0:

| Purpose | Interface | Values |
|---|---|---|
| preferred query/switch | `/sys/class/usb_role/ci_hdrc.0-role-switch/role` | `none`, `host`, `device` |
| legacy fallback | `/sys/class/udc/ci_hdrc.0/device/driver/ci_hdrc.0/role` | `host`, `gadget` |

`usb-role` prefers the role switch and falls back to the legacy attribute on older DTs:

```bash
usb-role get          # host | device | none
usb-role host         # USB host: U disk, keyboard, hub
usb-role device       # gadget: RNDIS + adb
```

`restart-gc.sh` uses the same helper, so hotplug handling is unchanged on 6.19.
`/sys/class/extcon/extconN/state` still reports the PM8916 VBUS/ID state (read-only);
the next plug/unplug re-asserts the cable-derived role, so a manual switch is temporary.

Regression test (fake sysfs trees, no hardware needed):

```bash
tests/usb-role-test.sh
```

## Release assets

| Asset | Description |
|---|---|
| `boot-images.tar.xz` | 22 boot images (`boot-<board>[-variant].img`) |
| `rootfs.img.xz` | Debian rootfs (Android sparse image) |
| `linux-headers-*.deb` | Kernel headers for building modules |
| `linux-image-*.deb` | Kernel image + modules |
| `sha256sums.txt` | Checksums |
| `README.txt` | Short extract/flash notes |

## License

Build scripts and CI configuration are MIT licensed (see `LICENSE`). Device trees, kernel
config and kernel build products follow GPL-2.0 (see `NOTICE`).
