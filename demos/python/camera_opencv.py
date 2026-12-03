#!/usr/bin/env python3
"""Read a CSI camera from OpenCV through Argus and GStreamer, and hand each frame to the GPU with PyTorch.

    camera_opencv.py [--sensor 0] [--width 1280] [--height 720] [--frames 150] [--save frame.jpg]
"""
import argparse
import time

import cv2
import torch

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("--sensor", type=int, default=0, help="Argus sensor id: 0 is CAM0")
parser.add_argument("--width", type=int, default=1280)
parser.add_argument("--height", type=int, default=720)
parser.add_argument("--fps", type=int, default=30)
parser.add_argument("--frames", type=int, default=150)
parser.add_argument("--save", default="frame.jpg", help="where to write the last frame")
arguments = parser.parse_args()

# nvarguscamerasrc runs the ISP in hardware; nvvidconv copies the frame out of NVMM memory as BGRx, and
# videoconvert drops the x for OpenCV's BGR.
pipeline = (
    f"nvarguscamerasrc sensor-id={arguments.sensor} ! "
    f"video/x-raw(memory:NVMM),width={arguments.width},height={arguments.height},framerate={arguments.fps}/1 ! "
    "nvvidconv ! video/x-raw,format=BGRx ! videoconvert ! video/x-raw,format=BGR ! appsink drop=true max-buffers=2"
)
capture = cv2.VideoCapture(pipeline, cv2.CAP_GSTREAMER)
if not capture.isOpened():
    raise SystemExit("the camera did not open: is OpenCV Ubuntu's (with GStreamer), and is the camera free? (sudo systemctl stop rtsp-server)")

use_gpu = torch.cuda.is_available()
frames, brightness, frame = 0, 0.0, None
start = time.perf_counter()
while frames < arguments.frames:
    ok, frame = capture.read()
    if not ok:
        raise SystemExit(f"the camera stopped after {frames} frames")
    # A stand-in for real processing: the frame goes to the GPU as a tensor and comes back as a number.
    tensor = torch.from_numpy(frame)
    if use_gpu:
        tensor = tensor.cuda(non_blocking=True)
    brightness = tensor.float().mean().item()
    frames += 1
elapsed = time.perf_counter() - start
capture.release()
cv2.imwrite(arguments.save, frame)
print(f"{frames} frames of {arguments.width}x{arguments.height} in {elapsed:.1f} s: {frames / elapsed:.1f} frames/s, "
      f"processed on the {'GPU' if use_gpu else 'CPU'}, mean brightness {brightness:.0f}/255, last frame in {arguments.save}")
