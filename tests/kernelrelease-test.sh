#!/usr/bin/env bash
# 回归测试：内核版本串里 localversion 只能出现一次。
#
# 真因：kernel 的 scripts/setlocalversion 末尾是
#   echo "${KERNELVERSION}${file_localversion}${config_localversion}${LOCALVERSION}${scm_version}"
# 所以 CI job env 里那个叫 LOCALVERSION 的变量会被无条件再追加一次，
# 与 CONFIG_LOCALVERSION 叠加成 7.0.0-bl-compile-bl-compile；同时它会让 `+` 消失。
#
# 这里直接读生产配置（.github/workflows/build.yml 的 LOCALVERSION）并用真实的
# scripts/setlocalversion 计算版本串，改回非空值测试就会失败。
#
# 用法: KERNEL_SRC=/path/to/linux tests/kernelrelease-test.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
KERNEL_SRC="${KERNEL_SRC:-$HERE/work/linux}"
LV_EXPECT='-bl-compile'

if [ ! -x "$KERNEL_SRC/scripts/setlocalversion" ]; then
  echo "skip: 未找到 $KERNEL_SRC/scripts/setlocalversion（设置 KERNEL_SRC 指向内核源码树）"
  exit 0
fi

# build.yml 中传给 job env 的 LOCALVERSION 值（去掉引号）
LV_ENV="$(grep -E '^[[:space:]]+LOCALVERSION:' "$HERE/.github/workflows/build.yml" \
  | sed -E "s/^[[:space:]]*LOCALVERSION:[[:space:]]*//; s/^[\"']//; s/[\"']\$//" || true)"
echo "build.yml LOCALVERSION env = '${LV_ENV}'"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/include/config"
printf 'CONFIG_LOCALVERSION=%s\nCONFIG_LOCALVERSION_AUTO=n\n' "$LV_EXPECT" > "$TMP/include/config/auto.conf"
git -C "$TMP" init -q
git -C "$TMP" -c user.email=t@t -c user.name=t commit -q --allow-empty -m t

KREL="$(cd "$TMP" && KERNELVERSION=7.0.0 LOCALVERSION="$LV_ENV" \
  sh "$KERNEL_SRC/scripts/setlocalversion" .)"
echo "kernelrelease = ${KREL}"

[ "$KREL" = "7.0.0${LV_EXPECT}" ] || { echo "FAIL: 期望 7.0.0${LV_EXPECT}，实际 ${KREL}"; exit 1; }
N="$(printf '%s' "$KREL" | grep -o -- "$LV_EXPECT" | wc -l)"
[ "$N" -eq 1 ] || { echo "FAIL: ${LV_EXPECT} 出现 ${N} 次"; exit 1; }
echo "ok - kernelrelease 只有一份 localversion"
