#!/bin/sh
# The phone's own storage: read-only, for everything that comes after.
for b in /sys/block/mmcblk*; do
	for p in /dev/$(basename $b) /dev/$(basename $b)p*; do [ -b "$p" ] && blockdev --setro "$p"; done
	[ -e $b/force_ro ] && echo 1 > $b/force_ro
done
echo "nbd: phone storage ro=$(cat /sys/block/mmcblk1/ro 2>/dev/null)"
modprobe nbd 2>/dev/null
n=0
while [ "$(cat /sys/block/nbd0/size 2>/dev/null || echo 0)" = 0 ]; do
	[ $n -ge 300 ] && break
	nbd-client 172.16.42.2 10809 /dev/nbd0 && sleep 1
	n=$((n+1)); sleep 2
done
echo "nbd: size $(cat /sys/block/nbd0/size) after $n tries"
