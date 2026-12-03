# Object detection with YOLO and TensorRT

This demo runs Ultralytics YOLO on a CSI camera's video, with the model compiled by TensorRT for the Orin's GPU, and streams the video with the detections drawn on it over RTSP. You watch it from a ground station or laptop like any other camera stream.

Ultralytics YOLO is licensed under the AGPL-3.0. Shipping it in a product needs a licence from Ultralytics, so treat this as a baseline to measure against.

## Install

You need internet on the Jetson and `nvidia-jetpack` installed, as [the demos' README](../README.md) describes. Then run:

```
./setup.sh
```

It creates a virtualenv at `~/venvs/yolo` with PyTorch and Ultralytics, downloads `yolo11n.pt` and exports it to `yolo11n.engine`, a TensorRT FP16 engine built on this Jetson. The export takes about 8 minutes on an Orin NX. An engine only runs on the TensorRT version and GPU it was built on, so run the export again after a JetPack upgrade or on another module.

Ultralytics supports TensorRT 10 and not the TensorRT 11 that `nvidia-jetpack` installs, so the venv gets NVIDIA's TensorRT 10 wheel from PyPI. JetPack's TensorRT 11 stays installed for everything outside the venv.

## Run it

ARK-OS's `rtsp-server` holds the camera while someone watches its stream, so stop it first:

```
sudo systemctl stop rtsp-server
~/venvs/yolo/bin/python detect.py --model yolo11n.engine --sensor 0
```

Open `rtsp://<jetson address>:8600/detect` in QGroundControl, VLC or `ffplay`. On the Jetson, the script prints the frame rate and the time per inference every five seconds.

On an Orin NX the stream is encoded by the hardware encoder. The Orin Nano has none, so the script falls back to x264 on the CPU, which costs frame rate. `--width 640 --height 480` lightens both the encoder and the model's input.

## Other models

`MODEL=yolo11s ./setup.sh` exports a larger model that finds more objects and runs slower. Any Ultralytics detection model works, including your own trained weights: export it with `yolo export model=best.pt format=engine half=True` and pass the engine to `--model`.
