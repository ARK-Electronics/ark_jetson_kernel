# PX4 simulator on the Jetson

`run.sh` builds PX4's software-in-the-loop target on the Jetson itself and flies its SIH quadcopter, PX4's built-in physics with no Gazebo. You get a vehicle that answers MAVLink and uXRCE-DDS like a real one, so you can try the [ROS 2](../ros2-px4/README.md) and [Python](../python/README.md) demos without a flight controller.

## Build and run

You need internet on the Jetson. The first run clones PX4 v1.18.0, installs its build tools and builds it, which takes about 20 minutes on an Orin NX. Later runs start PX4 straight away:

```
./run.sh
```

To build another PX4 release, set `PX4_VERSION`, for example `PX4_VERSION=v1.16.2 ./run.sh`, and delete `~/PX4-Autopilot` first.

## Connect to it

PX4 sends MAVLink to UDP port 14540 on the Jetson, which is where MAVSDK listens with `udpin://0.0.0.0:14540`. Its uXRCE-DDS client looks for an agent on UDP port 8888 on the Jetson. Start one by hand:

```
/usr/lib/ark-os/bin/MicroXRCEAgent udp4 -p 8888
```

or set the DDS Agent's transport to `ethernet` in the ARK UI's Services tab. PX4's console runs in the terminal where you started it, so you can type `commander takeoff` or `listener vehicle_status` there.
