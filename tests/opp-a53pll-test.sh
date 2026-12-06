#!/usr/bin/env bash
# 回归测试：a53pll 节点必须带 operating-points-v2，且该 PLL OPP 表覆盖 CPU OPP 的最高档。
# 背景：a53pll 没有 OPP 表时 qcom-a53-pll 退回静态表（最高 1401.6MHz），
# clk_round_rate(1939.2MHz) 会经由 APCS 分频器算出 998.4*2=1996.8MHz，
# dev_pm_opp_set_rate() 找不到 OPP，dmesg 报
#   cpu cpu0: dev_pm_opp_set_rate: failed to find OPP for freq 1996800000 (-34)
# 不需要硬件：只用 dtc/fdtget 检查编译出来的 dtb。
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
command -v dtc >/dev/null 2>&1 || { echo "skip: dtc not installed"; exit 0; }
command -v fdtget >/dev/null 2>&1 || { echo "skip: fdtget not installed"; exit 0; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0

max_opp() {
	fdtget -l "$1" "$2" 2>/dev/null |
		sed -n 's/^opp-\([0-9]\+\)$/\1/p' |
		sort -n | tail -1
}

for dts in "$HERE"/dtbs/*.dts; do
	name="$(basename "$dts" .dts)"
	dtb="$TMP/$name.dtb"
	dtc -q -I dts -O dtb -o "$dtb" "$dts" || { echo "FAIL $name: dtc"; fail=1; continue; }

	cpu_max="$(max_opp "$dtb" /opp-table-cpu)"
	pll_max="$(max_opp "$dtb" /opp-table-a53pll)"
	prop="$(fdtget -t x "$dtb" /soc@0/clock@b016000 operating-points-v2 2>/dev/null || true)"

	if [ -z "$prop" ]; then
		echo "FAIL $name: a53pll 缺少 operating-points-v2"
		fail=1
	elif [ -z "$pll_max" ]; then
		echo "FAIL $name: a53pll 的 OPP 表为空"
		fail=1
	elif [ "$pll_max" -lt "$cpu_max" ]; then
		echo "FAIL $name: a53pll 最高 ${pll_max}Hz < CPU 最高 ${cpu_max}Hz"
		fail=1
	else
		echo "ok   $name: a53pll max ${pll_max}Hz >= cpu max ${cpu_max}Hz"
	fi
done

[ "$fail" -eq 0 ] || exit 1
echo "all dtbs ok"
