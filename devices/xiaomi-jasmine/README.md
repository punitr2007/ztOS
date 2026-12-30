# Xiaomi Mi A2 (`jasmine_sprout`)

An experimental port, tried on one phone. ztOS runs **from a computer over USB**:
the kernel is loaded with `fastboot boot`, the system is a file on the computer,
and the initramfs makes the phone's storage read-only. Android stays as it is and
comes back with a restart. It is not a replacement for a phone's system yet:
there is no sound, no camera and no phone.

The phone was brought up by hand, step by step. `build.sh` collects those steps; its
output was checked file by file, but a phone was not yet started with it.

| | |
|---|---|
| SoC | Qualcomm Snapdragon 660 (SDM660), Adreno 512 |
| Memory | 4 GB |
| Display | 1080×2160 IPS (NT36672A, with the touch controller in the same chip) |
| Kernel | postmarketOS `linux-postmarketos-qcom-sdm660` 7.2.15 (close to mainline) |
| Base | an image from [ztConflo](https://github.com/Zerone-Laboratories/ztconflo), changed by `build.sh` |

## What works

*Works*: tried on the phone. *Untested*: in place, not tried.

| Feature | Status | Notes |
|---|---|---|
| Boot over USB | Works | About two minutes to Start |
| Boot from the phone's storage | Not started | See "What is next" |
| Panel, 1080×2160 at 60 Hz | Works | `scale = 3` |
| GPU | Works | freedreno, OpenGL ES 3.1. The shell's animations: about 17 ms a frame |
| Touchscreen | Works | Needs `mia2-touch.service`, see below |
| Wi-Fi | Works | WCN3990. 2.4 and 5 GHz networks are found; joined one, internet access |
| Battery and charging | Works | The level and the state are shown |
| USB networking | Works | `ssh alarm@172.16.42.1` |
| Brightness | Works | Install `brightnessctl`; without it the shell darkens the picture |
| Bluetooth | Partial | Turns on and finds devices. Pairing and sound over it were not tried. Install `bluez` and `bluez-utils`, enable `bluetooth` |
| Firefox | Partial | Starts and loads; hardly used yet |
| The USB link | Partial | It stalls for seconds, at times for half a minute, under load (`nbd0: Possible stuck request`). Nothing was lost, but the phone freezes meanwhile |
| Vibration, keys, sleep | Untested | |
| Speaker, microphone, headphones | Broken | No sound card |
| Calls, SMS, mobile data | Broken | The modem's processor runs, for the Wi-Fi only; ModemManager is off |
| Cameras, GPS, fingerprint, accelerometer | Broken | As on the phone's postmarketOS page |

## Try it

You need an unlocked bootloader, a Linux computer that stays connected, 12 GB of
space, and images of **your own phone's** partitions `modem`, `bluetooth`,
`modemst1`, `modemst2`, `fsg` and `fsc`. With root in Android, for each:

```sh
adb exec-out "su -c 'dd if=/dev/block/by-name/modem_a 2>/dev/null'" > backup/modem_a.img
```

(`modem` and `bluetooth` are in two slots; take the one of the running slot, which
`adb shell getprop ro.boot.slot_suffix` tells. The other four have no suffix.)

```sh
ztconflo build xiaomi-jasmine_sprout                              # boot.img and rootfs.img
devices/xiaomi-jasmine/build.sh ZTCONFLO_OUT backup ~/mia2-ztos   # ztos.raw and boot-usb.img
devices/xiaomi-jasmine/usb-boot.sh ~/mia2-ztos
```

With a firewall, let the phone reach TCP port 10809 on the USB interface. The user
is what ztConflo made, `alarm` with the password `alarm`, and SSH is on: change the
password (`passwd`) before you join a Wi-Fi network.

> **Keep `ztos.raw` and the backup to yourself.** They hold the modem's storage,
> with the phone's IMEI and radio calibration.

> **Do not use the `flash.sh` that ztConflo makes** to try it out: it overwrites
> `boot` of the running slot and all of `userdata`, which are Android's.

## What was wrong, and why

- **Nothing on the screen.** The image's `greetd` starts the session as `zerone`,
  the user of the S9 installer; ztConflo makes `alarm`.
- **No GPU firmware and no kernel modules in the image.** They were missing from
  the ztConflo build. A likely reason: it copies `lib/modules` and `lib/firmware`
  from the packages, and postmarketOS now has both under `usr/lib`.
- **No touch, on some starts.** The touch driver follows the panel. Probed before
  the panel is registered it logs `probing in follower mode`, ignores the error and
  never makes its input device. `mia2-touch.service` loads it once the display has
  its connector. Do not unbind the driver in that state: `nvt_ts_remove` uses the
  panel it does not have, and the kernel oopses.
- **Wi-Fi needs the modem.** The WCN3990's firmware runs in the modem's processor,
  which wants its storage (`rmtfs`), a file server (`tqftpserv`) and an answer from
  a diagnostics service (`diag-router`). Without the last one it crashes after 20 to
  40 seconds: `dog_hb.c:266:Task starvation: diag`.
- **Bluetooth has no address.** The kernel leaves the controller "unconfigured" and
  `bluetoothctl power on` hangs at `off-enabling`. `mia2-bt-address` gives it one made
  from the serial number.
- **The modem's storage is never the phone's.** `rmtfs` gets copies in files (`-o`)
  and keeps the modem's changes in memory (`-r`).
- **The programs are Alpine's.** Arch Linux ARM has no `rmtfs`, `tqftpserv` or
  `diag-router`, so they run with their own musl from `/opt/musl`.
- **The network the root filesystem is on.** The S9's USB gadget service,
  NetworkManager and systemd-networkd all leave `usb0` alone.

## Installing programs

```sh
sudo pacman -Sy --needed brightnessctl bluez bluez-utils firefox libjxl
sudo systemctl enable --now bluetooth
```

`pacman` needs `DisableSandbox` in `/etc/pacman.conf`: this kernel has no Landlock.
The image was older than the mirror, so `libjxl` is there for Firefox's `ffmpeg`. A
full update (`-Syu`) was not tried; it brings a new major version of OpenSSL.

## What is next

1. **Start without a computer.** The phone has A/B slots. A system of this size
   less the package cache and the manuals fits `system_a` (3 GB), with `vendor_a`
   (2 GB) for files, so Android could stay in slot B with its `userdata`. Not tried.
   Compare the two slots' firmware (`xbl`, `abl`, `tz` ...) before changing slots.
2. **Touch, in the kernel:** the driver should return the error of
   `drm_panel_add_follower` (it is `-EPROBE_DEFER`) and be probed again. The service
   is then not needed.
3. **ztConflo:** `usr/lib` paths, the user of `greetd`, no S9 USB gadget on other
   phones, and a check that the image has the modules of its kernel.
4. **A MAC address** from the phone, instead of one made up for each network.
5. **Sound:** the ADSP's firmware is not loaded, and the amplifier (TAS2557) needs a
   sound card in the device tree.
6. **A splash screen:** the initramfs has no modules for the display, so there is
   no picture of ztOS's own until the system starts.
7. A built `rmtfs`, `tqftpserv` and `diag-router` for Arch Linux ARM.

## Files

| | |
|---|---|
| `build.sh` | makes the two images, without root |
| `usb-boot.sh` | starts the phone with them |
| `packages.txt` | what is downloaded, with checksums |
| `overlay/` | goes into the system |
| `initramfs/` | goes into the boot image |
| `put-tree.py` | writes files into an ext4 image that is not mounted |

Thanks to postmarketOS for the SDM660 kernel, the firmware packages and
`qcom-diag`, and to linux-msm for `rmtfs` and `tqftpserv`.
