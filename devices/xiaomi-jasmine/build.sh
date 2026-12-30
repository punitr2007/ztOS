#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Makes the Mi A2's USB trial: ztos.raw (the system, served from this computer)
# and boot-usb.img (kernel 7.2.15 and an initramfs that mounts it over USB).
#
#   build.sh ZTCONFLO_OUT BACKUP OUT
#
# ZTCONFLO_OUT  what `ztconflo build xiaomi-jasmine_sprout` made: boot.img, rootfs.img
# BACKUP        images of your own phone's partitions: modem, bluetooth (or modem_a /
#               modem_b ...), modemst1, modemst2, fsg, fsc (each NAME.img)
# OUT           a new folder. ztos.raw holds copies of the modem's storage with the
#               phone's IMEI and calibration: never publish it.
#
# Needs no root. Needs e2fsprogs, android-tools (simg2img, mkbootimg), 7z, cpio,
# zstd, python3 and curl.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
[ $# = 3 ] || { sed -n '3,17p' "$0" >&2; exit 2; }
CONFLO=$(realpath "$1") BACKUP=$(realpath "$2") OUT=$(realpath -m "$3")
for t in debugfs simg2img mkbootimg 7z cpio zstd python3 curl; do
	command -v $t >/dev/null || { echo "missing: $t" >&2; exit 1; }
done
[ ! -e "$OUT/ztos.raw" ] || { echo "$OUT/ztos.raw is there already" >&2; exit 1; }
image() { local f; for f in "$BACKUP/$1.img" "$BACKUP/$1_a.img" "$BACKUP/$1_b.img"; do [ -f "$f" ] && { echo "$f"; return; }; done; echo "no $1.img in $BACKUP" >&2; return 1; }
MODEM=$(image modem) BT=$(image bluetooth)
for p in modemst1 modemst2 fsg fsc; do image $p >/dev/null; done
umask 077
mkdir -p "$OUT/pkg"
T=$(mktemp -d "$OUT/tmp.XXXXXX")
trap 'rm -rf "$T"' EXIT

echo "== packages"
mkdir "$T/pkg"
while read -r url sum; do
	case $url in ''|'#'*) continue ;; esac
	f=$OUT/pkg/${url##*/}
	[ -f "$f" ] || curl -fL --retry 3 -sS -o "$f" "$url"
	echo "$sum  $f" | sha256sum -c --quiet
	d=$T/pkg/$(basename "$f" .apk); mkdir "$d"
	tar -xzf "$f" -C "$d" 2>/dev/null
	rm -f "$d"/.[A-Z]* "$d"/.pre-* "$d"/.post-* "$d"/.trigger
done < "$HERE/packages.txt"
K=$(echo "$T"/pkg/linux-*) ADRENO=$(echo "$T"/pkg/firmware-qcom-*) JASMINE=$(echo "$T"/pkg/firmware-xiaomi-*)
V=$(basename "$K"/usr/lib/modules/*) M=$(echo "$K"/usr/lib/modules/*)

echo "== the system"
R=$T/root
cp -r "$HERE/overlay" "$R"
mkdir -p "$R/usr/lib/modules" "$R/usr/lib/firmware/postmarketos" "$R/usr/lib/firmware/qca" "$R/var/lib/rmtfs" "$R/etc/systemd/system/multi-user.target.wants"
cp -r "$M" "$R/usr/lib/modules/"
cp -r "$ADRENO/usr/lib/firmware/qcom" "$JASMINE/usr/lib/firmware/ath10k" "$R/usr/lib/firmware/"
for p in musl qrtr-libs libudev-zero zstd-libs rmtfs tqftpserv qcom-diag; do
	for d in "$T"/pkg/$p-[0-9]*/lib "$T"/pkg/$p-[0-9]*/usr; do [ ! -d "$d" ] || cp -r "$d" "$R/opt/musl/"; done
done
[ -x "$R/opt/musl/usr/bin/rmtfs" ] && [ -e "$R/opt/musl/lib/ld-musl-aarch64.so.1" ] || { echo "a helper program is missing" >&2; exit 1; }
7z e -y -o"$R/usr/lib/firmware/postmarketos" "$MODEM" image/mba.mbn 'image/modem.*' 'image/modem*.jsn' image/wlanmdsp.mbn >/dev/null
7z e -y -o"$R/usr/lib/firmware/qca" "$BT" image/crbtfw21.tlv image/crnv21.bin >/dev/null 2>&1 || true # its FAT says it is longer than the partition
[ -s "$R/usr/lib/firmware/postmarketos/wlanmdsp.mbn" ] && [ -s "$R/usr/lib/firmware/qca/crbtfw21.tlv" ] && [ -s "$R/usr/lib/firmware/qca/crnv21.bin" ] || { echo "the firmware is not in $MODEM or $BT" >&2; exit 1; }
# rmtfs's names for modemst1, modemst2, fsg and fsc
cp "$(image modemst1)" "$R/var/lib/rmtfs/modem_fs1"; cp "$(image modemst2)" "$R/var/lib/rmtfs/modem_fs2"
cp "$(image fsg)" "$R/var/lib/rmtfs/modem_fsg"; cp "$(image fsc)" "$R/var/lib/rmtfs/modem_fsc"
for s in touch diag tqftpserv rmtfs bt-address; do ln -s ../mia2-$s.service "$R/etc/systemd/system/multi-user.target.wants/"; done

simg2img "$CONFLO/rootfs.img" "$OUT/ztos.raw" 2>/dev/null || cp --sparse=always "$CONFLO/rootfs.img" "$OUT/ztos.raw"
debugfs -R 'cat /etc/greetd/config.toml' "$OUT/ztos.raw" 2>/dev/null | sed -E 's/^user = .*/user = "alarm"/' > "$T/greetd"
mkdir -p "$R/etc/greetd"; cp "$T/greetd" "$R/etc/greetd/config.toml"
python3 -I "$HERE/put-tree.py" "$R" "$OUT/ztos.raw" > "$T/cmds"
# The S9's USB gadget would take the link the root filesystem is on, and
# ModemManager is not to talk to the modem.
for s in zboot-usb-gadget ModemManager; do echo "rm /etc/systemd/system/multi-user.target.wants/$s.service"; done >> "$T/cmds"
debugfs -w -f "$T/cmds" "$OUT/ztos.raw" > "$T/debugfs.log" 2>&1
if grep -iE 'no space|could not allocate|ext2 .*full' "$T/debugfs.log"; then exit 1; fi
e2fsck -fn "$OUT/ztos.raw" >/dev/null 2>&1 || { echo "ztos.raw is damaged" >&2; exit 1; }

echo "== the boot image"
A=$T/add
mkdir -p "$A/hooks" "$A/usr/lib/firmware/postmarketos" "$A/usr/lib/modules/$V"
install -m755 "$HERE/initramfs/hooks/50-nbd-root.sh" "$A/hooks/"
cp -r "$ADRENO/usr/lib/firmware/qcom" "$A/usr/lib/firmware/"
cp "$JASMINE/usr/lib/firmware/postmarketos/a512_zap.mbn" "$A/usr/lib/firmware/postmarketos/"
cp "$M"/modules.* "$A/usr/lib/modules/$V/"
python3 -I - "$CONFLO/boot.img" "$T/ramdisk" <<'P'
import struct, sys
d = open(sys.argv[1], 'rb').read()
assert d[:8] == b'ANDROID!', 'not a boot image'
kernel, _, ramdisk, _, _, _, _, page = struct.unpack('<8I', d[8:40])
at = page + (kernel + page - 1) // page * page
r = d[at:at + ramdisk]
open(sys.argv[2], 'wb').write(r + b'\0' * (-len(r) % 4))  # the next archive starts at a multiple of 4
P
(cd "$A" && find . -mindepth 1 | cpio -o -H newc -R 0:0 --quiet) | zstd -q -19 >> "$T/ramdisk"
cat "$K/boot/vmlinuz" "$K/boot/dtbs/qcom/sdm660-xiaomi-jasmine.dtb" > "$T/kernel"
mkbootimg --kernel "$T/kernel" --ramdisk "$T/ramdisk" --base 0 --kernel_offset 0x8000 --ramdisk_offset 0x1000000 \
	--second_offset 0xf00000 --tags_offset 0x100 --pagesize 4096 --cmdline 'pmos_root=/dev/nbd0' -o "$OUT/boot-usb.img"
ls -l "$OUT"/ztos.raw "$OUT"/boot-usb.img
echo "now: $HERE/usb-boot.sh $OUT"
