#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Starts ztOS on the Mi A2 without installing it: the kernel is loaded over USB
# (`fastboot boot`) and the system stays in ztos.raw on this computer.
#
#   usb-boot.sh OUT [SERIAL]
#
# Nothing is written to the phone, whose storage the initramfs makes read-only.
# Keep the cable in and this running. Back to Android: hold power for ten seconds.
set -u
OUT=${1:?the folder that build.sh made} S=${2:-}
cd "$OUT" || exit 1
fb() { fastboot ${S:+-s "$S"} "$@"; }
in_fastboot() { fastboot devices | grep -q "^${S:-.}"; }
# the phone's network, by the initramfs's USB ids
iface() { local n; for n in /sys/class/net/*/device/..; do [ "$(cat "$n/idVendor" "$n/idProduct" 2>/dev/null | tr '\n' :)" = 18d1:d001: ] && { basename "$(dirname "$(dirname "$n")")"; return; }; done; return 1; }

# A server left from the last time still waits for a phone that is gone.
pkill -f "^qemu-nbd .*ztos\.raw" && sleep 1
e2fsck -fp ztos.raw; [ $? -lt 4 ] || { echo "ztos.raw is damaged: e2fsck -f ztos.raw" >&2; exit 1; }
if ! in_fastboot; then
	adb ${S:+-s "$S"} reboot bootloader || { echo "connect the phone with USB debugging on, or in fastboot mode" >&2; exit 1; }
fi
echo "waiting for fastboot"; until in_fastboot; do sleep 1; done
[ "$(fb getvar product 2>&1 | sed -n 's/^product: *//p')" = jasmine ] || { echo "this is not a Mi A2" >&2; exit 1; }
fb boot boot-usb.img || exit 1
echo "waiting for Linux"; until IF=$(iface); do sleep 1; done
# The phone's DHCP server ends when its system starts, so the address is fixed.
if command -v nmcli >/dev/null; then
	nmcli -t con show ztos-usb >/dev/null 2>&1 || nmcli con add type ethernet con-name ztos-usb ifname "$IF" \
		ipv4.method manual ipv4.addresses 172.16.42.2/24 ipv4.never-default yes ipv6.method link-local connection.autoconnect-priority 50 >/dev/null
	nmcli con modify ztos-usb ifname "$IF"; nmcli con up ztos-usb >/dev/null
fi
until ip -4 addr show "$IF" 2>/dev/null | grep -q 172.16.42.2; do sleep 1; done
echo "serving the system on $IF; ztOS is there in about two minutes"
echo "(behind a firewall: allow TCP port 10809 from 172.16.42.1 on $IF)"
exec qemu-nbd -t -f raw -b 172.16.42.2 -p 10809 --cache=writeback ztos.raw
