#!/bin/bash
# Install ROS 2 Jazzy from packages.ros.org and build px4_msgs into a colcon workspace.
#   ./setup.sh            # px4_msgs for PX4 v1.18
#   PX4_MSGS_BRANCH=release/1.16 ./setup.sh
set -euo pipefail
PX4_MSGS_BRANCH=${PX4_MSGS_BRANCH:-release/1.18}
WORKSPACE=${WORKSPACE:-$HOME/ros2_ws}

if ! dpkg -s ros2-apt-source > /dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y curl software-properties-common
    sudo add-apt-repository -y universe
    version=$(curl -fsSL https://api.github.com/repos/ros-infrastructure/ros-apt-source/releases/latest | grep -F '"tag_name"' | cut -d'"' -f4)
    codename=$(. /etc/os-release && echo "$VERSION_CODENAME")
    curl -fsSL -o /tmp/ros2-apt-source.deb "https://github.com/ros-infrastructure/ros-apt-source/releases/download/${version}/ros2-apt-source_${version}.${codename}_all.deb"
    sudo apt-get install -y /tmp/ros2-apt-source.deb
fi
sudo apt-get update
# python3-gi and the GStreamer typelib are for camera_publisher.py.
sudo apt-get install -y ros-jazzy-ros-base ros-dev-tools python3-gi gir1.2-gstreamer-1.0 python3-numpy

mkdir -p "$WORKSPACE/src"
if [ ! -d "$WORKSPACE/src/px4_msgs" ]; then
    git clone --depth 1 -b "$PX4_MSGS_BRANCH" https://github.com/PX4/px4_msgs.git "$WORKSPACE/src/px4_msgs"
fi
# On a 4 GB module a parallel build of px4_msgs can run out of memory. Two jobs built it in 19 minutes on an Orin Nano.
if [ "$(awk '/MemTotal/ {print int($2 / 1048576 + 0.5)}' /proc/meminfo)" -le 4 ]; then export MAKEFLAGS=-j2; fi
set +u  # ROS's setup scripts read unset variables
source /opt/ros/jazzy/setup.bash
cd "$WORKSPACE"
colcon build --symlink-install
echo
echo "Done. In each new shell: source $WORKSPACE/install/setup.bash"
