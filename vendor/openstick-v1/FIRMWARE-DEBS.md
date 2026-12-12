# 按需安装的 firmware deb

`tools/build-firmware-debs.sh` 把本目录镜像的 `firmware-<board>.zip` 打成
Debian 包，安装到 `/lib/firmware/`，方便按板型选用 modem/Wi-Fi 固件。

## 构建

```sh
# 默认从本目录找 zip；没有则从 Release vendor-openstick-v1 下载
# ZIP_DIR=/path/to/zips BOARDS="sp970 ufi001c" ./tools/build-firmware-debs.sh
./tools/build-firmware-debs.sh
```

产物在 `out/firmware-debs/`：

- `ufi-firmware-sp970_1.0.0_all.deb`
- `ufi-firmware-ufi001c_1.0.0_all.deb`
- `SHA256SUMS`

构建时会用 `SHA256SUMS.txt` 校验 zip，避免用到损坏或被替换的文件。

## 安装（二选一）

```sh
# SP970
apt install ./ufi-firmware-sp970_1.0.0_all.deb

# UFI-001C
apt install ./ufi-firmware-ufi001c_1.0.0_all.deb
```

两个包都提供 `mba.mbn`、`modem.b*`、`wcnss.*` 到相同的 `/lib/firmware/`
路径，因此互相 `Conflicts`：同一台设备只能装一个，避免混用不同板型的固件。

## 说明

- 固件二进制不进 git，仍由 Release `vendor-openstick-v1` 托管；
- deb 只是重新打包，内容与 zip 中文件逐字节一致；
- 要换板型，先 `apt remove ufi-firmware-<old>`，再安装对应包。
