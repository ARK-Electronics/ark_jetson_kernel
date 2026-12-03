#!/bin/bash
# Build llama.cpp with CUDA for the Orin's GPU (compute capability 8.7).
#   ./setup.sh                    # builds the pinned release into ~/llama.cpp
#   LLAMA_REF=master ./setup.sh
set -euo pipefail
LLAMA_DIR=${LLAMA_DIR:-$HOME/llama.cpp}
LLAMA_REF=${LLAMA_REF:-v1.1.0}

[ -x /usr/local/cuda/bin/nvcc ] || { echo "nvcc is missing: install the CUDA toolkit with 'sudo apt install nvidia-jetpack' first"; exit 1; }
sudo apt-get update
sudo apt-get install -y cmake build-essential git libssl-dev
if [ ! -d "$LLAMA_DIR" ]; then
    git clone --depth 1 -b "$LLAMA_REF" https://github.com/ggml-org/llama.cpp.git "$LLAMA_DIR"
fi
export PATH=/usr/local/cuda/bin:$PATH
cmake -S "$LLAMA_DIR" -B "$LLAMA_DIR/build" -DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=87
cmake --build "$LLAMA_DIR/build" -j"$(nproc)" --target llama-server llama-mtmd-cli llama-bench
echo
echo "Done: $LLAMA_DIR/build/bin/llama-server"
