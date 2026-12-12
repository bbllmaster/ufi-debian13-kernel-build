#!/usr/bin/env bash
# 从 vendor-openstick-v1 的 firmware zip 生成按需安装的 firmware deb。
# 每个 deb 把板型专属固件放到 /lib/firmware/，包之间互斥，避免混装。
# 用法: ./tools/build-firmware-debs.sh [zip目录]
#   zip 目录默认依次尝试 vendor/openstick-v1、$ZIP_DIR；
#   找不到时从 Release vendor-openstick-v1 下载并校验 SHA256。
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$HERE/vendor/openstick-v1"
ZIP_DIR="${1:-${ZIP_DIR:-$VENDOR}}"
OUT="${OUT:-$HERE/out/firmware-debs}"
BOARDS="${BOARDS:-sp970 ufi001c ufi001b}"
VERSION="${VERSION:-1.0.0}"
RELEASE_TAG="${RELEASE_TAG:-vendor-openstick-v1}"
RELEASE_BASE="https://github.com/bbllmaster/ufi-debian13-kernel-build/releases/download/$RELEASE_TAG"
RELEASE_SHA="$VENDOR/SHA256SUMS.txt"
LOCAL_SHA="$VENDOR/SHA256SUMS.local.txt"

command -v curl >/dev/null 2>&1 || { echo "ERROR: curl 未安装"; exit 1; }
command -v dpkg-deb >/dev/null 2>&1 || { echo "ERROR: dpkg-deb 未安装"; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "ERROR: python3 未安装"; exit 1; }
[ -f "$RELEASE_SHA" ] || { echo "ERROR: 缺少 $RELEASE_SHA"; exit 1; }
[ -f "$LOCAL_SHA" ] || { echo "ERROR: 缺少 $LOCAL_SHA"; exit 1; }

mkdir -p "$OUT" "$ZIP_DIR"

for board in $BOARDS; do
  zip="$ZIP_DIR/firmware-$board.zip"
  if [ ! -f "$zip" ]; then
    if grep -q " firmware-$board\.zip\$" "$RELEASE_SHA"; then
      echo "downloading firmware-$board.zip ..."
      curl -fL --retry 2 -o "$zip" "$RELEASE_BASE/firmware-$board.zip"
    else
      echo "ERROR: $zip 不存在，且 Release 未镜像该资产；请放入 ZIP_DIR" >&2
      exit 1
    fi
  fi

  expected="$(cat "$RELEASE_SHA" "$LOCAL_SHA" | awk -v f="firmware-$board.zip" '$2 == f { print $1 }')"
  [ -n "$expected" ] || { echo "ERROR: 校验清单缺少 firmware-$board.zip"; exit 1; }
  actual="$(sha256sum "$zip" | awk '{ print $1 }')"
  [ "$actual" = "$expected" ] || { echo "ERROR: firmware-$board.zip 校验失败"; exit 1; }

  build="$OUT/build-$board"
  rm -rf "$build"
  mkdir -p "$build/DEBIAN" "$build/lib/firmware" \
           "$build/usr/share/doc/ufi-firmware-$board"

  python3 - "$zip" "firmware-$board" "$build/lib/firmware" <<'PY'
import pathlib, sys, zipfile
zip_path, top, dest = sys.argv[1], sys.argv[2], pathlib.Path(sys.argv[3])
with zipfile.ZipFile(zip_path) as z:
    for name in z.namelist():
        if name.endswith("/"):
            continue
        parts = name.split("/")
        if parts[0] != top:
            raise SystemExit(f"unexpected zip entry: {name}")
        rel = "/".join(parts[1:])
        if not rel or ".." in parts:
            raise SystemExit(f"unsafe zip entry: {name}")
        target = dest / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(z.read(name))
PY

  conflicts=""
  for other in $BOARDS; do
    if [ "$other" != "$board" ]; then
      [ -n "$conflicts" ] && conflicts+=", "
      conflicts+="ufi-firmware-$other"
    fi
  done

  cat > "$build/DEBIAN/control" <<EOF
Package: ufi-firmware-$board
Version: $VERSION
Section: non-free/firmware
Priority: optional
Architecture: all
Conflicts: $conflicts
Provides: ufi-firmware
Maintainer: UFI410 Maintainers <ufi410@example.invalid>
Description: vendor firmware blobs for $board (MSM8916)
 Installs mba.mbn, modem.b* and wcnss.* from OpenStick v1
 firmware-$board.zip into /lib/firmware/.
 Install only the package matching your board; the packages conflict
 because they provide different files at the same paths.
EOF

  cat > "$build/usr/share/doc/ufi-firmware-$board/README" <<EOF
ufi-firmware-$board $VERSION
============================

Source: OpenStick v1 release asset firmware-$board.zip
Release: $RELEASE_TAG
SHA256: $expected

Install:
  apt install ./ufi-firmware-${board}_${VERSION}_all.deb

Files are installed into /lib/firmware/ (mba.mbn, modem.b*, wcnss.*).
Only one ufi-firmware-* package may be installed at a time.
EOF

  deb="$OUT/ufi-firmware-${board}_${VERSION}_all.deb"
  dpkg-deb --build --root-owner-group "$build" "$deb" >/dev/null
  echo "built $deb"
  rm -rf "$build"
done

( cd "$OUT" && sha256sum ./*.deb > SHA256SUMS )
echo "checksums: $OUT/SHA256SUMS"
