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

ARK's image has the CUDA driver but not the CUDA toolkit, TensorRT or Docker. Install them once with NVIDIA's metapackage before any demo, which downloads about 5 GB:

```
sudo apt update
sudo apt install nvidia-jetpack
```

Camera video to a ground station needs no demo: ARK-OS streams CAM0 over RTSP at `rtsp://<jetson address>:5600/camera1` and over WebRTC on the ARK UI's Video page.

## Orin Nano or Orin NX

Every demo except the PX4 simulator ran on an Orin Nano 4GB as well, so pick the module by how much you run at once. MAVSDK and the link to PX4 were only tried on the NX, which had the flight controller and the simulator.

- **Video encoding.** The Orin NX encodes H.264 in hardware and the Orin Nano does it on the CPU. A Nano kept up with 1080p at 30 fps here, and streamed the detection demo's 720p at 29 fps, but the encoder then competes with your own code for the CPU.
- **GPU.** The NX 16GB did 7.7 TFLOPS of FP16 matrix maths against the Nano 4GB's 3.2. Small detection models run at camera rate on both, so larger models and several cameras at once are where the NX pulls ahead.
- **Memory.** A 4 GB module has about 1.4 GB free beside ARK-OS. That holds YOLO and a 500M-parameter vision-language model, but not Qwen3-VL 2B or larger.

For video, vision and AI running together, use an Orin NX.

## Where these were tested

On image 7.2.1.1 in December 2026, on an ARK Jetson PAB Carrier with an Orin NX 16GB and on an ARK Just A Jetson with an Orin Nano 4GB:

| Demo | Orin NX 16GB | Orin Nano 4GB |
|---|---|---|
| python | PyTorch 2.15 at 7.7 TFLOPS FP16. OpenCV read CAM0 at 29 fps. MAVSDK 4.3 read telemetry from PX4 SIH. | PyTorch at 3.2 TFLOPS FP16. OpenCV read CAM0 at 29 fps. |
| containers | `nvcr.io/nvidia/pytorch:26.11-py3` at 7.6 TFLOPS FP16. A JetPack 6 container, `dustynv/l4t-pytorch:r36.4.0`, failed CUDA init with error 801. | `nvcr.io/nvidia/pytorch:26.11-py3` at 3.3 TFLOPS FP16, once Docker was restarted as the containers README says. |
| object-detection | yolo11n at 30 fps and 10 ms per inference on 1280x720, streamed with the hardware encoder and received at 29 fps. | yolo11n at 30 fps and 10 ms per inference, streamed with x264 and received at 29 fps. |
| ros2-px4 | 65 PX4 topics from the PAB's flight controller over TELEM2. An offboard takeoff, hover and landing in PX4 SIH. CAM0 published at 26 fps raw and 30 fps as JPEG. | `px4_msgs` built in 19 minutes. CAM0 published at 25 fps raw and 30 fps as JPEG. |
| local-llm | Qwen3-VL 4B described a CAM0 picture in about 4 s, generating 20 tokens/s. | SmolVLM2 500M described CAM0 in 1.6 s at 67 tokens/s. Qwen3-VL 2B didn't fit. |
| px4-sih | PX4 v1.18.0 built and flew on the Jetson. | Not tried. |
