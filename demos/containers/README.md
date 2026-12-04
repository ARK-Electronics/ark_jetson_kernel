# GPU containers with Docker

JetPack 7 runs NVIDIA's standard 64-bit Arm containers, the same ones built for Arm servers, so you can pull PyTorch, TensorRT or Triton from NGC and run them on the Orin's GPU. This demo runs NVIDIA's PyTorch container and checks the GPU from inside it.

Containers built for JetPack 6, the `l4t-*` images and the `dustynv/*:r36*` ones, are built for CUDA 12 and L4T 36, and they don't work on JetPack 7. Use NGC's regular tags instead.

## Install Docker

`nvidia-jetpack` installs Docker and NVIDIA's container toolkit in the background after apt finishes:

```
sudo apt update
sudo apt install nvidia-jetpack
```

The background install, `nv-install-docker.service`, retries until apt releases its lock, so Docker can take several minutes to appear. Wait until `systemctl is-active docker` prints `active` before you reboot. Then restart Docker once so that it picks up the NVIDIA runtime, and add yourself to the `docker` group so you can run it without sudo:

```
sudo systemctl restart docker
sudo usermod -aG docker $USER
```

Log out and back in for the group to apply.

## Run it

`run.sh` pulls `nvcr.io/nvidia/pytorch:26.11-py3` and runs `check_gpu.py` inside it with the GPU passed through. The image takes 39 GB of disk, so check `df -h /` first:

```
./run.sh
```

The container prints `CUDA Forward Compatibility mode ENABLED`: NGC images carry a newer CUDA than JetPack 7.2's 13.2 driver, and NVIDIA's compatibility libraries inside the image bridge the two. To try another release, set `IMAGE`, for example `IMAGE=nvcr.io/nvidia/pytorch:26.06-py3 ./run.sh`.

In your own `docker run`, `--runtime nvidia` is what gives the container the GPU. `--device nvidia.com/gpu=all` does the same through CDI, which is how Docker Compose and Kubernetes ask for it.
