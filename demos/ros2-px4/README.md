# ROS 2 Jazzy with PX4

JetPack 7 runs Ubuntu 24.04, so ROS 2 Jazzy installs from the ROS apt repository with nothing built from source but PX4's message package. This demo installs Jazzy, builds `px4_msgs`, and gives you three nodes:

- `px4_status.py` prints the vehicle's arming state, flight mode and position as PX4 publishes them.
- `offboard_hover.py` takes off in offboard mode, hovers and lands, which is PX4's offboard example in Python.
- `camera_publisher.py` publishes a CSI camera as a ROS image topic, raw or as hardware-encoded JPEG.

PX4 talks to ROS 2 through the uXRCE-DDS agent, which ARK-OS ships as the `dds-agent` service. On the PAB and PAB_V3 the agent and the flight controller's client meet on the TELEM2 UART at 3 Mbaud.

## Install

You need internet on the Jetson, for example through your PC as [docs/share_wifi.md](../../docs/share_wifi.md) describes. Then run:

```
./setup.sh
```

It takes about 15 minutes on an Orin NX and 20 on an Orin Nano, most of it building `px4_msgs`. The messages have to match your PX4 version, so for a flight controller on PX4 v1.16 run `PX4_MSGS_BRANCH=release/1.16 ./setup.sh` instead. Each new shell then needs the workspace:

```
source ~/ros2_ws/install/setup.bash
```

## Connect PX4

Turn on the agent in the ARK UI: open **Services**, start **DDS Agent**, and enable it so it starts on boot. On a PAB or PAB_V3, its default transport is the TELEM2 UART, and the flight controller needs `UXRCE_DDS_CFG` set to `TELEM2` and `SER_TEL2_BAUD` set to 3000000. Check that PX4's topics arrive:

```
ros2 topic list | grep fmu
./px4_status.py
```

To try this without a flight controller, run PX4's simulator on the Jetson with [../px4-sih](../px4-sih/README.md). Its client reaches an agent over UDP on port 8888, so set the agent's transport to `ethernet` in the Services tab, or run one by hand with `/usr/lib/ark-os/bin/MicroXRCEAgent udp4 -p 8888`.

## Fly offboard

`offboard_hover.py` arms the vehicle, climbs to 5 m, hovers for 10 s and lands. Run it against the simulator, or on a real vehicle with the propellers off. In the simulator, PX4 can take minutes to notice the touchdown and disarm, so the script stops waiting 60 s into the landing and says so:

```
./offboard_hover.py --altitude 5 --hover 10
```

## Publish a camera

`camera_publisher.py` reads CAM0 through Argus and publishes 1280x720 frames at 30 fps on `/camera/image_raw`. ARK-OS's `rtsp-server` holds the camera while someone is watching its stream, so stop it first:

```
sudo systemctl stop rtsp-server
./camera_publisher.py --sensor 0
ros2 topic hz /camera/image_raw
```

Raw frames are 2.7 MB each, which is fine for nodes on the Jetson but too much for most Wi-Fi links. For a subscriber on another computer, add `--jpeg` to publish `sensor_msgs/CompressedImage` on `/camera/image_raw/compressed`, encoded by the Jetson's JPEG engine.
