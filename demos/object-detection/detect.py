#!/usr/bin/env python3
"""Detect objects in a CSI camera's video with YOLO on TensorRT, and stream the video with the boxes drawn on it
over RTSP.

    detect.py [--model yolo11n.engine] [--sensor 0] [--width 1280] [--height 720] [--port 8600]

Watch it from another computer at rtsp://<jetson address>:8600/detect, in QGroundControl, VLC or ffplay. The
console prints the frame rate and the time per inference every five seconds.
"""
import argparse
import threading
import time

import gi
import numpy as np
from ultralytics import YOLO

gi.require_version("Gst", "1.0")
gi.require_version("GstRtspServer", "1.0")
from gi.repository import GLib, Gst, GstRtspServer  # noqa: E402


def hardware_encoder_works() -> bool:
    """Whether NVENC can encode. The Orin Nano has none: on JetPack 7 its GStreamer element is missing, and where
    an element is installed without the engine, only encoding a frame or two tells."""
    try:
        probe = Gst.parse_launch("videotestsrc num-buffers=2 ! video/x-raw,width=320,height=240 ! nvvidconv ! video/x-raw(memory:NVMM),format=NV12 ! nvv4l2h264enc ! fakesink")
    except GLib.Error:
        return False
    probe.set_state(Gst.State.PLAYING)
    message = probe.get_bus().timed_pop_filtered(5 * Gst.SECOND, Gst.MessageType.EOS | Gst.MessageType.ERROR)
    probe.set_state(Gst.State.NULL)
    return message is not None and message.type == Gst.MessageType.EOS


class Detector:
    """Pulls frames from the camera, runs YOLO on each, and keeps the newest annotated frame for the stream."""

    def __init__(self, arguments: argparse.Namespace) -> None:
        self.width, self.height = arguments.width, arguments.height
        self.model = YOLO(arguments.model, task="detect")
        self.confidence = arguments.confidence
        self.camera = Gst.parse_launch(
            f"nvarguscamerasrc sensor-id={arguments.sensor} ! video/x-raw(memory:NVMM),width={self.width},height={self.height},framerate={arguments.fps}/1 ! "
            "nvvidconv ! video/x-raw,format=BGRx ! appsink name=sink max-buffers=1 drop=true sync=false"
        )
        self.sink = self.camera.get_by_name("sink")
        self.latest = None
        self.lock = threading.Lock()
        self.running = True
        self.stats = {"frames": 0, "inference": 0.0, "objects": 0}

    def read_frame(self) -> np.ndarray | None:
        sample = self.sink.emit("try-pull-sample", Gst.SECOND)
        if sample is None:
            return None
        buffer = sample.get_buffer()
        ok, mapped = buffer.map(Gst.MapFlags.READ)
        if not ok:
            return None
        try:
            stride = len(mapped.data) // self.height  # a row can be padded past width * 4
            bgrx = np.frombuffer(mapped.data, dtype=np.uint8).reshape(self.height, stride)[:, : self.width * 4]
            return np.ascontiguousarray(bgrx.reshape(self.height, self.width, 4)[:, :, :3])
        finally:
            buffer.unmap(mapped)

    def run(self) -> None:
        if self.camera.set_state(Gst.State.PLAYING) == Gst.StateChangeReturn.FAILURE:
            raise SystemExit("the camera would not start: check the sensor id, and stop anything holding it (sudo systemctl stop rtsp-server)")
        while self.running:
            frame = self.read_frame()
            if frame is None:
                print("no frame from the camera for a second")
                continue
            result = self.model.predict(frame, conf=self.confidence, verbose=False)[0]
            annotated = result.plot()  # the frame with boxes and labels drawn on it, BGR
            with self.lock:
                self.latest = annotated
                self.stats["frames"] += 1
                self.stats["inference"] += result.speed["inference"]
                self.stats["objects"] = len(result.boxes)
        self.camera.set_state(Gst.State.NULL)

    def take_stats(self) -> dict:
        with self.lock:
            stats, self.stats = self.stats, {"frames": 0, "inference": 0.0, "objects": self.stats["objects"]}
        return stats


class StreamFactory(GstRtspServer.RTSPMediaFactory):
    """One encoder pipeline shared by every viewer, fed with the detector's newest frame at a fixed rate."""

    def __init__(self, detector: Detector, fps: int, bitrate_kbps: int) -> None:
        super().__init__()
        self.detector, self.fps = detector, fps
        caps = f"video/x-raw,format=BGR,width={detector.width},height={detector.height},framerate={fps}/1"
        if hardware_encoder_works():
            encoder = f"videoconvert ! video/x-raw,format=BGRx ! nvvidconv ! video/x-raw(memory:NVMM),format=NV12 ! nvv4l2h264enc bitrate={bitrate_kbps * 1000} iframeinterval={fps} insert-sps-pps=true"
            self.encoder_name = "NVENC"
        else:
            encoder = f"videoconvert ! video/x-raw,format=I420 ! x264enc tune=zerolatency speed-preset=ultrafast bitrate={bitrate_kbps} key-int-max={fps}"
            self.encoder_name = "x264 (software)"
        self.set_launch(f"( appsrc name=source is-live=true format=time do-timestamp=true caps={caps} ! {encoder} ! h264parse ! rtph264pay config-interval=1 name=pay0 pt=96 )")
        self.set_shared(True)

    def do_configure(self, media) -> None:
        source = media.get_element().get_child_by_name("source")
        period = 1.0 / self.fps
        stop = threading.Event()
        media.connect("unprepared", lambda *_: stop.set())

        def feed() -> None:
            while not stop.is_set():
                with self.detector.lock:
                    frame = self.detector.latest
                if frame is not None:
                    source.emit("push-buffer", Gst.Buffer.new_wrapped(frame.tobytes()))
                time.sleep(period)

        threading.Thread(target=feed, daemon=True).start()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--model", default="yolo11n.engine", help="a TensorRT engine from setup.sh, or any Ultralytics model file")
    parser.add_argument("--sensor", type=int, default=0, help="Argus sensor id: 0 is CAM0")
    parser.add_argument("--width", type=int, default=1280)
    parser.add_argument("--height", type=int, default=720)
    parser.add_argument("--fps", type=int, default=30)
    parser.add_argument("--confidence", type=float, default=0.4)
    parser.add_argument("--port", type=int, default=8600, help="RTSP port; ARK-OS already uses 5600 and 8554")
    parser.add_argument("--bitrate", type=int, default=4000, help="stream bitrate in kbit/s")
    arguments = parser.parse_args()

    Gst.init(None)
    detector = Detector(arguments)
    threading.Thread(target=detector.run, daemon=True).start()

    server = GstRtspServer.RTSPServer(service=str(arguments.port))
    factory = StreamFactory(detector, arguments.fps, arguments.bitrate)
    server.get_mount_points().add_factory("/detect", factory)
    server.attach(None)
    print(f"streaming on rtsp://<jetson address>:{arguments.port}/detect, encoded with {factory.encoder_name}")

    def report() -> bool:
        stats = detector.take_stats()
        if stats["frames"]:
            print(f"{stats['frames'] / 5.0:.1f} frames/s, inference {stats['inference'] / stats['frames']:.1f} ms per frame, {stats['objects']} objects in the last frame")
        return True

    GLib.timeout_add_seconds(5, report)
    loop = GLib.MainLoop()
    try:
        loop.run()
    except KeyboardInterrupt:
        pass
    detector.running = False


if __name__ == "__main__":
    main()
