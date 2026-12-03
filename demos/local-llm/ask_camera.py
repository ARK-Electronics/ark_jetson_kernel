#!/usr/bin/env python3
"""Take a picture with a CSI camera and ask the vision-language model what it sees.

    ask_camera.py [--sensor 0] [--question "Describe what you see in one sentence."] [--server http://127.0.0.1:8080]

serve.sh must be running. The picture goes to the model as a JPEG, and the answer comes back over llama-server's
OpenAI-compatible API, so any OpenAI client can do the same.
"""
import argparse
import base64
import json
import subprocess
import tempfile
import time
import urllib.request

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("--sensor", type=int, default=0, help="Argus sensor id: 0 is CAM0")
parser.add_argument("--question", default="Describe what you see in one sentence.")
parser.add_argument("--server", default="http://127.0.0.1:8080")
parser.add_argument("--image", help="ask about this JPEG instead of taking a picture")
arguments = parser.parse_args()

if arguments.image:
    picture = open(arguments.image, "rb").read()
else:
    with tempfile.NamedTemporaryFile(suffix=".jpg") as file:
        # Argus needs a few frames to settle exposure, so keep the 30th. nvjpegenc encodes in hardware.
        subprocess.run(
            ["gst-launch-1.0", "-q", "nvarguscamerasrc", f"sensor-id={arguments.sensor}", "num-buffers=30", "!",
             "video/x-raw(memory:NVMM),width=1280,height=720,framerate=30/1", "!", "nvjpegenc", "!", "multifilesink", f"location={file.name}"],
            check=True, timeout=30)
        picture = open(file.name, "rb").read()

request = {
    "messages": [{"role": "user", "content": [
        {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + base64.b64encode(picture).decode()}},
        {"type": "text", "text": arguments.question},
    ]}],
    "max_tokens": 200,
    # Qwen's recommended sampling for its VL instruct models. Without a presence penalty, a list question can
    # loop on the same few words until max_tokens.
    "temperature": 0.7,
    "top_p": 0.8,
    "top_k": 20,
    "presence_penalty": 1.5,
}
start = time.perf_counter()
reply = urllib.request.urlopen(urllib.request.Request(f"{arguments.server}/v1/chat/completions", data=json.dumps(request).encode(), headers={"Content-Type": "application/json"}), timeout=300)
answer = json.load(reply)
elapsed = time.perf_counter() - start
print(answer["choices"][0]["message"]["content"].strip())
timings = answer.get("timings", {})
print(f"\n{elapsed:.1f} s in all; the image and prompt took {timings.get('prompt_ms', 0) / 1000:.1f} s, the answer ran at {timings.get('predicted_per_second', 0):.1f} tokens/s")
