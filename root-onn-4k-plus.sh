#!/usr/bin/env bash
#
# root-onn-4k-plus.sh
# ------------------------------------------------------------------------------
# Helper for rooting the onn. 4K Plus Google TV streaming box (Amlogic-based)
# using the standard Magisk + bootloader-unlock workflow.
#
# WHAT THIS SCRIPT DOES (the automatable parts):
#   - Verifies adb/fastboot are installed and the device is reachable
#   - Enables you to reboot into the bootloader (fastboot) mode
#   - Unlocks the bootloader (this WIPES the device)
#   - Flashes a Magisk-PATCHED boot image that YOU supply
#   - Reboots the device
#
# WHAT YOU MUST DO YOURSELF (cannot be scripted safely/reliably):
#   - Enable Developer options + USB debugging on the device
#   - Obtain the STOCK firmware that exactly matches your current build, and
#     extract its boot.img
#   - Install the Magisk APK on the device and use it to PATCH that boot.img
#   - Copy the patched image back to this computer
#
# See README.md in this repo for the full step-by-step, including how to get
# into Developer options on Google TV and where to get firmware.
#
# ⚠️  WARNINGS
#   - Unlocking the bootloader ERASES ALL DATA on the device.
#   - Flashing the WRONG boot image can soft-brick (or hard-brick) the box.
#     Only flash a boot.img that was patched from YOUR device's exact firmware.
#   - This is for a device YOU OWN. Rooting voids warranty and can break OTA
#     updates. Proceed at your own risk.
#   - This script never downloads firmware or exploits for you — you provide
#     the patched image. That keeps you in control of what gets flashed.
# ------------------------------------------------------------------------------

set -euo pipefail

# ------------------------------- configuration --------------------------------
# Partition that holds the kernel/ramdisk. On most Amlogic Google TV devices
# this is "boot". Some A/B devices need a slot suffix (boot_a / boot_b) — the
# script auto-detects the active slot and adjusts if the plain name fails.
BOOT_PARTITION="${BOOT_PARTITION:-boot}"

# ------------------------------- pretty output --------------------------------
if [[ -t 1 ]]; then
  BOLD=$'\e[1m'; RED=$'\e[31m'; GRN=$'\e[32m'; YEL=$'\e[33m'; BLU=$'\e[34m'; RST=$'\e[0m'
else
  BOLD=""; RED=""; GRN=""; YEL=""; BLU=""; RST=""
fi
info()  { echo "${BLU}${BOLD}==>${RST} $*"; }
ok()    { echo "${GRN}${BOLD}[ok]${RST} $*"; }
warn()  { echo "${YEL}${BOLD}[!]${RST}  $*" >&2; }
die()   { echo "${RED}${BOLD}[x]${RST}  $*" >&2; exit 1; }

confirm() {
  # confirm "question" — returns 0 on yes, 1 otherwise
  local reply
  read -r -p "${BOLD}$1${RST} [y/N] " reply || true
  [[ "$reply" == "y" || "$reply" == "Y" ]]
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "'$1' not found in PATH. Install Android platform-tools (adb & fastboot) first."
}

# ------------------------------- adb helpers ----------------------------------
adb_device_serial() {
  # Prints the serial of the single connected 'device' state entry, or empty.
  adb devices | awk 'NR>1 && $2=="device" {print $1}'
}

wait_for_adb() {
  info "Waiting for device in adb mode (authorize the USB debugging prompt on the TV if asked)..."
  adb wait-for-device
}

fastboot_present() {
  fastboot devices 2>/dev/null | grep -q "fastboot"
}

wait_for_fastboot() {
  info "Waiting for device in fastboot (bootloader) mode..."
  local tries=0
  until fastboot_present; do
    sleep 1
    tries=$((tries+1))
    [[ $tries -gt 120 ]] && die "Device did not appear in fastboot mode within 120s."
  done
}

# ------------------------------- steps ----------------------------------------
check_tools() {
  info "Checking required tools..."
  require_cmd adb
  require_cmd fastboot
  ok "adb: $(adb version | head -n1)"
  ok "fastboot: $(fastboot --version | head -n1)"
}

check_device() {
  info "Looking for the device over adb..."
  adb start-server >/dev/null 2>&1 || true
  local serials count
  serials="$(adb_device_serial)"
  count="$(printf '%s\n' "$serials" | grep -c . || true)"
  if [[ "$count" -eq 0 ]]; then
    warn "No authorized adb device found."
    echo "  - On the TV: Settings → System → About → tap 'Android TV OS build' (or 'Build') 7x to enable Developer options."
    echo "  - Then Settings → System → Developer options → enable 'USB debugging'."
    echo "  - Connect the box to this computer and accept the 'Allow USB debugging?' prompt."
    die "Connect the device and re-run."
  elif [[ "$count" -gt 1 ]]; then
    die "More than one adb device is connected. Disconnect the others and re-run."
  fi
  ok "Found device: $serials"
  info "Model / build info:"
  adb shell getprop ro.product.model 2>/dev/null     | sed 's/^/    model:    /' || true
  adb shell getprop ro.build.fingerprint 2>/dev/null | sed 's/^/    build:    /' || true
  info "Chipset / platform (determines WHICH root method applies):"
  adb shell getprop ro.board.platform 2>/dev/null    | sed 's/^/    platform: /' || true
  adb shell getprop ro.hardware 2>/dev/null          | sed 's/^/    hardware: /' || true
  adb shell getprop ro.boot.hardware 2>/dev/null     | sed 's/^/    soc.boot: /' || true
  adb shell getprop ro.product.device 2>/dev/null    | sed 's/^/    device:   /' || true
  # Heuristic hint about the SoC family and the likely boot partition.
  local plat; plat="$(adb shell getprop ro.board.platform 2>/dev/null | tr -d '[:space:]')"
  case "$plat" in
    *amlogic*|gxl|g12*|sm1|s4|s905*|t7*) warn "Looks Amlogic — bootloader unlock may need 'Burn Mode' (USB Burning Tool), not plain fastboot." ;;
    *rtd*|*realtek*)  warn "Looks Realtek (e.g. RTD1325) — root is typically by patching 'init_boot'; set BOOT_PARTITION=init_boot." ;;
    "") warn "Could not read ro.board.platform; check the raw values above." ;;
    *) warn "Unrecognised platform '$plat' — look up a root thread for exactly this SoC before flashing." ;;
  esac
  warn "Record the build fingerprint above — the boot.img you patch MUST come from this exact build."
  warn "If this unit has already taken the setup-time OTA, the bootloader may be PERMANENTLY locked and unrootable."
}

reboot_bootloader() {
  info "Rebooting the device into the bootloader (fastboot) mode..."
  adb reboot bootloader
  wait_for_fastboot
  ok "Device is in fastboot mode: $(fastboot devices | awk '{print $1}')"
}

show_unlock_state() {
  info "Current bootloader unlock state:"
  fastboot getvar unlocked 2>&1 | grep -i unlocked || warn "Could not read 'unlocked' var (not all bootloaders expose it)."
}

unlock_bootloader() {
  echo
  warn "Unlocking the bootloader will ERASE ALL DATA on the device."
  warn "It also requires that OEM unlocking was enabled in Developer options beforehand."
  if ! confirm "Proceed to unlock the bootloader now?"; then
    info "Skipping bootloader unlock."
    return 0
  fi
  info "Sending unlock command. WATCH THE TV SCREEN — you may have to confirm with the remote."
  # Different bootloaders accept different verbs; try the common ones in order.
  if fastboot flashing unlock 2>/dev/null; then
    ok "'fastboot flashing unlock' accepted."
  elif fastboot oem unlock 2>/dev/null; then
    ok "'fastboot oem unlock' accepted."
  else
    die "Both 'flashing unlock' and 'oem unlock' failed. Your bootloader may be locked by the vendor, or OEM unlocking isn't enabled."
  fi
  info "If prompted on the TV, select 'Unlock' / 'Yes' with the remote. The device may reboot and factory-reset."
  show_unlock_state
}

flash_boot() {
  local img="$1"
  [[ -f "$img" ]] || die "Patched boot image not found: $img"

  # Basic sanity: Android boot images start with the magic "ANDROID!".
  if ! head -c 8 "$img" | grep -aq "ANDROID!"; then
    warn "'$img' does not start with the 'ANDROID!' magic of a standard boot image."
    warn "If this is a vendor_boot or init_boot image, set BOOT_PARTITION accordingly and re-check."
    confirm "Flash it anyway?" || die "Aborted by user."
  fi

  echo
  warn "About to flash '$img' to the '$BOOT_PARTITION' partition."
  warn "Flashing a boot image that does NOT match your firmware can brick the device."
  confirm "This is a Magisk-patched copy of THIS device's own boot.img — flash it?" || die "Aborted by user."

  # Detect A/B slot if present and adjust the target partition name.
  local target="$BOOT_PARTITION"
  local slot
  slot="$(fastboot getvar current-slot 2>&1 | awk -F': ' '/current-slot/{print $2}' | tr -d '[:space:]' || true)"
  if [[ -n "${slot:-}" && "$slot" != "(bootloader)" ]]; then
    info "Device reports A/B slots; active slot: '$slot'."
    if confirm "Flash to the slot-specific partition '${BOOT_PARTITION}_${slot}' instead of '${BOOT_PARTITION}'?"; then
      target="${BOOT_PARTITION}_${slot}"
    fi
  fi

  info "Flashing ${target}..."
  fastboot flash "$target" "$img"
  ok "Flashed ${target}."
}

reboot_system() {
  info "Rebooting the device back into Android..."
  fastboot reboot
  ok "Reboot command sent. The first boot after rooting can take several minutes."
  echo
  info "After it boots: open the Magisk app and confirm it reports an active root install."
}

usage() {
  cat <<EOF
${BOLD}root-onn-4k-plus.sh${RST} — Magisk rooting helper for the onn. 4K Plus

Usage:
  $0 <command> [args]

Commands:
  check                     Verify tools and that the device is reachable over adb
  info                      Show the device model / build fingerprint (need this to get
                            the right firmware before patching)
  bootloader                Reboot the device into fastboot/bootloader mode
  unlock                    Unlock the bootloader (reboots to bootloader first; ERASES DATA)
  flash <patched_boot.img>  Flash a Magisk-patched boot image (device must be in fastboot)
  root  <patched_boot.img>  Full guided flow: check → reboot bootloader → unlock → flash → reboot
  reboot                    Reboot from fastboot back into Android
  help                      Show this help

Environment:
  BOOT_PARTITION   Partition to flash (default: boot). Use e.g. init_boot on some devices.

Typical session:
  1) $0 check
  2) $0 info                 # note the build fingerprint
  3) <get matching firmware, extract boot.img, patch it in the Magisk app, copy it here>
  4) $0 root ./magisk_patched_boot.img
EOF
}

# ------------------------------- dispatch -------------------------------------
main() {
  local cmd="${1:-help}"
  case "$cmd" in
    check)       check_tools; check_device ;;
    info)        check_tools; check_device ;;
    bootloader)  check_tools; check_device; reboot_bootloader; show_unlock_state ;;
    unlock)      check_tools; check_device; reboot_bootloader; show_unlock_state; unlock_bootloader ;;
    flash)
      [[ $# -ge 2 ]] || die "Usage: $0 flash <patched_boot.img>"
      check_tools
      fastboot_present || die "Device is not in fastboot mode. Run '$0 bootloader' first."
      flash_boot "$2"
      ;;
    root)
      [[ $# -ge 2 ]] || die "Usage: $0 root <patched_boot.img>"
      [[ -f "$2" ]] || die "Patched boot image not found: $2"
      check_tools
      check_device
      reboot_bootloader
      show_unlock_state
      unlock_bootloader
      flash_boot "$2"
      reboot_system
      ;;
    reboot)      check_tools; fastboot_present || die "Device is not in fastboot mode."; reboot_system ;;
    help|-h|--help) usage ;;
    *) warn "Unknown command: $cmd"; echo; usage; exit 1 ;;
  esac
}

main "$@"
