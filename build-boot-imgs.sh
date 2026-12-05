#!/usr/bin/env bash
# 用编译好的 Image.gz + 提取的 dtbs + initrd 组装所有 boot*.img
# 用法: ./build-boot-imgs.sh <Image.gz 路径> [输出目录=out]
set -euo pipefail
IMG="${1:-Image.gz}"
OUT="${2:-out}"
HERE="$(cd "$(dirname "$0")" && pwd)"
DEFAULT_CMDLINE='earlycon root=PARTUUID=a7ab80e8-e9d1-e8cd-f157-93f69b1d141e console=ttyMSM0,115200 no_framebuffer=true rw'
CMDLINE="${CMDLINE:-$DEFAULT_CMDLINE}"
PAGE=2048
BASE=0x80000000
KOFF=0x00080000
ROFF=0x02000000
TOFF=0x01e00000

command -v mkbootimg >/dev/null 2>&1 || { echo "ERROR: mkbootimg 未安装"; exit 1; }
command -v dtc >/dev/null 2>&1 || { echo "ERROR: dtc(device-tree-compiler) 未安装"; exit 1; }
[ -f "$IMG" ] || { echo "ERROR: 找不到 Image.gz: $IMG"; exit 1; }
[ -f "$HERE/initrd.img" ] || { echo "ERROR: 缺少 initrd.img"; exit 1; }
mkdir -p "$OUT"

for dts in "$HERE"/dtbs/*.dts; do
  name="$(basename "$dts" .dts)"
  dtb="$(mktemp)"
  kd="$(mktemp)"
  dtc -I dts -O dtb -o "$dtb" "$dts" 2>/dev/null
  cat "$IMG" "$dtb" > "$kd"          # Image.gz + dtb（qcom 追加式）
  mkbootimg \
    --base "$BASE" --kernel_offset "$KOFF" \
    --ramdisk_offset "$ROFF" --tags_offset "$TOFF" --pagesize "$PAGE" \
    --kernel "$kd" --ramdisk "$HERE/initrd.img" --cmdline "$CMDLINE" \
    -o "$OUT/boot-${name}.img"
  rm -f "$kd" "$dtb"
  echo "built $OUT/boot-${name}.img"
done
echo "全部完成，共 $(ls "$OUT"/boot-*.img 2>/dev/null | wc -l) 个 boot.img"
