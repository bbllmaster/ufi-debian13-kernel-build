# UFI Debian13 内核与镜像构建器

[English](README.md)

[![build](https://github.com/bbllmaster/ufi-debian13-kernel-build/actions/workflows/build.yml/badge.svg)](https://github.com/bbllmaster/ufi-debian13-kernel-build/actions/workflows/build.yml)
[![release](https://img.shields.io/github/v/release/bbllmaster/ufi-debian13-kernel-build?display_name=tag)](https://github.com/bbllmaster/ufi-debian13-kernel-build/releases)
[![license](https://img.shields.io/github/license/bbllmaster/ufi-debian13-kernel-build)](LICENSE)
![kernel](https://img.shields.io/badge/kernel-6.19-blue)

面向基于 MSM8916 的 4G 上网卡的 Debian 13 镜像构建器。它编译单个内核 `Image.gz`，
从可读的设备树源码组装**多个启动镜像**，并构建 Debian `rootfs`。产物以压缩发布资源
的形式发布，同时附带内核 `linux-image` / `linux-headers` 软件包。

> 设计目标是：**一个内核 + 一个 rootfs + 多种启动变体**，因此同一次构建可以服务多种
> 主板，并同时覆盖超频与非超频两种配置。

## 支持的设备

| 主板 | DTS 前缀 |
|---|---|
| UFI-001C / UFI-001B / UFI-W | `ufi001c`, `ufi001b` |
| UZ801 | `uz801` |
| SP970 | `sp970` |
| JZ02V10 | `jz02v10` |
| WF2 | `wf2` |

每种主板最多提供四种启动变体：

- `<board>` —— 超频，完整 GPS/调制解调器
- `<board>-nooc` —— 默认频率，完整 GPS/调制解调器
- `<board>-n-gps-modem` —— 超频，禁用 GPS/调制解调器（节省内存）
- `<board>-n-gps-modem-nooc` —— 默认频率，禁用 GPS/调制解调器

所有差异都位于设备树（`dtbs/*.dts`）中：OPP 表定义 CPU 频率，reserved-memory 节点
决定是否保留 modem/GPS 内存。各变体的内核二进制本身完全相同。

## 构建说明

### 本地构建

已在 Debian 13 (arm64) 和 Ubuntu 24.04 (arm64) 上测试。使用 `aarch64-linux-gnu-`
工具链从 x86_64 交叉编译同样可行。

#### 快速开始

```bash
git clone https://github.com/bbllmaster/ufi-debian13-kernel-build.git
cd ufi-debian13-kernel-build
sudo ./build.sh
```

所有产物写入 `out/`（22 个 `boot*.img`、`rootfs.img`），内核 deb 包写入 `kernel-debs/`。

#### 详细步骤

1. 安装依赖：

   ```bash
   sudo apt install build-essential libncurses-dev libssl-dev bc flex bison libelf-dev \
     cpio rsync kmod wget xz-utils debootstrap e2fsprogs device-tree-compiler \
     dpkg-dev debhelper libdw-dev dwarves fakeroot zstd \
     android-sdk-libsparse-utils mkbootimg
   ```

2. 获取内核源码（固定 commit 以保证构建可复现）：

   ```bash
   git clone https://github.com/msm8916-mainline/linux.git
   cd linux && git checkout wip/msm8916/6.19
   ```

3. 配置并编译：

   ```bash
   export ARCH=arm64
   # native arm64:
   export CC=gcc HOSTCC=gcc
   # cross compile from x86_64:
   # export CROSS_COMPILE=aarch64-linux-gnu- CC=aarch64-linux-gnu-gcc

   cp ../configs/ufi001c-debian13-6.19-rc6.config .config
   sed -i 's/^CONFIG_LOCALVERSION=.*/CONFIG_LOCALVERSION="-lkiuyu-compile"/' .config
   make olddefconfig
   make -j"$(nproc)" Image.gz
   make -j"$(nproc)" KDEB_PKGVERSION=1.0.0 KBUILD_DEBARCH=arm64 bindeb-pkg
   ```

4. 组装启动镜像（`dtc` 会在构建时把 `dtbs/*.dts` 编译为 dtb）：

   ```bash
   cd .. && ./build-boot-imgs.sh linux/arch/arm64/boot/Image.gz out
   ```

5. 构建 rootfs：

   ```bash
   sudo ./rootfs/build-rootfs.sh out/rootfs.img kernel-debs
   ```

   rootfs 从 Debian 13 实时镜像源（`trixie`）引导构建，并执行 `apt full-upgrade`，
   因此每次构建都带有构建时可得的最新点版本。`/etc/ufi-image` 记录构建日期、
   Debian 版本和内核版本。

### 使用 GitHub Actions 在云端构建

1. Fork 本仓库。
2. 打开 **build-ufi-kernel** workflow，点击 **Run workflow**。
   - `kernel_repo` / `kernel_ref` —— 内核源码与 ref（建议使用 commit SHA 以保证可复现）
   - `localversion` —— `CONFIG_LOCALVERSION`（默认 `-lkiuyu-compile`）
   - `release_tag` —— 要发布的 release tag（例如 `v1.0.0`）
3. 运行结束后，从生成的 **Release** 中下载构建产物。

## 自定义

### 软件包

在 [`rootfs/packages.txt`](rootfs/packages.txt) 中添加或删除用户空间软件包。该列表会
在 `debootstrap` chroot 内安装。

### Rootfs 覆盖层

[`rootfs/files/`](rootfs/files) 下的文件会覆盖到刚引导完成的 rootfs 上：

- `openstick-expanddisk-startup.{service,sh}` —— 首次启动时扩展根文件系统
- `sim-active.service`, `sim-active.sh`, `openstick-sim-changer.sh` —— SIM 卡激活/选择
- `linux-adbd-utils.service`, `usr/sbin/linux-usb-gadget`, `usr/bin/gc` —— USB gadget（RNDIS + adb）
- `usr/local/bin/restart-gc.sh`, `rc-local.service`, `/etc/rc.local`
- 网络管理器连接：`WIFI`（AP）、`usb`、`modem`
- `ufi-ssh-keygen.service` —— 首次启动时为每台设备生成 SSH 主机密钥

### 启动变体与设备树

设备树以可读 DTS 形式存放在 [`dtbs/`](dtbs)：

- CPU 频率：修改 `opp-hz` 条目。
- GPS/调制解调器：添加/删除 `mpss` / `gps` 保留内存（reserved-memory）节点。
- `dtbs/manifest.tsv` 将每个 DTS 映射到其输出的启动镜像及标志（超频 / mpss）。

修改 DTS 后重新构建；`build-boot-imgs.sh` 会自动用 `dtc` 重新编译。

### 内核配置

内核配置为 [`configs/ufi001c-debian13-6.19-rc6.config`](configs)。如需不同的驱动或特性，
请调整后重新运行构建。

## 固件安装

> **警告**
> 以下命令可能导致设备变砖。请先备份原始固件，并自行承担风险。

### 前置条件

- [EDL](https://github.com/bkerler/edl)（`edl` / `qdl`）
- 可选：Android `fastboot`

### 步骤

1. 进入 Qualcomm EDL (9008) 模式（开机时按住 EDL 键）。
2. 备份原始分区（如果已有备份则跳过）：

   ```bash
   for n in fsc fsg modemst1 modemst2 sec devinfo; do edl r "$n" "$n.bin"; done
   ```

3. 确认分区布局与镜像匹配：`boot` 位于扇区 `526336`，`rootfs` 位于扇区 `659456`，
   rootfs 的 `PARTUUID=a7ab80e8-e9d1-e8cd-f157-93f69b1d141e`。请使用与 eMMC 容量匹配的
   GPT（部分主板使用较小的 eMMC）。

4. 刷写 boot 与 rootfs（先解压发布资源）：

   ```bash
   tar -xJf boot-images.tar.xz
   xz -d rootfs.img.xz

   edl w boot boot-ufi001c.img
   edl w rootfs rootfs.img
   edl reset
   ```

   或使用 fastboot：

   ```bash
   fastboot flash boot boot-ufi001c.img
   fastboot -S 200M flash rootfs rootfs.img
   fastboot reboot
   ```

## 安装后

- 网络
  - Wi-Fi AP：SSID `4G-WIFI`，密码 `12345678`，`192.168.69.1`
  - USB：`usb0` = `192.168.68.1`
- 登录：用户 `root`，密码 `1313144`
- 根文件系统会在首次启动时自动扩容。手动操作方式：

  ```bash
  resize2fs /dev/disk/by-partlabel/rootfs
  ```

- 内核头文件（用于构建模块）随发布资源提供：

  ```bash
  dpkg -i linux-headers-*.deb
  ```

- WLAN 校准：将 `WCNSS_qcom_wlan_nv.bin` 复制到 `/lib/firmware/wlan/prima/`。
- 调制解调器固件需手动放入 rootfs。
- USB 标识：gadget 上报 `18d1:4ee7`（Nexus/Pixel 充电 + 调试），产品字符串为
  `UFI Debian`，因此 `lsusb` 不再显示误导性的 "Nexus 4 (fastboot)" 名称。`adb` 仍可
  正常工作（它匹配 ADB 接口，而非 VID/PID）。

## 发布资源

| 资源 | 说明 |
|---|---|
| `boot-images.tar.xz` | 22 个启动镜像（`boot-<board>[-variant].img`） |
| `rootfs.img.xz` | Debian rootfs（Android sparse image） |
| `linux-headers-*.deb` | 用于构建模块的内核头文件 |
| `linux-image-*.deb` | 内核镜像 + 模块 |
| `sha256sums.txt` | 校验和 |
| `README.txt` | 简要的解压/刷写说明 |

## 许可证

构建脚本与 CI 配置采用 MIT 许可证（见 `LICENSE`）。设备树、内核配置及内核构建产物
遵循 GPL-2.0（见 `NOTICE`）。
