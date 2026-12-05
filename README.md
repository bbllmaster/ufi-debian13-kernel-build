# ufi-debian13-kernel-build

[![build](https://github.com/bbllmaster/ufi-debian13-kernel-build/actions/workflows/build.yml/badge.svg)](https://github.com/bbllmaster/ufi-debian13-kernel-build/actions/workflows/build.yml)
[![release](https://img.shields.io/github/v/release/bbllmaster/ufi-debian13-kernel-build?display_name=tag)](https://github.com/bbllmaster/ufi-debian13-kernel-build/releases)
[![license](https://img.shields.io/github/license/bbllmaster/ufi-debian13-kernel-build)](LICENSE)
![kernel](https://img.shields.io/badge/kernel-6.19.0--rc6-blue)

**v1.0.0** · Debian 13 内核 CI，面向 UFI-001C / UFI-W 系列（MSM8916 4G 棒）。
**编 1 个 `Image.gz` + 1 个 rootfs，拼多个 `boot*.img`（超频 / n-gps-modem 变体）。**

从刷机包 `Debian13_K6.19.0-rc6-20260124/` 逆推出来的可复用构建骨架：
**编译 1 个内核 `Image.gz` + 构建 1 个 `rootfs.img`，再和 22 个可读 DTS（构建时 dtc 编回 dtb）拼成多个 `boot*.img`。**

## 逆向结论（重要）

分析包里 22 个 `boot-*.img` 得到：

- **所有 boot.img 的内核段完全相同**：`Image.gz` sha256 前 12 位 `34178ff059fe`，解压后 `Image` 为 `40d955047b63`（27,322,376 B），ramdisk 都是同一份 10,507,116 B。
- **差异只在 kernel 段尾部追加的 dtb**（`Image.gz` + `dtb`，即 `Image.gz-dtb` 拼法）。
- **超频在 dtb 的 OPP 表里**：
  - `boot-ufi001c.img`（默认，超频）：`200 / 400 / 800 / 998.4 / 1152 / 1363.2 / 1401.6 / 1612.8 / 1824 / 1939.2 MHz`
  - `boot-ufi001c-nooc.img`（不超频）：只有 `200 / 400 / 800 / 998.4 MHz`
- **GPS/modem 阉割在 dtb 的 reserved-memory 里**：`*-n-gps-modem*.img` 的 dtb 去掉了 `mpss`（和 gps）保留内存；`nooc` 与否是另一维度。
- 内核版本：`6.19.0-rc6-lkiuyu-compile+`，builder `lkiuyu@debian13`，`aarch64-linux-gnu-gcc (Debian 14.2.0-19)`。
- 源码：`msm8916-mainline/linux`（mainline fork），dts 在 `arch/arm64/boot/dts/qcom/msm8916-thwc-ufi001c.dts`（上游已有）。
- cmdline（22 个全部一致）：
  `earlycon root=PARTUUID=a7ab80e8-e9d1-e8cd-f157-93f69b1d141e console=ttyMSM0,115200 no_framebuffer=true rw`

> 因此本仓库 **保留的是可读的 DTS 源码**（`dtbs/*.dts`），构建时用 `dtc -I dts -O dtb` 现场编回 dtb（已验证 22 个 dts→dtb 与原 dtb **字节级一致**），再拼 boot。改超频/开关 modem 直接改 dts 即可。

## 目录

```
kernel-ci/
├── .github/workflows/build.yml      GitHub Actions：编内核 → 拼所有 boot.img → Release
├── build-boot-imgs.sh               本地/CI 用：Image.gz + dtbs + initrd → 多个 boot.img
├── configs/ufi001c-debian13-6.19-rc6.config   从包里 /boot/config 提取的 .config
├── initrd.img                       从 boot.img 提取的 Debian initrd（10,507,116 B）
├── tools/extract_from_bootimg.py    从任意 boot.img 提取 Image.gz / dtb / initrd / cmdline
├── rootfs/
│   ├── build-rootfs.sh              debootstrap + overlay + 内核 deb → rootfs.img
│   ├── packages.txt                 裁剪后的安装清单（均 trixie 可用）
│   ├── packages.full.txt            原 rootfs 完整包清单（参考）
│   └── files/                       原 rootfs 提取的自定义脚本/单元/NM/vendored 库
└── dtbs/
    ├── *.dts                        22 个可读 DTS（6 板 × 变体；构建时 dtc 编回 dtb）
    └── manifest.tsv                 dts ↔ 输出 boot 名 ↔ model ↔ 是否超频 ↔ 是否有 mpss
```

变体命名：`<board>`（超频+全功能）、`<board>-nooc`（不超频）、`<board>-n-gps-modem`（超频+阉割GPS/modem）、`<board>-n-gps-modem-nooc`。wf2 只有 2 个变体。

## 本地构建

```bash
# 1) 准备内核源码
git clone https://github.com/msm8916-mainline/linux.git
cd linux && git checkout wip/msm8916/6.19   # 建议改成 6.19-rc6 对应 commit SHA

# 2) 配置 + 编译
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
cp /path/to/kernel-ci/configs/ufi001c-debian13-6.19-rc6.config .config
sed -i 's/^CONFIG_LOCALVERSION=.*/CONFIG_LOCALVERSION="-lkiuyu-compile"/' .config
make olddefconfig
make -j"$(nproc)" Image.gz

# 3) 拼 22 个 boot.img
cd /path/to/kernel-ci
./build-boot-imgs.sh /path/to/linux/arch/arm64/boot/Image.gz out
ls out/boot-*.img
```

需要 `mkbootimg`（Debian 包 `android-platform-tools` / `mkbootimg`）。参数与官方包一致：
`--base 0x80000000 --kernel_offset 0x00080000 --ramdisk_offset 0x02000000 --tags_offset 0x01e00000 --pagesize 2048`。

## GitHub Actions

- 触发：Actions → `build-ufi-kernel` → Run workflow。
- 输入：`kernel_repo`、`kernel_ref`（**建议固定 6.19-rc6 的 commit SHA**）、`localversion`、`release_tag`。
- 流程：装依赖 → checkout 内核 → 配置 → `make Image.gz` + `bindeb-pkg`（内核 deb）→ `build-boot-imgs.sh` 生成 22 个 boot.img → `rootfs/build-rootfs.sh`（debootstrap + 自定义 overlay + 安装内核 deb）→ 发布 Release。
- Release 产物：`boot-images.tar.xz`（22 个 `boot*.img` 固实压缩，跨文件去重后很小）+ `rootfs.img.xz` + **`linux-headers-*.deb`（内核头文件包，可 `dpkg -i` 后编译模块）** + `linux-image-*.deb` + `sha256sums.txt` + `README.txt`。**不再依赖外部 rootfs 下载地址。**

### build_rootfs 复刻了原 rootfs.img 里的定制
全部从原 `rootfs.img` 提取，放在 `rootfs/files/`，构建时覆盖进新 rootfs：
- `openstick-expanddisk-startup.{service,sh}`：首次启动自动 `resize2fs` 扩容。
- `sim-active.service` + `sim-active.sh`、`openstick-sim-changer.sh`：开机激活 SIM / 切换。
- `linux-adbd-utils.service` + `usr/sbin/linux-usb-gadget` + vendored `usr/bin/gc` + `libusbgx.so.2`（+`libconfig.so.9`）：USB gadget（RNDIS + adb）；adbd 用 Debian `android-tools-adbd`。
- `usr/local/bin/restart-gc.sh`、`rc-local.service` + `/etc/rc.local`。
- NetworkManager 三个连接：`WIFI`（AP，SSID `4G-WIFI`，192.168.69.1）、`usb`（192.168.68.1，shared）、`modem`（wwan0qmi0）。
- `hostname=4G-wifi`、空 `/etc/fstab`（靠 cmdline PARTUUID）、root 密码 `1313144`、`PermitRootLogin yes`。
- 软件包：`rootfs/packages.txt`（按原 357 包裁剪，均 trixie 可用）；`rootfs/packages.full.txt` 为原始完整清单参考。
- `ufi-ssh-keygen.service`：首次启动生成 SSH host key（避免所有镜像共用同一 host key）。

## 改 DTS（例如调超频档位 / 开关 modem）
`dtbs/*.dts` 就是可读源码，直接编辑（例如 `opp-hz`、`reserved-memory` 里的 `mpss`/`gps`），
`build-boot-imgs.sh` 会用 `dtc -I dts -O dtb` 自动编回并打包。需要单独验证时：
```bash
dtc -I dts -O dtb dtbs/ufi001c.dts -o /tmp/ufi001c.dtb
```

## 注意
1. 内核 `commit` 固定，别用浮动分支，否则哪天变了下游就复现不了。
2. `n-gps-modem` 不是改内核配置，而是 **dtb 去掉了 mpss/gps 保留内存**；`nooc` 是 dtb 少了高频 OPP。
3. initrd 是包里那份（22 个 boot 共用同一份）；若换 rootfs，initrd 可能需要同步更新。
4. arm64 需要 64 位 TZ（这些机器已具备）。
5. 刷写：`edl w boot out/boot-ufi001c.img`（9008）或 `fastboot flash boot ...`。
6. 现在的内核二进制可以直接复用（本仓库也支持只改 dts）；若你要重新编内核，用上面的 config + 源码即可。
