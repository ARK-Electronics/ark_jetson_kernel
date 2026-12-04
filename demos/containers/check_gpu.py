#!/usr/bin/env python3
"""Check that PyTorch sees the Orin's GPU, and time a matrix multiply on it against the CPU."""
import time

import torch


def seconds_per_matmul(device: str, dtype: torch.dtype, size: int, repeats: int) -> float:
    a = torch.randn(size, size, device=device, dtype=dtype)
    b = torch.randn(size, size, device=device, dtype=dtype)
    a @ b  # the first call pays for kernel selection
    if device == "cuda":
        torch.cuda.synchronize()
    start = time.perf_counter()
    for _ in range(repeats):
        a @ b
    if device == "cuda":
        torch.cuda.synchronize()
    return (time.perf_counter() - start) / repeats


print(f"torch {torch.__version__}, built for CUDA {torch.version.cuda}")
if not torch.cuda.is_available():
    raise SystemExit("CUDA is not available to PyTorch: check that this torch build is a CUDA one (+cu132)")
properties = torch.cuda.get_device_properties(0)
print(f"GPU: {properties.name}, compute capability {properties.major}.{properties.minor}, {properties.multi_processor_count} SMs, {properties.total_memory / 2**30:.1f} GiB shared with the CPU")
size = 2048
flops = 2 * size**3
gpu = seconds_per_matmul("cuda", torch.float16, size, 50)
cpu = seconds_per_matmul("cpu", torch.float32, size, 3)
print(f"{size}x{size} matmul: GPU FP16 {gpu * 1000:.1f} ms ({flops / gpu / 1e12:.2f} TFLOPS), CPU FP32 {cpu * 1000:.0f} ms ({flops / cpu / 1e9:.0f} GFLOPS)")
