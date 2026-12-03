# JetPack 7 demos

Each folder here gets one thing that people move to JetPack 7 for working on an ARK Jetson carrier, with a README that walks you through it. None of it is in the flashed image: clone this repository on the Jetson and run the demo you want.

```
git clone --depth 1 https://github.com/ARK-Electronics/ark_jetson_kernel.git
cd ark_jetson_kernel/demos
```

| Demo | What you get |
|---|---|
| [python](python/README.md) | A virtualenv with PyTorch on the GPU, OpenCV reading the CSI camera, and MAVSDK. |
| [containers](containers/README.md) | NVIDIA's PyTorch container running on the GPU with Docker. |
| [object-detection](object-detection/README.md) | YOLO on TensorRT detecting objects in the camera's video, streamed with the boxes drawn on over RTSP. |
| [ros2-px4](ros2-px4/README.md) | ROS 2 Jazzy talking to PX4 over uXRCE-DDS, an offboard flight, and the camera as a ROS topic. |
| [local-llm](local-llm/README.md) | A vision-language model on the GPU with llama.cpp, describing what the camera sees. |
| [px4-sih](px4-sih/README.md) | PX4's simulator on the Jetson, a vehicle for the ROS 2 and MAVSDK demos when no flight controller is connected. |

## Before you start

Most demos install packages, so the Jetson needs internet. Without a network of its own, share your PC's connection over USB as [docs/share_wifi.md](../docs/share_wifi.md) describes.

ARK's image has the CUDA driver but not the CUDA toolkit, TensorRT or Docker. Install them once with NVIDIA's metapackage, which downloads about 5 GB:

```
sudo apt update
sudo apt install nvidia-jetpack
```

## Orin Nano or Orin NX

<!-- filled in from the bench results -->

## Where these were tested

<!-- filled in from the bench results -->
