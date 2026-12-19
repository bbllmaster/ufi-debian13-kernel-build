#!/usr/bin/env bash
# 构建 UFI Debian13 (trixie) arm64 rootfs.img（sparse），复刻原 rootfs.img 的定制。
# 用法: ./rootfs/build-rootfs.sh out/rootfs.img [kernel_deb_dir] [size_MB]
#   kernel_deb_dir: 含 linux-image-*.deb / linux-headers-*.deb 的目录（可选）
set -euo pipefail
OUT="${1:-out/rootfs.img}"
KDEB_DIR="${2:-}"
SIZE_MB="${3:-${ROOTFS_SIZE_MB:-2560}}"
SUITE="${SUITE:-trixie}"
MIRROR="${MIRROR:-http://deb.debian.org/debian}"
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(mktemp -d)"
RAW="${OUT%.img}.raw"
mkdir -p "$(dirname "$OUT")"

cleanup() {
  for m in dev/pts dev proc sys; do
    mountpoint -q "$ROOT/$m" 2>/dev/null && sudo umount -lf "$ROOT/$m" || true
  done
  sudo rm -rf "$ROOT"
}
trap cleanup EXIT

echo "== debootstrap $SUITE =="
sudo debootstrap --arch=arm64 --variant=minbase --components=main \
  --include=ca-certificates "$SUITE" "$ROOT" "$MIRROR"
sudo cp /etc/resolv.conf "$ROOT/etc/resolv.conf"

# 禁止安装期间自动启动服务
printf '#!/bin/sh\nexit 101\n' | sudo tee "$ROOT/usr/sbin/policy-rc.d" >/dev/null
sudo chmod +x "$ROOT/usr/sbin/policy-rc.d"

echo "== overlay custom files (scripts / units / NM / vendored libs) =="
sudo cp -a "$HERE/files/." "$ROOT/"
sudo chown -R root:root "$ROOT"
# 可执行位
for f in usr/sbin/openstick-expanddisk-startup.sh usr/sbin/sim-active.sh \
         usr/sbin/openstick-sim-changer.sh usr/sbin/linux-usb-gadget \
         usr/sbin/ufi-wifi-identity.sh \
         usr/local/bin/restart-gc.sh usr/local/bin/usb-role usr/bin/gc etc/rc.local \
         usr/local/bin/ufi-monitor usr/local/bin/ufi-stress \
         usr/local/bin/usb-host-delayed usr/local/bin/ufi-zram \
         etc/kernel/postinst.d/zz-repack-bootimg usr/lib/ufi/repack-bootimg.py \
         usr/lib/ufi/adbd-usb-gadget; do
  [ -f "$ROOT/$f" ] && sudo chmod 755 "$ROOT/$f"
done
# NM 连接权限
sudo chmod 600 "$ROOT"/etc/NetworkManager/system-connections/*.nmconnection 2>/dev/null || true
# /root 系统说明：目录仅 root 可进，说明 644
[ -f "$ROOT/root/README.md" ] && sudo chmod 644 "$ROOT/root/README.md"
sudo chmod 700 "$ROOT/root"

sudo mkdir -p "$ROOT/dev/pts"
sudo mount --bind /dev "$ROOT/dev"
sudo mount --bind /dev/pts "$ROOT/dev/pts"
sudo mount -t proc proc "$ROOT/proc"
sudo mount --bind /sys "$ROOT/sys"

# 准备包列表
sudo cp "$HERE/packages.txt" "$ROOT/tmp/packages.txt"
sudo mkdir -p "$ROOT/tmp/kdebs"
if [ -n "$KDEB_DIR" ] && ls "$KDEB_DIR"/*.deb >/dev/null 2>&1; then
  sudo cp "$KDEB_DIR"/*.deb "$ROOT/tmp/kdebs/" || true
fi

echo "== install packages & configure rootfs =="
sudo chroot "$ROOT" /bin/bash -euc '
export DEBIAN_FRONTEND=noninteractive
apt-get update
# 用包清单安装（去掉注释/空行）
grep -vE "^\s*#|^\s*$" /tmp/packages.txt | xargs apt-get install -y --no-install-recommends

# 升级到 Debian 13 当前最新 point release（镜像上的最新包）
apt-get -y full-upgrade

# 禁掉构建期 initramfs 自动生成（boot.img 用固定 initrd）
mkdir -p /etc/initramfs-tools
echo "update_initramfs=no" > /etc/initramfs-tools/update-initramfs.conf

# 安装内核 deb（如果提供）
if ls /tmp/kdebs/*.deb >/dev/null 2>&1; then
  dpkg -i /tmp/kdebs/*.deb || apt-get -f install -y
fi

# 系统标识
echo "4G-wifi" > /etc/hostname
: > /etc/fstab
echo "root:1313144" | chpasswd

# SSH
sed -i "s/^#\?PermitRootLogin.*/PermitRootLogin yes/" /etc/ssh/sshd_config
sed -i "s/^#\?PasswordAuthentication.*/PasswordAuthentication yes/" /etc/ssh/sshd_config
rm -f /etc/ssh/ssh_host_*

# 不保留构建机的 machine-id
: > /etc/machine-id
rm -f /var/lib/dbus/machine-id

# 用修复版替换包的 adbd-usb-gadget（同时配置 ADB + RNDIS，供 adbd.service 使用）
install -m 755 /usr/lib/ufi/adbd-usb-gadget /usr/lib/android-sdk/platform-tools/adbd-usb-gadget

# 启用服务（按原 rootfs 的 wants）
# adbd.service 负责 USB gadget（ADB + RNDIS）；旧的 linux-adbd-utils.service 会抢占同一 gadget，禁用；
# dnsmasq.service 与 NetworkManager 自带 dnsmasq 抢 53 端口，禁用；
# dhcpcd 与 NetworkManager 抢着做 DHCP（wlan0 会拿到两个地址/两条默认路由），禁用，统一由 NM 管理。
# usb-host-delayed.service 为可选功能（延迟后切 USB host），默认不启用
systemctl disable linux-adbd-utils dnsmasq dhcpcd usb-host-delayed >/dev/null 2>&1 || true
rm -f /etc/systemd/system/multi-user.target.wants/linux-adbd-utils.service \
      /etc/systemd/system/multi-user.target.wants/dnsmasq.service \
      /etc/systemd/system/multi-user.target.wants/dhcpcd.service
for s in ssh NetworkManager ModemManager wpa_supplicant qrtr-ns rmtfs \
         adbd rc-local sim-active openstick-expanddisk-startup \
         ufi-wifi-identity ufi-ssh-keygen serial-getty@ttyMSM0 zram-swap; do
  systemctl enable "$s" >/dev/null 2>&1 || true
done

# 记录镜像版本信息
{
  echo "image=ufi-debian13"
  echo "built_utc=$(date -u +%FT%TZ)"
  echo "debian=$(cat /etc/debian_version)"
  for m in /lib/modules/*; do [ -d "$m" ] && echo "kernel=$(basename "$m")"; done
} > /etc/ufi-image

# 恢复：on-device 安装新内核时自动生成 initrd（供 zz-repack-bootimg 使用）
echo "update_initramfs=all" > /etc/initramfs-tools/update-initramfs.conf

apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/packages.txt /tmp/kdebs
'
sudo umount -lf "$ROOT/dev/pts" "$ROOT/dev" "$ROOT/proc" "$ROOT/sys" 2>/dev/null || true

echo "== make ext4 image ($SIZE_MB MiB) =="
rm -f "$RAW"
truncate -s "${SIZE_MB}M" "$RAW"
sudo mkfs.ext4 -q -F -d "$ROOT" "$RAW"
sudo chown "$(id -u):$(id -g)" "$RAW" 2>/dev/null || true

echo "== sparse (img2simg) =="
if command -v img2simg >/dev/null 2>&1; then
  img2simg "$RAW" "$OUT"
  rm -f "$RAW"
else
  echo "img2simg 不可用，输出 raw: $RAW"; OUT="$RAW"
fi
ls -lh "$OUT"
