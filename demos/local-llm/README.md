# A vision-language model on the Jetson

This demo runs Qwen3-VL, a vision-language model, on the Orin's GPU with llama.cpp, and asks it what a CSI camera sees. llama.cpp serves the model with an OpenAI-compatible API, so anything that talks to OpenAI's chat API can use it, on the Jetson or from another computer.

The model is Apache-2.0 licensed. `serve.sh` picks the 4-billion-parameter version on 8 GB and 16 GB modules and the 2-billion one on a 4 GB Orin Nano.

## Install

You need internet on the Jetson and the CUDA toolkit, which comes with `sudo apt install nvidia-jetpack`. Then build llama.cpp:

```
./setup.sh
```

The build takes about half an hour on an Orin NX, most of it compiling CUDA kernels. It goes to `~/llama.cpp`.

## Serve the model

```
./serve.sh
```

The first run downloads the model and its vision projector from Hugging Face, 2.8 GB for the 4B model, into `~/.cache/huggingface`. The server is ready when it prints `listening on http://0.0.0.0:8080`, about 3 minutes after the first start and a few seconds after later ones. Leave it running.

## Ask about the camera

In another terminal, stop ARK-OS's `rtsp-server` so the camera is free, then ask:

```
sudo systemctl stop rtsp-server
./ask_camera.py --question "Describe what you see in one sentence."
```

The script takes a picture with CAM0, sends it to the model, and prints the answer with how long it took. On an Orin NX 16GB the 4B model answers in about 4 seconds: 2.3 s to read the image and prompt, then about 20 tokens/s. `--sensor 1` uses CAM1, and `--image photo.jpg` asks about a file instead.

Small models describe a scene well and are weaker at long lists, which can repeat or invent objects. Ask for a sentence, or for the one thing you need to know, such as whether there is a person in the picture.

From another computer, point any OpenAI client at `http://<jetson address>:8080/v1`.
