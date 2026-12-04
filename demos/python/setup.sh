#!/bin/bash
# A Python virtualenv with PyTorch on the GPU and MAVSDK. It also sees Ubuntu's OpenCV and GStreamer bindings,
# which are the ones built with GStreamer, so the CSI camera works from OpenCV.
#   ./setup.sh                                   # creates ~/venvs/jetson
#   VENV=~/myenv ./setup.sh
set -euo pipefail
VENV=${VENV:-$HOME/venvs/jetson}
# PyTorch's own CUDA 13.2 wheels for 64-bit Arm. They match JetPack 7.2's CUDA 13.2.
TORCH_INDEX=${TORCH_INDEX:-https://download.pytorch.org/whl/cu132}
HERE=$(cd "$(dirname "$0")" && pwd)

sudo apt-get update
sudo apt-get install -y python3-venv python3-pip python3-opencv python3-gi gir1.2-gstreamer-1.0
python3 -m venv --system-site-packages "$VENV"
"$VENV/bin/pip" install --upgrade pip
# Ubuntu's OpenCV is built against numpy 1.x, so numpy 2 in the venv would break `import cv2`.
"$VENV/bin/pip" install -c "$HERE/constraints.txt" torch torchvision --index-url "$TORCH_INDEX"
"$VENV/bin/pip" install -c "$HERE/constraints.txt" mavsdk
echo
echo "Done. Activate it with: source $VENV/bin/activate"
