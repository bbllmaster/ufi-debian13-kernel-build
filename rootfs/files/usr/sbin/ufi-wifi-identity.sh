#!/bin/sh
# Make the Wi-Fi AP SSID and hostname unique per device using the last 4
# hex digits of wlan0's MAC address, e.g. 4G-WIFI-C630.
set -eu

IFACE="wlan0"
ADDR_FILE="/sys/class/net/$IFACE/address"
NM_FILE="/etc/NetworkManager/system-connections/WIFI.nmconnection"

mac=""
i=0
while [ "$i" -lt 60 ]; do
	if [ -r "$ADDR_FILE" ]; then
		mac=$(cat "$ADDR_FILE" 2>/dev/null || true)
		if [ -n "$mac" ] && [ "$mac" != "00:00:00:00:00:00" ]; then
			break
		fi
	fi
	sleep 0.5
	i=$((i + 1))
done

[ -n "$mac" ] || exit 0

suffix=$(printf '%s' "$mac" | tr -d ':' | tr 'a-f' 'A-F' | cut -c 9-12)
[ "${#suffix}" -eq 4 ] || exit 0

name="4G-WIFI-$suffix"

printf '%s\n' "$name" > /etc/hostname
if command -v hostname >/dev/null 2>&1; then
	hostname "$name" 2>/dev/null || true
else
	printf '%s\n' "$name" > /proc/sys/kernel/hostname 2>/dev/null || true
fi
if [ -f /etc/hosts ]; then
	sed -i "s/\<4G-wifi\>/$name/g" /etc/hosts 2>/dev/null || true
fi

if [ -f "$NM_FILE" ]; then
	sed -i "s/^ssid=.*/ssid=$name/" "$NM_FILE"
	chmod 600 "$NM_FILE"
fi

logger -t ufi-wifi-identity "set hostname/SSID to $name (wlan0 $mac)" 2>/dev/null || true
