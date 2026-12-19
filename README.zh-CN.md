# UFI Debian13 内核与镜像构建器

[English](README.md)

[![build](https://github.com/bbllmaster/ufi-debian13-kernel-build/actions/workflows/build.yml/badge.svg)](https://github.com/bbllmaster/ufi-debian13-kernel-build/actions/workflows/build.yml)
[![release](https://img.shields.io/github/v/release/bbllmaster/ufi-debian13-kernel-build?display_name=tag)](https://github.com/bbllmaster/ufi-debian13-kernel-build/releases)
[![license](https://img.shields.io/github/license/bbllmaster/ufi-debian13-kernel-build)](LICENSE)
![kernel](https://img.shields.io/badge/kernel-6.19%20%7C%207.0-blue)

面向基于 MSM8916 的 4G 上网卡的 Debian 13 镜像构建器。它编译单个内核 `Image.gz`，
从可读的设备树源码组装**多个启动镜像**，并构建 Debian `rootfs`。产物以压缩发布资源
的形式发布，同时附带内核 `linux-image` / `linux-headers` 软件包。

> 设计目标是：**一个内核 + 一个 rootfs + 多种启动变体**，因此同一次构建可以服务多种
> 主板，并同时覆盖超频与非超频两种配置。

## 支持的内核

| 内核 | 内核 ref（`msm8916-mainline/linux`） | 配置 | Release tag |
|---|---|---|---|
| 6.19（默认） | `wip/msm8916/6.19` | `configs/ufi001c-debian13-6.19-rc6.config` | `v1.0.x` |
| 7.0 | `wip/msm8916/7.0` | `configs/ufi001c-debian13-7.0.config` | `v1.1.0-linux7.0` |

两种内核使用相同的设备树、启动变体、rootfs 与 deb 打包；只有内核源码和配置不同。
7.0 的配置是把 6.19 配置在 7.0 上执行 `olddefconfig` 后提交的结果，因此两次构建
只相差 7.0 自身要求的变化。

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

如需构建 Linux 7.0，把构建指向 7.0 分支与配置：

```bash
sudo KERNEL_REF=wip/msm8916/7.0 \
  KERNEL_CONFIG="$PWD/configs/ufi001c-debian13-7.0.config" ./build.sh
```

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
   sed -i 's/^CONFIG_LOCALVERSION=.*/CONFIG_LOCALVERSION="-bl-compile"/' .config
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
   - `localversion` —— `CONFIG_LOCALVERSION`（默认 `-bl-compile`）
   - `release_tag` —— 要发布的 release tag（例如 `v1.0.0`）
3. 运行结束后，从生成的 **Release** 中下载构建产物。

## 自定义

### 软件包

在 [`rootfs/packages.txt`](rootfs/packages.txt) 中添加或删除用户空间软件包。该列表会
在 `debootstrap` chroot 内安装。

### Rootfs 覆盖层

[`rootfs/files/`](rootfs/files) 下的文件会覆盖到刚引导完成的 rootfs 上：

- `root/README.md` —— 打包进镜像 `/root/README.md` 的系统使用说明（WiFi 热点↔客户端切换、`usb-role` 等本系统脚本用法）
- `openstick-expanddisk-startup.{service,sh}` —— 首次启动时扩展根文件系统
- `sim-active.service`, `sim-active.sh`, `openstick-sim-changer.sh` —— SIM 卡激活/选择
- `usr/lib/ufi/adbd-usb-gadget`（覆盖包内同名脚本）、`adbd.service` —— 单个 configfs gadget 同时提供 ADB + RNDIS。旧的 `linux-adbd-utils.service` 竞争同一个 `g1` gadget，已禁用；其脚本 `usr/sbin/linux-usb-gadget` + `usr/bin/gc` 保留为修复后的回退（`adbd &`，不是 `adbd -D`）。
- `usr/local/bin/restart-gc.sh`, `usr/local/bin/usb-role`, `rc-local.service`, `/etc/rc.local`
- `usr/local/bin/ufi-monitor`（实时频率/温度监控）、`usr/local/bin/ufi-stress`（全核满载烤机+降频判定，自动恢复 governor）
- `usr/local/bin/usb-host-delayed` + `usr/lib/systemd/system/usb-host-delayed.service` —— 可选的「开机延迟 60s 后切 USB host」service，默认不启用（见 `/root/README.md`）
- `usr/local/bin/ufi-zram` + `usr/lib/systemd/system/zram-swap.service` —— 开机创建 zram swap（RAM 50%、lzo-rle、swappiness=100），默认启用
- 网络管理器连接：`WIFI`（AP，必须带 `pmf=1`，否则 wpa_supplicant AP 模式报 `key setting validation failed`）、`usb`、`modem`
- `etc/NetworkManager/conf.d/10-wifi-powersave.conf`：全局默认 `wifi.powersave=2`（关 wcn36xx 省电，否则 WiFi 客户端 RTT 抖动 ~100ms）
- `ufi-ssh-keygen.service` —— 首次启动时为每台设备生成 SSH 主机密钥

> rootfs 注意：`dnsmasq.service` 已禁用（NetworkManager 会自带 dnsmasq 占用 53 端口）；`dhcpcd.service` 已禁用（与 NetworkManager 抢 DHCP，wlan0 会出现双 IP）；新版 `adbd` 不认 `-D` 参数，启动 gadget 时必须用不带参数的 `adbd &` 或改由 `adbd.service` 管理。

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

### 原版 Android 设备：先刷 base 包

仍运行厂商 Android 固件的设备，其分区表与引导与这些镜像期望的布局不同
（`boot` 位于扇区 `526336`，`rootfs` 位于扇区 `659456`，
`PARTUUID=a7ab80e8-e9d1-e8cd-f157-93f69b1d141e`）。需要**先刷一次** OpenStick base 包
完成转换；之后下面的 EDL / fastboot 步骤照常适用。

> **已经转换过？** 如果设备已经能启动 OpenStick/Debian，或 `edl printgpt` 显示
> `boot` 在扇区 `526336`、`rootfs` 在 `659456`，请跳过本小节。

1. 下载并解压 base 包。其中含 `flash.sh` / `flash.bat`、GPT 镜像
   （`gpt_both0.bin`、`gpt_main0.bin`、`gpt_backup0.bin`）、`lk2nd.img`、引导/固件
   （`aboot.bin`、`hyp.mbn`、`rpm.mbn`、`sbl1.mbn`、`tz.mbn`）、CDT
   `sbc_1.0_8016.bin`，以及 Windows 的 `fastboot.exe` / `adb.exe`：

   ```bash
   curl -LO https://github.com/OpenStick/OpenStick/releases/download/v1/base.zip
   unzip base.zip
   cd base
   ```

2. 让**原厂**固件进入 fastboot（`adb reboot bootloader` 或设备对应的 fastboot 按键），
   然后运行包内脚本 — Linux / macOS：

   ```bash
   sudo ./flash.sh
   ```

   Windows 下运行 `flash.bat`（使用包内 `fastboot.exe`）。脚本会：

   - 擦除 `boot` 并临时刷入 `lk2nd.img`，重启进 fastboot —— 下面的
     `fastboot oem dump` 备份是 lk2nd 的功能，原厂 aboot 没有；
   - 用 `fastboot oem dump` + `get_staged` 把 `fsc`、`fsg`、`modemst1`、`modemst2`
     导出为脚本旁的 `fsc.bin`、`fsg.bin`、`modemst1.bin`、`modemst2.bin` —— 这些是
     每台设备独有的 modem 校准数据，**请另存备份**；
   - `fastboot flash partition gpt_both0.bin` —— 换成 OpenStick 分区表。表中 `boot`
     为 `526336`–`657407`（131072 扇区），`rootfs` 从 `659456` 开始且**长度为 0**，
     即 grow-to-end 标记，由 bootloader 在刷写时按真实 eMMC 展开；
   - 恢复 `hyp`、`rpm`、`sbl1`、`tz`、`fsc`、`fsg`、`modemst1`、`modemst2`，再刷
     `aboot.bin` 与 CDT `sbc_1.0_8016.bin`；
   - 擦除 `boot`、`rootfs` 并重启。

   脚本会重启两次、每次间隔 5 秒；保持连接，直到它打印
   `all done please flash your os!`。

3. 刷本项目镜像前，确认新布局：

   ```bash
   fastboot getvar partition-size:boot      # 期望 0x4000000（131072 扇区 = 64 MiB）
   fastboot getvar partition-size:rootfs    # 必须非 0
   ```

   EDL 下用 `edl printgpt` 做同样检查 —— `boot` 在 `526336`，`rootfs` 在 `659456`。
   如果 `rootfs` 仍为 0，说明 GPT 没展开；在原厂 bootloader 还在时重跑
   `fastboot flash partition gpt_both0.bin`。

4. 继续下面的 [步骤](#步骤) 刷 `boot-<board>.img` 与 `rootfs.img`。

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
  - Wi-Fi AP：SSID `4G-WIFI-XXXX`（`wlan0` MAC 后 4 位十六进制，如 `4G-WIFI-C630`），密码 `12345678`，`192.168.69.1`；主机名同样为 `4G-WIFI-XXXX`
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

### USB role（host / device）

设备使用 chipidea（`ci_hdrc`）双角色控制器。上游 v6.19、v7.0、v7.4-rc5 都在
`drivers/usb/chipidea/core.c` 中保留 `DEVICE_ATTR_RW(role)`，并在设备树带
`usb-role-switch` 时注册 `usb_role_switch`（`allow_userspace_control = true`），
`dtbs/` 已经设置。因此 7.0 上两套接口都存在：

| 用途 | 接口 | 取值 |
|---|---|---|
| 推荐：查询/切换 | `/sys/class/usb_role/ci_hdrc.0-role-switch/role` | `none`、`host`、`device` |
| 兼容回退 | `/sys/class/udc/ci_hdrc.0/device/driver/ci_hdrc.0/role` | `host`、`gadget` |

`usb-role` 优先使用 role switch，在旧设备树上回退到旧属性：

```bash
usb-role get          # host | device | none
usb-role host         # USB host：U 盘、键盘、集线器
usb-role device       # gadget：RNDIS + adb
```

`restart-gc.sh` 使用同一个工具，因此 6.19 上的热插拔行为不变。
`/sys/class/extcon/extconN/state` 仍上报 PM8916 的 VBUS/ID 状态（只读）；下次插拔会
重新按线缆状态设置 role，因此手动切换是临时的。

回归测试（模拟 sysfs，无需硬件）：

```bash
tests/usb-role-test.sh
```

### 内核升级（deb）

安装新的 `linux-image` / `linux-headers` 包会更新 `/boot` 与 `/lib/modules`，并重新生成
initrd。随后 `zz-repack-bootimg` 钩子会用**新内核 + 当前 boot 分区里的 dtb + 新 initrd**
重新打包 Android boot 分区（p12）并写回——复用当前 dtb 可以保留板型和超频/gps-modem
变体。重启后生效：

```bash
dpkg -i linux-image-*.deb linux-headers-*.deb
reboot
```

建议保留上一个内核的 deb 与 boot 镜像作为回退。若钩子找不到 boot 分区或 initrd，会
打印警告并保持分区不变。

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
