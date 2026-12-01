#!/bin/bash

# Usage: ./flash.sh <TARGET> [--sdcard] [--usb] [--encrypt [--disk-key FILE]]
#                   [--secure-boot KEYS | --uefi-secure-boot KEYS]
#
# TARGET: PAB | JAJ | PAB_V3
#
# Flashes a previously-built target directly from its staging directory.
# The device must be in USB recovery mode before running this script.
#
# --encrypt puts the rootfs on a LUKS partition that the module unlocks by itself at
# boot and that the SSD alone cannot open (NVMe only; docs/disk_encryption.md). It
# generates a random disk key under ~/.ark-jetson-keys/, or uses the one --disk-key names.
#
# --uefi-secure-boot KEYS enables UEFI Secure Boot with the key directory that
# scripts/secure_boot/gen_secure_boot_keys.sh makes; it needs no fuses and a plain
# reflash undoes it. --secure-boot KEYS also signs and encrypts the boot chain, for a
# module already fused with that directory's fuses.xml (NVMe only; docs/secure_boot.md).

# ── Argument parsing ────────────────────────────────────────────────────────

STORAGE_DEV="nvme0n1p1"
USE_INITRD=true
FLASH_TARGET="jetson-orin-nano-devkit-super"
TARGET=""
ENCRYPT=false
DISK_KEY=""
SECURE_BOOT_MODE=""
SECURE_BOOT_KEYS=""
SB_FLASH_ARGS=()
USAGE="Usage: ./flash.sh <PAB | JAJ | PAB_V3> [--sdcard] [--usb] [--encrypt [--disk-key FILE]] [--secure-boot KEYS | --uefi-secure-boot KEYS]"

while [[ $# -gt 0 ]]; do
    case $1 in
        PAB|JAJ|PAB_V3)
            TARGET="$1"
            shift ;;
        --sdcard)
            STORAGE_DEV="mmcblk0p1"
            USE_INITRD=false
            shift ;;
        --usb)
            STORAGE_DEV="sda"
            shift ;;
        --encrypt)
            ENCRYPT=true
            shift ;;
        --disk-key)
            [ -n "$2" ] || { echo "ERROR: --disk-key needs a key file." >&2; exit 1; }
            ENCRYPT=true
            DISK_KEY="$2"
            shift 2 ;;
        --secure-boot|--uefi-secure-boot)
            [ -n "$2" ] || { echo "ERROR: $1 needs a key directory." >&2; exit 1; }
            [ -z "$SECURE_BOOT_MODE" ] || { echo "ERROR: give one of --secure-boot and --uefi-secure-boot." >&2; exit 1; }
            if [ "$1" = --secure-boot ]; then SECURE_BOOT_MODE=full; else SECURE_BOOT_MODE=uefi; fi
            SECURE_BOOT_KEYS="$2"
            shift 2 ;;
        *)
            echo "Unknown option: $1" >&2
            echo "$USAGE" >&2
            exit 1 ;;
    esac
done

if { [ "$ENCRYPT" = true ] || [ -n "$SECURE_BOOT_MODE" ]; } && [ "$STORAGE_DEV" != "nvme0n1p1" ]; then
    echo "ERROR: --encrypt and secure boot support the NVMe SSD only, not --sdcard or --usb." >&2
    exit 1
fi

if [ -z "$TARGET" ]; then
    if [ -t 0 ]; then
        echo "Please select the target to flash:"
        echo "1) PAB"
        echo "2) JAJ"
        echo "3) PAB_V3"
        read -p "Enter your choice (1-3): " choice
        case $choice in
            1) TARGET="PAB" ;;
            2) TARGET="JAJ" ;;
            3) TARGET="PAB_V3" ;;
            *) echo "Invalid choice. Exiting."; exit 1 ;;
        esac
    else
        echo "ERROR: target required (PAB | JAJ | PAB_V3) when running non-interactively." >&2
        echo "$USAGE" >&2
        exit 1
    fi
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/scripts/check_bsp.sh"

L4T_DIR="$SCRIPT_DIR/staging/$TARGET/Linux_for_Tegra"

# staging/ is root-owned (created by the build container), so the user can't write
# the log here. Flashing needs root anyway: prime sudo and tee through it. `sudo -v`
# asks for a password unless every sudoers entry is NOPASSWD, so skip it where sudo
# runs unprompted.
sudo -n true 2>/dev/null || sudo -v || { echo "ERROR: sudo is required to flash." >&2; exit 1; }
exec > >(sudo tee "$SCRIPT_DIR/staging/$TARGET/flash.log.txt") 2>&1

if [ ! -d "$L4T_DIR" ]; then
    echo "ERROR: staging/$TARGET/ not found." >&2
    echo "       Run ./build.sh $TARGET first." >&2
    exit 1
fi

require_bsp_staging "$SCRIPT_DIR/staging/$TARGET"

if [ ! -f "$L4T_DIR/kernel/Image" ]; then
    echo "ERROR: Kernel Image not found in staging/$TARGET/." >&2
    echo "       Run ./build.sh $TARGET first." >&2
    exit 1
fi

if [ -n "$SECURE_BOOT_MODE" ]; then
    source "$SCRIPT_DIR/scripts/secure_boot/secure_boot.sh"
    sb_check_host || exit 1
    sb_load "$SECURE_BOOT_MODE" "$SECURE_BOOT_KEYS" || exit 1
fi

DISK_KEY_FILE=""
if [ "$ENCRYPT" = true ]; then
    source "$SCRIPT_DIR/scripts/disk_encryption/disk_encryption.sh"
    disk_enc_check_host || exit 1
    if [ -n "$DISK_KEY" ]; then
        DISK_KEY_FILE="$(disk_enc_key_file "$DISK_KEY" "$TARGET")" || exit 1
    fi
fi

# ── Resolve product default device-tree overlay(s) to bake into the image ────
# Some products ship a default camera (e.g. PAB = quad IMX219). We hand its dtbo
# to tegraflash via ADDITIONAL_DTB_OVERLAY, which appends it to OVERLAY_DTB_FILE so
# it is merged into the base DTB *at flash time* — on top of whichever Orin Nano/NX
# SKU the flasher detects, so one image still covers every SKU and the camera is
# live on the first boot with no jetson-io step. The bootloader hands that merged
# DTB to the kernel; an extlinux OVERLAYS line would instead be applied to the
# symbol-stripped UEFI DTB and silently fail to resolve. jetson-io can still switch
# cameras later: it boots its own FDT'd entry off the clean /boot/dtb kernel DTB,
# which supersedes this with no duplicate-node collision. Each dtbo must have been
# built into kernel/dtb/ by build.sh; fail loud if not.
DEFAULT_OVERLAYS_FILE="$SCRIPT_DIR/products/$TARGET/default_overlays"
ADDITIONAL_DTB_OVERLAY=""
if [ -f "$DEFAULT_OVERLAYS_FILE" ]; then
    while IFS= read -r name; do
        name="${name%%#*}"
        name="$(echo "$name" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        [ -z "$name" ] && continue
        if [ ! -f "$L4T_DIR/kernel/dtb/$name" ]; then
            echo "ERROR: default overlay '$name' (from $DEFAULT_OVERLAYS_FILE) is not in" >&2
            echo "       staging/$TARGET/Linux_for_Tegra/kernel/dtb/ — rebuild with ./build.sh $TARGET" >&2
            echo "       (is it listed in products/$TARGET/overlay/dtbo.list?)." >&2
            exit 1
        fi
        ADDITIONAL_DTB_OVERLAY="${ADDITIONAL_DTB_OVERLAY:+$ADDITIONAL_DTB_OVERLAY,}$name"
    done < "$DEFAULT_OVERLAYS_FILE"
fi

GIT_COMMIT=$(git -C "$SCRIPT_DIR" rev-parse HEAD 2>/dev/null || echo "unknown")
GIT_DESCRIBE=$(git -C "$SCRIPT_DIR" describe --always --dirty --tags 2>/dev/null || echo "unknown")
GIT_BRANCH=$(git -C "$SCRIPT_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown")
echo "========================================="
echo "  ark_jetson_kernel"
echo "  Date:     $(date -Iseconds)"
echo "  Branch:   $GIT_BRANCH"
echo "  Commit:   $GIT_COMMIT"
echo "  Describe: $GIT_DESCRIBE"
echo "========================================="
echo "  Target:   $TARGET"
echo "  Storage:  $STORAGE_DEV"
echo "  Board:    $FLASH_TARGET"
if [ "$ENCRYPT" = true ]; then
    echo "  Encrypt:  rootfs, disk key ${DISK_KEY_FILE:-new, in $ARK_DISK_KEY_DIR/}"
fi
case "$SECURE_BOOT_MODE" in
    full) echo "  Secure:   boot chain signed and encrypted + UEFI Secure Boot, keys $SB_KEYS_DIR" ;;
    uefi) echo "  Secure:   UEFI Secure Boot, keys $SB_KEYS_DIR" ;;
esac
echo "========================================="

read -p "Flash $TARGET? (y/N): " confirm
if [ "$confirm" != "y" ] && [ "$confirm" != "Y" ]; then
    echo "Flash aborted."
    exit 0
fi

sudo -n true 2>/dev/null || sudo -v

echo "Waiting for device in recovery mode..."

while true; do
    for pid in 7323 7423 7523 7623; do
        if lsusb -d 0955:${pid} > /dev/null 2>&1; then
            break 2
        fi
    done
    sleep 1
done

# NetworkManager must not touch the flash-time USB NIC: host profiles matched on
# the gadget drivers (ark-jetson-usb) auto-activate on the initrd's rndis/ncm
# interface and tear down the flasher's NFS link mid-write. Mark those drivers
# unmanaged for the duration of the flash.
NM_FLASH_GUARD=/etc/NetworkManager/conf.d/99-ark-jetson-flash-guard.conf
if command -v nmcli > /dev/null 2>&1 && systemctl is-active --quiet NetworkManager 2>/dev/null; then
    printf '[keyfile]\nunmanaged-devices+=driver:rndis_host;driver:cdc_ncm\n' | \
        sudo tee "$NM_FLASH_GUARD" > /dev/null
    sudo nmcli general reload
    trap 'sudo rm -f "$NM_FLASH_GUARD"; sudo nmcli general reload' EXIT
fi

# ── Wait for the flashed image to finish its first boot ─────────────────────
# The image ships no SSH host keys: /etc/systemd/nvfb.sh generates them on the
# first boot, and nvfb.service is ordered Before=ssh.service, so an answering
# port 22 proves the board is past the window where losing power strands it. A
# key truncated by a power cut is skipped forever afterwards — openssh's
# create_key() guards on existence, not size — and sshd then never starts.
# The board serves 192.168.55.1 over the cable it was just flashed on.
# Keep in sync with the copy in packaging/flash_from_package.sh.

FIRST_BOOT_TIMEOUT="${ARK_FIRST_BOOT_TIMEOUT:-480}"
JETSON_USB_ADDRESS="192.168.55.1"

jetson_usb_interface() {
    # Match the device-mode gadget on USB vendor: its interface name and MAC are
    # per-board, the vendor id is not.
    local net device
    for net in /sys/class/net/*; do
        device="$(readlink -f "$net/device" 2>/dev/null)" || continue
        if [ "$(cat "$device/../idVendor" 2>/dev/null)" = "0955" ]; then
            echo "${net##*/}"
            return 0
        fi
    done
    return 1
}

wait_for_first_boot() {
    local start elapsed announced interface addresses
    start=$(date +%s)
    announced=0
    echo ""
    echo "Waiting for the Jetson to finish its first boot — leave it powered and connected."
    while :; do
        elapsed=$(( $(date +%s) - start ))
        [ "$elapsed" -lt "$FIRST_BOOT_TIMEOUT" ] || break
        interface="$(jetson_usb_interface || true)"
        if [ -n "$interface" ]; then
            # The gadget's DHCP pool is the single address .100; take it directly
            # rather than depend on a DHCP client running on this host NIC.
            sudo ip link set "$interface" up 2>/dev/null || true
            addresses="$(ip -4 -o addr show dev "$interface" 2>/dev/null || true)"
            case "$addresses" in
                *"inet 192.168.55."*) ;;
                *) sudo ip addr add 192.168.55.100/24 dev "$interface" 2>/dev/null || true ;;
            esac
            if timeout 2 bash -c "exec 3<>/dev/tcp/$JETSON_USB_ADDRESS/22" 2>/dev/null; then
                echo "First boot complete after ${elapsed}s — sshd is up on $JETSON_USB_ADDRESS. Safe to power off."
                return 0
            fi
        fi
        if [ $(( elapsed - announced )) -ge 30 ]; then
            announced="$elapsed"
            echo "  still booting (${elapsed}s)"
        fi
        sleep 5
    done
    echo "" >&2
    echo "ERROR: no sshd on $JETSON_USB_ADDRESS:22 within ${FIRST_BOOT_TIMEOUT}s — the first boot did not finish." >&2
    echo "       Keep it powered and cabled; check its console: systemctl status nvfb ssh" >&2
    echo "       Removing power now can leave a unit whose sshd never starts." >&2
    return 1
}

cd "$L4T_DIR"

if [ -n "$ADDITIONAL_DTB_OVERLAY" ]; then
    echo "Baking default device-tree overlay(s) into the image: $ADDITIONAL_DTB_OVERLAY"
fi

if [ "$ENCRYPT" = true ] && [ -z "$DISK_KEY_FILE" ]; then
    DISK_KEY_FILE="$(disk_enc_key_file "" "$TARGET")" || exit 1
    echo "Generated disk key $DISK_KEY_FILE"
fi

# dtbo basenames carry no spaces, so the unquoted ${var:+NAME=$var} prefix passes
# cleanly as a single sudo environment assignment (and expands to nothing when no
# product default is set). SB_FLASH_ARGS is empty unless secure boot is on, when
# sb_run fills it (and the encrypted flash's equivalent) before calling this.
flash_images() {
    if [ "$ENCRYPT" = true ]; then
        disk_enc_flash "$L4T_DIR" "$DISK_KEY_FILE" "$FLASH_TARGET" "$STORAGE_DEV" \
            bootloader/generic/cfg/flash_t234_qspi.xml "$ADDITIONAL_DTB_OVERLAY" "$TARGET"
    elif [ "$USE_INITRD" = true ]; then
        # l4t_initrd_flash reads ADDITIONAL_DTB_OVERLAY_OPT and forwards it to flash.sh.
        sudo ${ADDITIONAL_DTB_OVERLAY:+ADDITIONAL_DTB_OVERLAY_OPT=$ADDITIONAL_DTB_OVERLAY} \
            ./tools/kernel_flash/l4t_initrd_flash.sh "${SB_FLASH_ARGS[@]}" \
            --external-device "$STORAGE_DEV" \
            -p "-c ./bootloader/generic/cfg/flash_t234_qspi.xml" \
            -c ./tools/kernel_flash/flash_l4t_t234_nvme.xml \
            --showlogs --network usb0 \
            "$FLASH_TARGET" "$STORAGE_DEV"
    else
        # Classic flash.sh reads ADDITIONAL_DTB_OVERLAY directly.
        sudo ${ADDITIONAL_DTB_OVERLAY:+ADDITIONAL_DTB_OVERLAY=$ADDITIONAL_DTB_OVERLAY} \
            ./flash.sh "$FLASH_TARGET" "$STORAGE_DEV"
    fi
}

if [ -n "$SECURE_BOOT_MODE" ]; then
    sb_run "$L4T_DIR" flash_images
else
    flash_images
fi
flash_status=$?

if [ "$flash_status" -ne 0 ]; then
    echo "ERROR: flashing failed (exit $flash_status)." >&2
    exit "$flash_status"
fi

wait_for_first_boot || exit 1
