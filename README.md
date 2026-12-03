# Onn-4k-Plus-Root

A helper script for rooting the **onn. 4K Plus** Google TV streaming box
(Walmart's onn. brand, Amlogic-based) with **Magisk**.

> ⚠️ This is for a device **you own**. Rooting erases your data, voids the
> warranty, and can break OTA updates. A wrong boot image can brick the box.
> Proceed at your own risk.

## ⚠️ Read this before anything else

The onn. 4K family spans **different chipsets with completely different root
methods**, and the exact method also depends on your firmware build. There is
**no confirmed, 4K-Plus-specific** guide this script was verified against, so
you must determine two things first:

1. **Which SoC your unit has.** Run `./root-onn-4k-plus.sh info` — it prints the
   platform/hardware props and a hint. Amlogic units may need "Burn Mode" (the
   Amlogic USB Burning Tool), *not* plain fastboot. Realtek units (e.g.
   RTD1325) typically root by patching `init_boot`.
2. **Whether the bootloader can still be unlocked.** On recent onn boxes the
   **forced OTA update during setup permanently disables bootloader unlock**.
   If your box already updated (reference build `URO4.260304.092.16202347`),
   it may be locked and **unrootable** — nothing in this repo can bypass that.

Then find a current root thread for *exactly* your SoC and build (XDA's onn.
sub-forums are the usual place) and confirm the steps match before flashing.
This script automates the generic fastboot path; adapt it to your device.

## What can and can't be scripted

Rooting an Android device is the standard **Magisk boot-image** workflow:

1. Enable Developer options + USB debugging. *(manual, on the device)*
2. Unlock the bootloader. *(scripted — erases data)*
3. Get the **stock firmware that matches your exact build** and extract its
   `boot.img`. *(manual — you must source this)*
4. Patch that `boot.img` with the **Magisk app** on the device. *(manual —
   Magisk does the patching)*
5. Flash the patched image and reboot. *(scripted)*

There is **no single command** that roots the box, and this script never
downloads firmware or exploits for you — you supply the patched image, so you
stay in control of exactly what gets flashed. The script automates steps 2 and
5 and safely guides the rest.

## Requirements

- A computer with Android **platform-tools** (`adb` and `fastboot`) on `PATH`.
  - Linux: `sudo apt install android-tools-adb android-tools-fastboot` (or your distro's package)
  - macOS: `brew install android-platform-tools`
  - Windows: download Google's SDK Platform-Tools and run the script via Git Bash / WSL
- A USB cable (or USB-A ↔ the box's port) to connect the box to the computer.
- The Magisk APK (from the official [topjohnwu/Magisk](https://github.com/topjohnwu/Magisk) releases).

## Step by step

### 1. Enable Developer options and USB debugging (on the TV)

- **Settings → System → About** → scroll to **Android TV OS build** (or
  **Build**) and click it **7 times** until it says you're a developer.
- **Settings → System → Developer options** → turn on **USB debugging** and
  **OEM unlocking**.
- Connect the box to your computer, then accept the **Allow USB debugging?**
  prompt on the TV.

### 2. Confirm the connection and read your build

```bash
chmod +x root-onn-4k-plus.sh
./root-onn-4k-plus.sh check
./root-onn-4k-plus.sh info
```

Write down the **build fingerprint** it prints. The `boot.img` you patch in
step 4 **must come from this exact build**, or flashing it can brick the box.

### 3. Get the stock firmware and extract `boot.img`

Obtain the firmware image that matches the fingerprint from step 2 (from the
vendor's update package or a trusted community archive for your exact model and
build). Extract `boot.img` from it. Depending on the package format you may need
a tool such as `payload-dumper-go` (for `payload.bin`) or an Amlogic image
unpacker.

### 4. Patch `boot.img` with Magisk

- Install the Magisk APK on the box (sideload with `adb install Magisk.apk`).
- Copy the stock `boot.img` to the box (`adb push boot.img /sdcard/Download/`).
- Open **Magisk → Install → Select and Patch a File**, pick the `boot.img`.
- Magisk writes `magisk_patched-XXXXX.img` to `Download/`. Pull it back:

```bash
adb pull /sdcard/Download/magisk_patched-XXXXX.img ./magisk_patched_boot.img
```

### 5. Unlock, flash, and reboot

Run the full guided flow (it will ask for confirmation before each destructive
step):

```bash
./root-onn-4k-plus.sh root ./magisk_patched_boot.img
```

Or do the steps individually:

```bash
./root-onn-4k-plus.sh unlock                     # reboots to bootloader, then unlocks (ERASES DATA)
./root-onn-4k-plus.sh flash ./magisk_patched_boot.img
./root-onn-4k-plus.sh reboot
```

The first boot after rooting can take several minutes. When it comes up, open
the Magisk app — it should report an active root install.

## Notes and troubleshooting

- **A/B slots:** some builds use `boot_a` / `boot_b`. The script detects the
  active slot and offers to flash the slot-specific partition.
- **Different boot partition:** if your build roots via `init_boot` or
  `vendor_boot`, set it explicitly:
  ```bash
  BOOT_PARTITION=init_boot ./root-onn-4k-plus.sh flash ./magisk_patched_boot.img
  ```
- **Bootloader won't unlock:** if both `fastboot flashing unlock` and
  `fastboot oem unlock` are rejected, the vendor may have locked the bootloader
  on your unit, or OEM unlocking wasn't enabled in Developer options.
- **Recovery:** keep the **stock** `boot.img` so you can `fastboot flash boot
  stock_boot.img` to undo root if something goes wrong.

## Commands

```
check                     Verify tools and adb connectivity
info                      Show model / build fingerprint
bootloader                Reboot into fastboot mode
unlock                    Unlock the bootloader (ERASES DATA)
flash <patched_boot.img>  Flash a Magisk-patched boot image
root  <patched_boot.img>  Full flow: check → bootloader → unlock → flash → reboot
reboot                    Reboot from fastboot back into Android
help                      Show help
```
