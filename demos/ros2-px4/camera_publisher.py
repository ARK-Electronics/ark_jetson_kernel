#!/usr/bin/env python3
"""Publish a CSI camera as a ROS 2 image topic, read through Argus with GStreamer.

    camera_publisher.py [--sensor 0] [--width 1280] [--height 720] [--fps 30] [--jpeg]

Without --jpeg it publishes sensor_msgs/Image (bgr8) on /camera/image_raw. With --jpeg the hardware JPEG
encoder compresses each frame and it publishes sensor_msgs/CompressedImage on /camera/image_raw/compressed,
which is what you want when the subscriber is on another computer.
"""
import argparse

import gi
import numpy as np
import rclpy
from rclpy.executors import ExternalShutdownException
from rclpy.node import Node
from sensor_msgs.msg import CompressedImage, Image

gi.require_version("Gst", "1.0")
from gi.repository import Gst  # noqa: E402


def pipeline_description(sensor: int, width: int, height: int, fps: int, jpeg: bool) -> str:
    source = f"nvarguscamerasrc sensor-id={sensor} ! video/x-raw(memory:NVMM),width={width},height={height},framerate={fps}/1"
    if jpeg:
        return f"{source} ! nvjpegenc ! image/jpeg ! appsink name=sink emit-signals=true max-buffers=2 drop=true sync=false"
    # nvvidconv copies the frame out of NVMM memory; BGRx is the closest format it can write to bgr8.
    return f"{source} ! nvvidconv ! video/x-raw,format=BGRx ! appsink name=sink emit-signals=true max-buffers=2 drop=true sync=false"


class CameraPublisher(Node):
    def __init__(self, arguments: argparse.Namespace) -> None:
        super().__init__("camera_publisher")
        self.jpeg = arguments.jpeg
        self.width, self.height = arguments.width, arguments.height
        self.frame_id = f"camera{arguments.sensor}"
        if self.jpeg:
            self.publisher = self.create_publisher(CompressedImage, "/camera/image_raw/compressed", 5)
        else:
            self.publisher = self.create_publisher(Image, "/camera/image_raw", 5)
        Gst.init(None)
        self.pipeline = Gst.parse_launch(pipeline_description(arguments.sensor, arguments.width, arguments.height, arguments.fps, arguments.jpeg))
        self.pipeline.get_by_name("sink").connect("new-sample", self.on_sample)
        self.frames = 0
        self.create_timer(5.0, self.report)

    def start(self) -> None:
        if self.pipeline.set_state(Gst.State.PLAYING) == Gst.StateChangeReturn.FAILURE:
            raise RuntimeError("the camera pipeline would not start: check the sensor id, and that nothing else (rtsp-server) holds the camera")

    def stop(self) -> None:
        self.pipeline.set_state(Gst.State.NULL)

    def on_sample(self, sink) -> Gst.FlowReturn:
        sample = sink.emit("pull-sample")
        buffer = sample.get_buffer()
        ok, mapped = buffer.map(Gst.MapFlags.READ)
        if not ok:
            return Gst.FlowReturn.ERROR
        try:
            stamp = self.get_clock().now().to_msg()
            if self.jpeg:
                message = CompressedImage(format="jpeg", data=bytes(mapped.data))
            else:
                # A row can be padded past width * 4 bytes, so take the stride from the buffer.
                stride = len(mapped.data) // self.height
                bgrx = np.frombuffer(mapped.data, dtype=np.uint8).reshape(self.height, stride)[:, : self.width * 4].reshape(self.height, self.width, 4)
                message = Image(height=self.height, width=self.width, encoding="bgr8", is_bigendian=0, step=self.width * 3, data=np.ascontiguousarray(bgrx[:, :, :3]).tobytes())
            message.header.stamp = stamp
            message.header.frame_id = self.frame_id
            self.publisher.publish(message)
            self.frames += 1
        finally:
            buffer.unmap(mapped)
        return Gst.FlowReturn.OK

    def report(self) -> None:
        self.get_logger().info(f"{self.frames / 5.0:.1f} frames/s published")
        self.frames = 0


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--sensor", type=int, default=0, help="Argus sensor id: 0 is CAM0")
    parser.add_argument("--width", type=int, default=1280)
    parser.add_argument("--height", type=int, default=720)
    parser.add_argument("--fps", type=int, default=30)
    parser.add_argument("--jpeg", action="store_true", help="publish hardware-encoded JPEG instead of raw frames")
    arguments, ros_arguments = parser.parse_known_args()
    rclpy.init(args=ros_arguments)
    node = CameraPublisher(arguments)
    try:
        node.start()
        rclpy.spin(node)
    except (KeyboardInterrupt, ExternalShutdownException):
        pass
    finally:
        node.stop()
        node.destroy_node()
        rclpy.try_shutdown()


if __name__ == "__main__":
    main()
