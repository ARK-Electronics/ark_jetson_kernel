#!/bin/bash
# Build PX4's software-in-the-loop target on the Jetson and fly its SIH quadcopter headless, so the ROS 2 and
# MAVSDK demos have a vehicle to talk to without a flight controller.
#   ./run.sh                     # PX4 v1.18.0; the first run installs PX4's build tools and builds it
#   PX4_VERSION=v1.16.2 ./run.sh
set -euo pipefail
PX4_VERSION=${PX4_VERSION:-v1.18.0}
PX4_DIR=${PX4_DIR:-$HOME/PX4-Autopilot}

if [ ! -d "$PX4_DIR" ]; then
    git clone --depth 1 -b "$PX4_VERSION" --recursive --shallow-submodules https://github.com/PX4/PX4-Autopilot.git "$PX4_DIR"
fi
if [ ! -x "$PX4_DIR/build/px4_sitl_default/bin/px4" ]; then
    bash "$PX4_DIR/Tools/setup/ubuntu.sh" --no-nuttx --no-sim-tools
    make -C "$PX4_DIR" px4_sitl_default
fi
# The same launch as `make px4_sitl sihsim_quadx`: SIH is PX4's built-in physics, so nothing else runs.
# Extra arguments go to px4, for example -d to run without the interactive console.
cd "$PX4_DIR/build/px4_sitl_default/rootfs"
exec env PX4_SIM_MODEL=sihsim_quadx PX4_SIMULATOR=sihsim ../bin/px4 "$@"
