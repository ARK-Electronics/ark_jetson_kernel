# Python on the GPU, with the camera and MAVSDK

This demo sets up a Python environment for a companion computer: PyTorch running on the Orin's GPU, OpenCV reading a CSI camera, and MAVSDK talking to the flight controller. Three scripts check each part.

Ubuntu 24.04 refuses `pip install` outside a virtualenv, so everything goes into one at `~/venvs/jetson`. The venv also sees Ubuntu's own OpenCV, because the OpenCV wheels on PyPI are built without GStreamer and cannot open a CSI camera.

## Install

You need internet on the Jetson. Then run:

```
./setup.sh
source ~/venvs/jetson/bin/activate
```

PyTorch comes from PyTorch's CUDA 13.2 wheels for 64-bit Arm, which match JetPack 7.2. NVIDIA's older Jetson wheels, from JetPack 6, are built for CUDA 12 and don't load on JetPack 7.

## Check the GPU

`check_gpu.py` prints what PyTorch sees and times a 2048x2048 matrix multiply on the GPU and on the CPU:

```
python check_gpu.py
```

## Read the camera from OpenCV

`camera_opencv.py` opens CAM0 through Argus with a GStreamer pipeline, copies each frame to the GPU as a PyTorch tensor, and saves the last frame as `frame.jpg`. ARK-OS's `rtsp-server` holds the camera while someone is watching its stream, so stop it first:

```
sudo systemctl stop rtsp-server
python camera_opencv.py --sensor 0
```

Use `--sensor 1` for CAM1. The pipeline in the script is the part to copy into your own code.

## Talk to the flight controller

`mavsdk_telemetry.py` connects with MAVSDK and prints the flight mode, battery and position for 20 seconds. It uses MAVSDK 4's Python API, which calls the MAVSDK library directly. Scripts written for MAVSDK-Python 3 and earlier fail with `System is not constructed directly`: port them, or install `mavsdk<4` to keep the old API. ARK-OS's `mavlink-router` forwards the flight controller's MAVLink to UDP port 14569 on the Jetson for programs like this one, so the default works on any ARK carrier with the flight controller connected:

```
python mavsdk_telemetry.py
```

For PX4's simulator on the Jetson, from [../px4-sih](../px4-sih/README.md), use `--url udpin://0.0.0.0:14540`.
