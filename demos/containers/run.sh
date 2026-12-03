#!/bin/bash
# Run NVIDIA's PyTorch container on the Orin's GPU and check it from inside with check_gpu.py.
#   ./run.sh                                  # nvcr.io/nvidia/pytorch:26.11-py3
#   IMAGE=nvcr.io/nvidia/pytorch:26.06-py3 ./run.sh
set -euo pipefail
IMAGE=${IMAGE:-nvcr.io/nvidia/pytorch:26.11-py3}
HERE=$(cd "$(dirname "$0")" && pwd)
docker image inspect "$IMAGE" > /dev/null 2>&1 || docker pull "$IMAGE"
# --runtime nvidia mounts the GPU and the host's CUDA driver into the container.
exec docker run --rm --runtime nvidia --ipc host -v "$HERE:/demo:ro" "$IMAGE" python /demo/check_gpu.py
