#!/bin/bash
# Serve a vision-language model on the GPU with llama-server's OpenAI-compatible API on port 8080.
#   ./serve.sh                                         # Qwen3-VL 4B on 8 GB and 16 GB modules, SmolVLM2 500M on 4 GB
#   MODEL=Qwen/Qwen3-VL-2B-Instruct-GGUF:Q4_K_M ./serve.sh
set -euo pipefail
LLAMA_DIR=${LLAMA_DIR:-$HOME/llama.cpp}
memory_gb=$(awk '/MemTotal/ {print int($2 / 1048576 + 0.5)}' /proc/meminfo)
if [ -z "${MODEL:-}" ]; then
    # A 4 GB Orin Nano has about 1.4 GB free even with the desktop stopped, and Qwen3-VL 2B's 1 GB of weights
    # doesn't get a GPU allocation there. SmolVLM2 500M does.
    if [ "$memory_gb" -le 4 ]; then MODEL=ggml-org/SmolVLM2-500M-Video-Instruct-GGUF:Q8_0; else MODEL=Qwen/Qwen3-VL-4B-Instruct-GGUF:Q4_K_M; fi
fi
echo "Serving $MODEL on a ${memory_gb} GB module"
# -hf downloads the model and its vision projector from Hugging Face on the first run, into ~/.cache/llama.cpp.
# A fixed context and no prompt cache keep llama.cpp's allocations small and steady, which avoids the NvMap
# allocation failures seen on Orin with JetPack 7.2.
exec "$LLAMA_DIR/build/bin/llama-server" -hf "$MODEL" --host 0.0.0.0 --port 8080 -ngl 99 --ctx-size 4096 --cache-ram 0 "$@"
