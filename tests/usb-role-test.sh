#!/bin/bash
# usb-role / restart-gc.sh 回归测试：
# 用伪造的 sysfs 树分别模拟 6.19/7.0 的 usb_role_switch 与旧 chipidea role 文件，
# 执行生产脚本（不复制其逻辑），校验角色判断与切换。
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/rootfs/files/usr/local/bin"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/calls"
cat > "$TMP/bin/systemctl" <<EOF
#!/bin/sh
echo "\$*" >> "$TMP/calls/systemctl"
EOF
cat > "$TMP/bin/logger" <<EOF
#!/bin/sh
echo "\$*" >> "$TMP/calls/logger"
EOF
chmod +x "$TMP/bin/systemctl" "$TMP/bin/logger"

pass=0
fail=0
check() { # check <描述> <期望> <实际>
	if [ "$2" = "$3" ]; then
		pass=$((pass + 1))
		echo "ok   - $1"
	else
		fail=$((fail + 1))
		echo "FAIL - $1: 期望 '$2'，实际 '$3'"
	fi
}

# 新接口：usb_role_switch（6.19/7.0 默认路径）
new_switch() {
	S="$(mktemp -d "$TMP/sys.XXXXXX")"
	mkdir -p "$S/class/usb_role/ci_hdrc.0-role-switch"
	echo "$1" > "$S/class/usb_role/ci_hdrc.0-role-switch/role"
	echo "$S"
}

# 旧接口：chipidea 设备属性（DT 无 usb-role-switch 时的回退路径）
old_attr() {
	S="$(mktemp -d "$TMP/sys.XXXXXX")"
	mkdir -p "$S/class/udc/ci_hdrc.0/device/driver/ci_hdrc.0"
	echo "$1" > "$S/class/udc/ci_hdrc.0/device/driver/ci_hdrc.0/role"
	echo "$S"
}

run_gc() { # run_gc <sysfs>：执行生产脚本，返回 systemctl 调用次数
	rm -f "$TMP/calls/systemctl"
	USB_SYSFS_ROOT="$1" PATH="$TMP/bin:$PATH" "$BIN/restart-gc.sh"
	[ -f "$TMP/calls/systemctl" ] && wc -l < "$TMP/calls/systemctl" | tr -d ' ' || echo 0
}

# 1. 新接口 device → 识别为 device 且重启 adbd
S="$(new_switch device)"
check "usb_role device 时 get=device" device \
	"$(USB_SYSFS_ROOT="$S" "$BIN/usb-role" get)"
check "usb_role device 时重启 adbd" 1 "$(run_gc "$S")"

# 2. 新接口 host → 不重启
S="$(new_switch host)"
check "usb_role host 时 get=host" host \
	"$(USB_SYSFS_ROOT="$S" "$BIN/usb-role" get)"
check "usb_role host 时不重启 adbd" 0 "$(run_gc "$S")"

# 3. 旧接口 gadget → 归一化为 device 且重启（6.19 兼容）
S="$(old_attr gadget)"
check "旧接口 gadget 归一化为 device" device \
	"$(USB_SYSFS_ROOT="$S" "$BIN/usb-role" get)"
check "旧接口 gadget 时重启 adbd" 1 "$(run_gc "$S")"

# 4. 旧接口 host → 不重启
S="$(old_attr host)"
check "旧接口 host 时 get=host" host \
	"$(USB_SYSFS_ROOT="$S" "$BIN/usb-role" get)"
check "旧接口 host 时不重启 adbd" 0 "$(run_gc "$S")"

# 5. 切换写入：新接口原样写 host/device
S="$(new_switch device)"
USB_SYSFS_ROOT="$S" "$BIN/usb-role" host
check "新接口切换到 host" host \
	"$(cat "$S/class/usb_role/ci_hdrc.0-role-switch/role")"

# 6. 切换写入：旧接口 device 映射为 gadget
S="$(old_attr host)"
USB_SYSFS_ROOT="$S" "$BIN/usb-role" device
check "旧接口切换到 device 写 gadget" gadget \
	"$(cat "$S/class/udc/ci_hdrc.0/device/driver/ci_hdrc.0/role")"

# 7. 旧接口不支持 none
S="$(old_attr host)"
USB_SYSFS_ROOT="$S" "$BIN/usb-role" none 2>/dev/null
check "旧接口 none 返回非零" 1 "$?"

echo
echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
