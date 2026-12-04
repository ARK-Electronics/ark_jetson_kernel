#!/bin/bash
# A virtualenv with Ultralytics and PyTorch on the GPU, and a YOLO model exported to a TensorRT FP16 engine.
#   ./setup.sh                    # yolo11n, into ~/venvs/yolo
#   MODEL=yolo11s ./setup.sh      # a larger model: slower, finds more
set -euo pipefail
VENV=${VENV:-$HOME/venvs/yolo}
MODEL=${MODEL:-yolo11n}
TORCH_INDEX=${TORCH_INDEX:-https://download.pytorch.org/whl/cu132}
HERE=$(cd "$(dirname "$0")" && pwd)

sudo apt-get update
sudo apt-get install -y python3-venv python3-gi gir1.2-gstreamer-1.0 gir1.2-gst-rtsp-server-1.0 gstreamer1.0-plugins-ugly
# --system-site-packages lets the venv import Ubuntu's GStreamer bindings, which pip cannot install.
python3 -m venv --system-site-packages "$VENV"
"$VENV/bin/pip" install --upgrade pip
"$VENV/bin/pip" install torch torchvision --index-url "$TORCH_INDEX"
# Ultralytics exports with TensorRT 10 and refuses JetPack 7.2's TensorRT 11, so the venv gets NVIDIA's TensorRT 10
# wheel. Ultralytics' numpy 2 also needs a SciPy built for it, not Ubuntu's.
"$VENV/bin/pip" install ultralytics onnx onnxslim scipy "tensorrt-cu13>=10.15,<11"
cd "$HERE"
"$VENV/bin/yolo" export model="$MODEL.pt" format=engine quantize=16 imgsz=640 device=0
echo
echo "Done. Run: $VENV/bin/python detect.py --model $MODEL.engine"
