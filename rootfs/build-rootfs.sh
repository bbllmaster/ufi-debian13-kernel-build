#!/usr/bin/env bash
# 构建 baseline Debian 13 (trixie) arm64 rootfs.img（sparse）。
# 需要 root（debootstrap/mount）。用法: ./rootfs/build-rootfs.sh out/rootfs.img [size_MB]
set -euo pipefail
OUT="${1:-out/rootfs.img}"
SIZE_MB="${2:-${ROOTFS_SIZE_MB:-2048}}"
SUITE="${SUITE:-trixie}"
MIRROR="${MIRROR:-http://deb.debian.org/debian}"
ROOT="$(mktemp -d)"
RAW="${OUT%.img}.raw"
mkdir -p "$(dirname "$OUT")"

cleanup() {
  for m in dev/pts dev proc sys; do
    mountpoint -q "$ROOT/$m" 2>/dev/null && umount -lf "$ROOT/$m" || true
  done
  rm -rf "$ROOT"
}
trap cleanup EXIT

echo "== debootstrap $SUITE =="
sudo debootstrap --arch=arm64 --variant=minbase --include=ca-certificates \
  "$SUITE" "$ROOT" "$MIRROR"
sudo cp /etc/resolv.conf "$ROOT/etc/resolv.conf"
sudo mkdir -p "$ROOT/dev/pts"
sudo mount --bind /dev "$ROOT/dev"
sudo mount --bind /dev/pts "$ROOT/dev/pts"
sudo mount -t proc proc "$ROOT/proc"
sudo mount --bind /sys "$ROOT/sys"

echo "== configure rootfs =="
sudo chroot "$ROOT" /bin/bash -c '
set -e
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  systemd-sysv openssh-server network-manager wpasupplicant dnsmasq-base \
  iproute2 sudo curl vim-tiny kmod less
systemctl enable ssh NetworkManager >/dev/null 2>&1 || true
# root 密码（与现有刷机包一致；生产请改）
echo "root:1313144" | chpasswd
sed -i "s/^#\?PermitRootLogin.*/PermitRootLogin yes/" /etc/ssh/sshd_config
echo "4G-wifi" > /etc/hostname
cat > /etc/fstab <<FSTAB
PARTUUID=a7ab80e8-e9d1-e8cd-f157-93f69b1d141e / ext4 defaults,noatime 0 1
FSTAB
systemctl enable serial-getty@ttyMSM0.service >/dev/null 2>&1 || true
rm -f /etc/resolv.conf
'
sudo umount -lf "$ROOT/dev/pts" "$ROOT/dev" "$ROOT/proc" "$ROOT/sys" 2>/dev/null || true

echo "== make ext4 image ($SIZE_MB MiB) =="
rm -f "$RAW"
truncate -s "${SIZE_MB}M" "$RAW"
sudo mkfs.ext4 -q -F -d "$ROOT" "$RAW"
echo "== sparse (img2simg) =="
if command -v img2simg >/dev/null 2>&1; then
  img2simg "$RAW" "$OUT"
else
  echo "img2simg 不可用，直接输出 raw: $RAW"; OUT="$RAW"
fi
ls -lh "$OUT"
