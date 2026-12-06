#!/usr/bin/env bash
# 一键构建：内核 Image.gz + 内核 deb + 22 个 boot.img + rootfs.img
# 用法: ./build.sh
# 可用环境变量: KERNEL_REPO KERNEL_REF KERNEL_CONFIG KERNEL_LOCALVERSION CC HOSTCC WORK
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
KERNEL_REPO="${KERNEL_REPO:-https://github.com/msm8916-mainline/linux.git}"
KERNEL_REF="${KERNEL_REF:-wip/msm8916/6.19}"
KERNEL_CONFIG="${KERNEL_CONFIG:-$ROOT/configs/ufi001c-debian13-6.19-rc6.config}"
LOCALVER="${KERNEL_LOCALVERSION:--bl-compile}"
# kernel 的 scripts/setlocalversion 会无条件追加 $LOCALVERSION，非空则版本串翻倍；
# 版本串只走 CONFIG_LOCALVERSION，置空以抑制多余的 `+`。
unset LOCALVERSION
CC="${CC:-gcc}"
HOSTCC="${HOSTCC:-gcc}"
WORK="${WORK:-$ROOT/work}"

mkdir -p "$WORK"
if [ ! -d "$WORK/linux/.git" ]; then
  echo "== clone kernel $KERNEL_REF =="
  git clone --depth 1 --branch "$KERNEL_REF" "$KERNEL_REPO" "$WORK/linux"
fi

echo "== build kernel =="
cd "$WORK/linux"
rm -f localversion .scmversion
cp "$KERNEL_CONFIG" .config
sed -i "s|^CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION=\"$LOCALVER\"|" .config
make ARCH=arm64 CC="$CC" HOSTCC="$HOSTCC" olddefconfig
KREL="$(make -s ARCH=arm64 kernelrelease)"
echo "kernelrelease: $KREL"
if [ "$(printf '%s' "$KREL" | grep -o -- "$LOCALVER" | wc -l || true)" -ne 1 ]; then
  echo "error: kernelrelease '$KREL' 中 '$LOCALVER' 不是出现一次" >&2
  exit 1
fi
make ARCH=arm64 CC="$CC" HOSTCC="$HOSTCC" -j"$(nproc)" Image.gz
make ARCH=arm64 CC="$CC" HOSTCC="$HOSTCC" \
  KDEB_PKGVERSION=1.0.0 KBUILD_DEBARCH=arm64 -j"$(nproc)" bindeb-pkg

cd "$ROOT"
mkdir -p kernel-debs out
cp "$WORK"/linux-image-*.deb "$WORK"/linux-headers-*.deb kernel-debs/ 2>/dev/null || true

echo "== assemble boot images =="
./build-boot-imgs.sh "$WORK/linux/arch/arm64/boot/Image.gz" out

echo "== build rootfs =="
sudo ./rootfs/build-rootfs.sh out/rootfs.img kernel-debs

echo "done -> out/"
ls -lh out/
