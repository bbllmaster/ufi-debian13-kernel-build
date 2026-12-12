# 按需安装的 firmware deb

`tools/build-firmware-debs.sh` 把本目录镜像的 `firmware-<board>.zip` 打成
Debian 包，安装到 `/lib/firmware/`，方便按板型选用 modem/Wi-Fi 固件。

## 构建

```sh
# sp970/ufi001c 的 zip 缺失时会从 Release vendor-openstick-v1 下载；
# ufi001b 的 zip 来自 UFI-001B rootfs 提取，不在 Release 中，需放到 ZIP_DIR。
ZIP_DIR=/home/radxa/debian ./tools/build-firmware-debs.sh
```

产物在 `out/firmware-debs/`：

- `ufi-firmware-sp970_1.0.0_all.deb`
- `ufi-firmware-ufi001c_1.0.0_all.deb`
- `ufi-firmware-ufi001b_1.0.0_all.deb`
- `SHA256SUMS`

构建时分别用 `SHA256SUMS.txt`（镜像资产）和 `SHA256SUMS.local.txt`
（本地生成的 ufi001b 固件）校验 zip，避免用到损坏或被替换的文件。

## 安装（三选一）

```sh
# SP970
apt install ./ufi-firmware-sp970_1.0.0_all.deb

# UFI-001C
apt install ./ufi-firmware-ufi001c_1.0.0_all.deb

# UFI-001B
apt install ./ufi-firmware-ufi001b_1.0.0_all.deb
```

三个包都提供 `mba.mbn`、`modem.b*`、`wcnss.*` 到相同的 `/lib/firmware/`
路径，因此互相 `Conflicts`：同一台设备只能装一个，避免混用不同板型的固件。

## 说明

- sp970/ufi001c 固件二进制不进 git，仍由 Release `vendor-openstick-v1` 托管；
- `firmware-ufi001b.zip` 由 UFI-001B rootfs 中的 `/lib/firmware` 提取生成，
  校验值记录在 `SHA256SUMS.local.txt`，没有对应的 Release 资产；
- deb 只是重新打包，内容与 zip 中文件逐字节一致；
- 要换板型，先 `apt remove ufi-firmware-<old>`，再安装对应包。
