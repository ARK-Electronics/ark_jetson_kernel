#!/bin/bash
#
# The base layer every ARK image gets, --no-provision included: the camera userspace set, the Argus ISP
# overrides, the apt holds on the boot chain ARK builds, and the clock and password date that keep autologin
# working. Needs no network: setup.sh downloads the camera debs with the BSP.
# Env: ROOTFS_DIR (the staged rootfs, with /proc, /sys and /dev bind-mounted), TARGET, DOWNLOADS_DIR.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=versions.env
source "$SCRIPT_DIR/versions.env"
# shellcheck source=scripts/camera_stack.sh
source "$SCRIPT_DIR/scripts/camera_stack.sh"
DOWNLOADS_DIR="${DOWNLOADS_DIR:-$SCRIPT_DIR/downloads}"

for pkg in "${NV_CAMERA_PKGS[@]}"; do
    [ -f "$DOWNLOADS_DIR/$(nv_camera_deb "$pkg")" ] || {
        echo "ERROR: $(nv_camera_deb "$pkg") is not in $DOWNLOADS_DIR. Run ./setup.sh." >&2; exit 1; }
done

### Camera userspace
# apply_binaries installs the BSP's camera and multimedia debs but not nvidia-l4t-gstreamer, which carries
# nvarguscamerasrc. When NV_CAMERA_STACK_VERSION is the BSP's own stamp, the set goes in as NVIDIA ships it.
# Otherwise it is pinned below the BSP (see versions.env and docs/argus_relaunch_regression.md): the pinned
# debs' deps assume their own release, so each is repacked with the out-of-set bounds relaxed (nvidia-l4t-core
# upper cap, exact-stamp cuda and nvsci) and the in-set exact deps retargeted to NV_CAMERA_PIN_VERSION. That
# is a clean apt install instead of dpkg --force-depends, so on-device apt stays consistent, and the set is
# held so an on-device upgrade cannot bring the regressed stamp back.
#
# The restamp also keeps `apt install nvidia-jetpack` working: the metapackage demands nvidia-l4t-gstreamer
# (>> 36.5-0) (<< 36.6-0), which a truthful 36.4.4 stamp never satisfies. Nothing else in that dependency tree
# constrains the set more tightly than (>> 36.0, << 37.0).
relax_l4t_deps() {
    local in="$1" out="$2" work
    work=$(mktemp -d)
    dpkg-deb -R "$in" "$work"
    sed -i \
        -e "s/nvidia-l4t-core (<< [0-9.]*-0)/nvidia-l4t-core (<< 37.0-0)/" \
        -e "s/nvidia-l4t-cuda (= [^)]*)/nvidia-l4t-cuda/" \
        -e "s/nvidia-l4t-nvsci (= [^)]*)/nvidia-l4t-nvsci/" \
        -e "s/(= ${NV_CAMERA_STACK_VERSION})/(= ${NV_CAMERA_PIN_VERSION})/g" \
        -e "s/^Version: .*/Version: ${NV_CAMERA_PIN_VERSION}/" \
        "$work/DEBIAN/control"
    dpkg-deb -b --root-owner-group "$work" "$out" >/dev/null
    rm -rf "$work"
}
BSP_CAMERA_VERSION=$(sudo chroot "$ROOTFS_DIR" dpkg-query -W -f='${Version}' nvidia-l4t-camera)
CAMERA_DEBS=()
if [ "$BSP_CAMERA_VERSION" = "$NV_CAMERA_STACK_VERSION" ]; then
    echo "Installing the BSP's camera userspace set (${NV_CAMERA_STACK_VERSION})..."
    CAMERA_VERSION="$NV_CAMERA_STACK_VERSION"
    for pkg in "${NV_CAMERA_PKGS[@]}"; do
        sudo cp "$DOWNLOADS_DIR/$(nv_camera_deb "$pkg")" "$ROOTFS_DIR/tmp/"
        CAMERA_DEBS+=("/tmp/$(nv_camera_deb "$pkg")")
    done
else
    echo "Installing the pinned camera userspace set (${NV_CAMERA_STACK_VERSION} as ${NV_CAMERA_PIN_VERSION}, BSP ${BSP_CAMERA_VERSION})..."
    CAMERA_VERSION="$NV_CAMERA_PIN_VERSION"
    for pkg in "${NV_CAMERA_PKGS[@]}"; do
        deb=$(nv_camera_deb "$pkg")
        relax_l4t_deps "$DOWNLOADS_DIR/$deb" "/tmp/ark1_$deb"
        sudo mv "/tmp/ark1_$deb" "$ROOTFS_DIR/tmp/ark1_$deb"
        CAMERA_DEBS+=("/tmp/ark1_$deb")
    done
fi
# One transaction: the set inter-depends by exact version.
sudo chroot "$ROOTFS_DIR" apt-get install -y --allow-downgrades --allow-change-held-packages "${CAMERA_DEBS[@]}"
for pkg in "${NV_CAMERA_PKGS[@]}"; do
    v=$(sudo chroot "$ROOTFS_DIR" dpkg-query -W -f='${Version}' "$pkg")
    [ "$v" = "$CAMERA_VERSION" ] || { echo "ERROR: $pkg is '$v', expected $CAMERA_VERSION." >&2; exit 1; }
done
for deb in "${CAMERA_DEBS[@]}"; do sudo rm -f "$ROOTFS_DIR$deb"; done
# Check that the plugin loads and registers nvarguscamerasrc: the file alone misses unresolvable libraries.
# Inspect the plugin file, not the element, since instantiating it dials nvargus-daemon and EGL. The registry
# cache goes to /tmp so scan state does not ship in the image.
sudo chroot "$ROOTFS_DIR" env GST_REGISTRY=/tmp/provision-gst-registry.bin \
    gst-inspect-1.0 /usr/lib/aarch64-linux-gnu/gstreamer-1.0/libgstnvarguscamerasrc.so \
    | grep -qw nvarguscamerasrc \
    || { echo "ERROR: nvarguscamerasrc missing or failed to load after installing the camera stack." >&2; exit 1; }
sudo rm -f "$ROOTFS_DIR/tmp/provision-gst-registry.bin"

### Argus ISP overrides
# Argus loads <badge>.isp only for the camera module of that badge, and wants the file root-owned, mode 664.
for isp in "$SCRIPT_DIR"/camera_isp/*.isp; do
    [ -e "$isp" ] || { echo "ERROR: no ISP overrides in $SCRIPT_DIR/camera_isp." >&2; exit 1; }
    sudo install -D -m 664 -o root -g root "$isp" "$ROOTFS_DIR/var/nvidia/nvcam/settings/$(basename "$isp")"
done

### Hold the boot chain ARK builds
# /boot/Image and /boot/*.dtb* are ordinary package files owned by nvidia-l4t-kernel and nvidia-l4t-kernel-dtbs,
# not conffiles, and the image ships NVIDIA's apt source live, so one `apt upgrade` swaps the ARK defconfig and
# DTBs for stock. The DTB half is the silent one: the board keeps running the ARK tree from the kernel-dtb
# partition, so only jetson-io notices, dying on the resulting model mismatch. nvidia-l4t-bootloader is in the
# set because its postinst rewrites the QSPI that carries the MB1 BCT pinmux. The kernel packages hold as one
# group, since vermagic ties the OOT modules to the kernel and a partial upgrade is worse than either. The
# initrd carries the kernel's NVMe and PCIe modules, so it holds with them.
NV_BOOT_CHAIN_PKGS=(
    nvidia-l4t-kernel
    nvidia-l4t-kernel-dtbs
    nvidia-l4t-kernel-headers
    nvidia-l4t-kernel-oot-headers
    nvidia-l4t-kernel-oot-modules
    nvidia-l4t-display-kernel
    nvidia-l4t-initrd
    nvidia-l4t-bootloader
)
HOLD=("${NV_BOOT_CHAIN_PKGS[@]}")
[ "$CAMERA_VERSION" = "$NV_CAMERA_PIN_VERSION" ] && HOLD+=("${NV_CAMERA_PKGS[@]}")
echo "Holding ${HOLD[*]} against NVIDIA's apt repo..."
sudo chroot "$ROOTFS_DIR" apt-mark hold "${HOLD[@]}"
# apt-mark hold does nothing to a package that is not installed, so check the result, not the command.
held=$(sudo chroot "$ROOTFS_DIR" apt-mark showhold)
for pkg in "${HOLD[@]}"; do
    printf '%s\n' "$held" | grep -qx "$pkg" || { echo "ERROR: $pkg is not held; an apt upgrade would replace it." >&2; exit 1; }
done

### Clock and password date
# Set the boot clock to build time: an RTC-less fixture with no NTP otherwise boots at a stale epoch, and a
# clock behind the jetson password date breaks gdm-autologin (no X on :0).
sudo mkdir -p "$ROOTFS_DIR/var/lib/systemd/timesync"
sudo touch "$ROOTFS_DIR/var/lib/systemd/timesync/clock"
sudo chroot "$ROOTFS_DIR" chown systemd-timesync:systemd-timesync /var/lib/systemd/timesync/clock
# Pin the password date to the past so clock skew cannot trip autologin either way.
sudo chroot "$ROOTFS_DIR" chage -d 2020-01-01 jetson

echo "Base layer complete."
