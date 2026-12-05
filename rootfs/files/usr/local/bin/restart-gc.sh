#!/bin/bash
# 热插拔后：若 USB 处于 device（旧接口叫 gadget）角色，重启 adbd。
# 角色读取统一走 usb-role（优先 usb_role_switch，回退 chipidea 旧 role 文件）。
DIR="$(cd "$(dirname "$0")" && pwd)"
ROLE="$("$DIR/usb-role" get 2>/dev/null)"

if [ "$ROLE" = "device" ] || [ "$ROLE" = "gadget" ]
then
	logger "Hotplug event: remove,gc restart"
	systemctl restart linux-adbd-utils
fi

exit 0
