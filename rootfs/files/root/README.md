# UFI Debian 13 系统使用说明

本文件在构建 rootfs 时由 `rootfs/build-rootfs.sh` 放到 `/root/README.md`。

## 基本信息

- 系统：Debian 13 (trixie) arm64
- 内核：`7.0.0-bl-compile`（镜像构建信息见 `/etc/ufi-image`）
- 登录：`root` / `1313144`（SSH、串口 `ttyMSM0`）
- 首次开机自动完成：
  - `openstick-expanddisk-startup.service`：把根分区扩展到 GPT 定义的最大容量（`resize2fs`）
  - `ufi-ssh-keygen.service`：生成 SSH 主机密钥
  - `ufi-wifi-identity.service`：用 wlan0 MAC 后 4 位生成唯一主机名和热点 SSID（如 `4G-WIFI-C630`）

## 网络

| 接口 | 默认配置 |
|---|---|
| wlan0 | AP 热点，NetworkManager 连接名 `WIFI`，SSID `4G-WIFI-<MAC后4位>`，`192.168.69.1/24`（NM 自带 dnsmasq 分配 192.168.69.10–254） |
| usb0 | USB RNDIS gadget，`192.168.68.1/24` |
| ADB | USB gadget `18d1:4ee7`，serial `0123456789` |

- 查看连接：`nmcli -f NAME,TYPE,DEVICE,ACTIVE,AUTOCONNECT connection show`
- 默认热点配置文件：`/etc/NetworkManager/system-connections/WIFI.nmconnection`（`mode=ap`；`pmf=1` 不能删，否则 wpa_supplicant AP 模式报 `key setting validation failed`）

### 切换 WiFi：热点(AP) → 客户端(STA)

默认是热点模式（`WIFI`，AP 占用 wlan0）。AP 运行时不能扫描，直接在 nmtui 里选 AP 会报：

```
Could not activate connection: The access point /org/freedesktop/NetworkManager/AccessPoint/xx was not in the scan list.
```

先停热点、重新扫描，再连接：

```bash
nmcli connection down WIFI                                # 停掉热点
nmcli connection modify WIFI connection.autoconnect no     # 可选：禁止热点开机自启
nmcli device wifi rescan && sleep 2
nmcli device wifi list
nmcli device wifi connect "<SSID>" password "<密码>" ifname wlan0
```

用 nmtui 也一样：先执行前两步（down WIFI + rescan），再进 nmtui → Activate a connection（列表已经是新的，或按 `<Rescan>`）。

恢复热点：

```bash
nmcli connection modify WIFI connection.autoconnect yes
nmcli connection up WIFI
```

排查：

- `nmcli radio wifi` 若为 disabled → `nmcli radio wifi on`
- `iw dev wlan0 info | grep type` → down WIFI 后应为 `managed`
- 仍报 scan list：`nmcli device disconnect wlan0; nmcli device wifi rescan; sleep 2; nmcli device wifi list` 后再试
- 想开机直连 WiFi：保持 `WIFI` 的 `autoconnect no`；新建的 WiFi 连接默认 `autoconnect yes`（可用 `connection.autoconnect-priority` 调优先级）

### WiFi 客户端下延迟大 / SSH 卡顿

wcn36xx 的 802.11 省电（power save）会导致严重的延迟抖动（实测 RTT 平均 ~100ms、尖峰 300ms+；关闭后 ~2–3ms）。
镜像已通过 `/etc/NetworkManager/conf.d/10-wifi-powersave.conf` 把默认值设为 `wifi.powersave=2`（disable）；
如果某条连接没生效或有旧连接，可以单独改：

```bash
nmcli connection modify "<WiFi连接名>" wifi.powersave 2
nmcli connection up "<WiFi连接名>"
nmcli -f 802-11-wireless.powersave connection show "<WiFi连接名>"   # 应为 2 (disable)
```

另外 `wcn36xx: ERROR hal_delete_sta_self response failed err=7` 是停用/重连 WiFi 时 `wcn36xx_remove_interface()`
删 STA 时固件返回的状态码，驱动忽略返回值，属无害日志。

## 挂载 SMB(samba) / NFS

内核已内置：`cifs`（SMB2/3 客户端）、`smb3`、`nfs`/`nfs4`、`nfsd`、`smb-server`(ksmbd)（`cat /proc/filesystems` 可见）。
rootfs 已预装 `cifs-utils`（`mount.cifs`）、`nfs-common`（`mount.nfs`）、`net-tools`（`ifconfig`/`route`/`netstat` 等）。

挂载 Samba（SMB）：

```bash
mkdir -p /mnt/smb
mount -t cifs //192.168.1.100/share /mnt/smb -o username=user,password=pass,vers=3.0,iocharset=utf8
# 匿名/guest: -o guest,vers=3.0,iocharset=utf8
# 卸载: umount /mnt/smb
```

挂载 NFS：

```bash
mkdir -p /mnt/nfs
mount -t nfs 192.168.1.100:/export /mnt/nfs -o vers=3,nolock
# 卸载: umount /mnt/nfs
```

写进 `/etc/fstab`（加 `_netdev` 等网络就绪后再挂）：

```
//192.168.1.100/share  /mnt/smb  cifs  username=user,password=pass,vers=3.0,iocharset=utf8,_netdev  0 0
192.168.1.100:/export /mnt/nfs  nfs   vers=3,nolock,_netdev  0 0
```

## zram swap

默认开机由 `zram-swap.service` 创建 `/dev/zram0`（大小 = `MemTotal` 的 50%，2GB 机器约 980MB），压缩算法 `lzo-rle`，
作为 swap（优先级 100），并设 `vm.swappiness=100`。

```bash
zramctl                      # 查看 zram 设备/算法/已用
free -m                      # Swap 那行
cat /proc/swaps
/usr/local/bin/ufi-zram status
systemctl status zram-swap
```

调整大小/算法：`systemctl edit zram-swap` 里改 `Environment=ZRAM_PERCENT=50`（百分比）或 `ZRAM_ALGO=lzo-rle`，
再 `systemctl restart zram-swap`。
关闭：`systemctl disable --now zram-swap`（会 swapoff + 重置 zram0）。
当前内核只启用了 `lzo-rle`/`lzo` 两种 zram 压缩后端（没有 zstd/lz4）。

## 本系统特有脚本

### USB 角色切换（host / device）

`/usr/local/bin/usb-role [get|host|device|none]`（缺省 `get`）

- 优先用 `usb_role_switch`：`/sys/class/usb_role/ci_hdrc.0-role-switch/role`；旧 DT 回退 `/sys/class/udc/ci_hdrc.0/device/driver/ci_hdrc.0/role`
- `usb-role get` → 查询当前角色（`host` / `device` / `none`）
- `usb-role host` → USB host 模式（U 盘、键鼠、USB 网卡等）
- `usb-role device` → gadget 模式（ADB + RNDIS）
- 注意：手动切换是临时的，下次插拔线缆会按 extcon 重新判定角色；此时 `usb0` 也会随之 DOWN/UP

相关：

- `/usr/local/bin/restart-gc.sh` + `/etc/udev/rules.d/99-hotplug-restart-gc.rules`：extcon USB 拔出事件触发；角色为 device 时 `systemctl restart adbd`
- `/usr/lib/android-sdk/platform-tools/adbd-usb-gadget setup|activate|reset`：`adbd.service` 使用的 gadget 配置（ADB ffs + RNDIS，`18d1:4ee7`）
- `/usr/sbin/linux-usb-gadget setup|reset` + `/usr/bin/gc`：旧的 gadget 配置脚本（`gc -a rndis`、`gc -a ffs`、`gc -e`、`gc -c`）；`linux-adbd-utils.service` 已禁用（与 `adbd.service` 抢同一个 `g1` gadget），仅作回退

#### 可选：开机延迟 1 分钟后自动切 USB host（默认不启用）

为了插 U 盘/键鼠/USB 网卡，可以让系统启动 60 秒后自动把 USB 从 gadget（ADB+RNDIS）切成 host。
镜像里已带好，但**默认不启用**，需要用户自己开：

```bash
# 启用（下次开机生效，并立即开始倒计时）
systemctl enable --now usb-host-delayed.service
# 停用
systemctl disable --now usb-host-delayed.service
# 查看状态/日志
systemctl status usb-host-delayed.service
journalctl -t usb-host-delayed
```

- 脚本：`/usr/local/bin/usb-host-delayed [延迟秒数]`（默认 60s，环境变量 `USB_HOST_DELAY` 可覆盖）→ 到时执行 `usb-role host`
- 文件：`/usr/lib/systemd/system/usb-host-delayed.service`（`Type=oneshot`，`After=adbd.service`，`Environment=USB_HOST_DELAY=60`）
- 改延迟时间：`systemctl edit usb-host-delayed` 里覆盖 `Environment=USB_HOST_DELAY=120`（或直接改 unit）
- 注意：切到 host 后 `usb0`/ADB/RNDIS 会断开；想回到 gadget 模式执行 `usb-role device` 或重新插拔（或 `systemctl disable --now usb-host-delayed` 后重启）

### 其他系统脚本

- `/usr/sbin/ufi-wifi-identity.sh`（`ufi-wifi-identity.service`）—— 根据 wlan0 MAC 后 4 位生成唯一 hostname / 热点 SSID `4G-WIFI-XXXX`（同步改 `/etc/hostname`、`/etc/hosts`、`WIFI.nmconnection` 的 `ssid`）
- `/usr/sbin/sim-active.sh`（`sim-active.service`）—— 开机约 25s 后按机型（uz801/jz02v10/gexing-sp970）用 `qmicli` 配 APN / 激活 SIM
- `/usr/sbin/openstick-sim-changer.sh` —— 通过 `/sys/class/leds/sim*` 的 `brightness` 选择 SIM（`SIM_ENABLED` 环境变量，默认 `sim0`），并重载 `qcom-q6v5-mss`、`rmtfs`、ModemManager
- `/usr/sbin/openstick-expanddisk-startup.sh`（`openstick-expanddisk-startup.service`）—— 首次开机 `resize2fs /`（手动等效：`resize2fs /dev/disk/by-partlabel/rootfs`）
- LED：`/sys/class/leds/` 下 `red:power`、`green:wlan`、`blue:wan`、`sim:sel`（读写 `brightness`，0/1）
- `/etc/ufi-image`：镜像构建信息（image / built_utc / debian / kernel）

### 温度/频率监控与烤机

- `/usr/local/bin/ufi-monitor` — 查看 CPU 温度 / 频率 / 负载
  - 无参数：打印一次；`-w [秒]`：持续刷新（默认 2 秒，Ctrl-C 退出）；`-w 1 -n 5` 或 `-i 1 -n 5`：刷新 1s 共 5 次
  - 显示各 `thermal_zone` 温度（CPU / GPU / Modem / Camera / PMIC）、各核 `scaling_cur_freq`/governor/min-max、可用档位、loadavg、cooling state
  - 终端下 watch 模式用备用屏幕 + 光标归位原地重写（不整屏 clear，不闪）
- `/usr/local/bin/ufi-stress [-t 秒(默认120)] [-g governor(默认 performance)] [-s 采样秒(默认2)] [-o 输出.csv]`
  全核 `yes > /dev/null` 满载烤机：定时打印各核频率与温度（可 `-o` 写 CSV），结束或 Ctrl-C 时自动杀负载并恢复原 governor；最后输出汇总（每核 min/max/avg 频率、各热区最高温、是否降频；最低频率低于 `scaling_max_freq` 98% 判为降频，退出码 1）。

### 内核升级（deb）

```bash
dpkg -i linux-image-7.0.0-bl-compile_*.deb linux-headers-7.0.0-bl-compile_*.deb
reboot
```

安装 `linux-image` 时 dpkg 会触发 `/etc/kernel/postinst.d/zz-repack-bootimg`：
用「新内核 + 当前 boot 分区里的 dtb（保留板型/超频/gps-modem 变体）+ 新 initrd」重新打包并写回 boot 分区（`/dev/disk/by-partlabel/boot`，内部调用 `/usr/lib/ufi/repack-bootimg.py <boot分区> <内核> <initrd>`）。

可单独执行：

```bash
update-initramfs -c -k 7.0.0-bl-compile
/usr/lib/ufi/repack-bootimg.py /dev/disk/by-partlabel/boot \
  /boot/vmlinuz-7.0.0-bl-compile /boot/initrd.img-7.0.0-bl-compile
```

### 服务说明

- `dnsmasq.service` 已禁用（NetworkManager 自带 dnsmasq 处理热点/usb0 的 DHCP 与 53 端口）
- `dhcpcd.service` 已禁用（否则与 NetworkManager 抢 DHCP，wlan0 会拿两个 IP/两条默认路由），DHCP 统一由 NM 负责
- `linux-adbd-utils.service` 已禁用，USB gadget 由 `adbd.service` 负责
- 其余启用项：`ssh`、`NetworkManager`、`ModemManager`、`wpa_supplicant`、`qrtr-ns`、`rmtfs`、`adbd`、`rc-local`、`sim-active`、`openstick-expanddisk-startup`、`ufi-wifi-identity`、`ufi-ssh-keygen`、`serial-getty@ttyMSM0`
