# The camera userspace set that versions.env's NV_CAMERA_STACK_VERSION names. setup.sh downloads it with the
# BSP and provision_base.sh installs it. gstreamer ships from NVIDIA's `common` pool, the other three from the
# SoC pool.
NV_CAMERA_PKGS=(nvidia-l4t-gstreamer nvidia-l4t-camera nvidia-l4t-multimedia nvidia-l4t-multimedia-utils)
nv_camera_deb() { echo "${1}_${NV_CAMERA_STACK_VERSION}_arm64.deb"; }
nv_camera_url() {
    local pool="t234"
    [ "$1" = "nvidia-l4t-gstreamer" ] && pool="common"
    echo "https://repo.download.nvidia.com/jetson/${pool}/pool/main/n/${1}/$(nv_camera_deb "$1")"
}
