#!/usr/bin/env python3
"""Take off in offboard mode, hover, and land: PX4's offboard example from ROS 2.

    offboard_hover.py [--altitude 5] [--hover 10]

It arms the vehicle. Run it against the simulator, or on a real vehicle only with the propellers off.
"""
import argparse

import rclpy
from px4_msgs.msg import OffboardControlMode, TrajectorySetpoint, VehicleCommand, VehicleLandDetected, VehicleLocalPosition, VehicleStatus
from rclpy.executors import ExternalShutdownException
from rclpy.node import Node
from rclpy.qos import DurabilityPolicy, HistoryPolicy, QoSProfile, ReliabilityPolicy

PX4_QOS = QoSProfile(reliability=ReliabilityPolicy.BEST_EFFORT, durability=DurabilityPolicy.TRANSIENT_LOCAL, history=HistoryPolicy.KEEP_LAST, depth=1)
RATE_HZ = 10
LAND_TIMEOUT_S = 60


def px4_topic(direction: str, name: str, message_type) -> str:
    """PX4 v1.16 and later put a message's version on its topic name, e.g. vehicle_status_v1."""
    version = getattr(message_type, "MESSAGE_VERSION", 0)
    return f"/fmu/{direction}/{name}" + (f"_v{version}" if version else "")


class OffboardHover(Node):
    def __init__(self, altitude: float, hover_seconds: float) -> None:
        super().__init__("offboard_hover")
        self.target_z = -abs(altitude)  # PX4's local frame is NED, so up is negative
        self.hover_ticks = int(hover_seconds * RATE_HZ)
        self.mode_publisher = self.create_publisher(OffboardControlMode, px4_topic("in", "offboard_control_mode", OffboardControlMode), PX4_QOS)
        self.setpoint_publisher = self.create_publisher(TrajectorySetpoint, px4_topic("in", "trajectory_setpoint", TrajectorySetpoint), PX4_QOS)
        self.command_publisher = self.create_publisher(VehicleCommand, px4_topic("in", "vehicle_command", VehicleCommand), PX4_QOS)
        self.create_subscription(VehicleLocalPosition, px4_topic("out", "vehicle_local_position", VehicleLocalPosition), self.on_position, PX4_QOS)
        self.create_subscription(VehicleStatus, px4_topic("out", "vehicle_status", VehicleStatus), self.on_status, PX4_QOS)
        self.create_subscription(VehicleLandDetected, px4_topic("out", "vehicle_land_detected", VehicleLandDetected), self.on_land_detected, PX4_QOS)
        self.position = None
        self.landed = False
        self.status = None
        self.ticks = 0
        self.phase = "stream"
        self.done = False
        self.create_timer(1.0 / RATE_HZ, self.step)

    def on_position(self, message: VehicleLocalPosition) -> None:
        self.position = message

    def on_status(self, message: VehicleStatus) -> None:
        self.status = message

    def on_land_detected(self, message: VehicleLandDetected) -> None:
        self.landed = message.landed

    def now_us(self) -> int:
        return int(self.get_clock().now().nanoseconds / 1000)

    def command(self, command: int, param1: float = 0.0, param2: float = 0.0) -> None:
        message = VehicleCommand(command=command, param1=param1, param2=param2, target_system=1, target_component=1, source_system=1, source_component=1, from_external=True, timestamp=self.now_us())
        self.command_publisher.publish(message)

    def step(self) -> None:
        # PX4 leaves offboard mode unless the companion keeps streaming its control mode, so this runs every tick.
        self.mode_publisher.publish(OffboardControlMode(position=True, timestamp=self.now_us()))
        self.setpoint_publisher.publish(TrajectorySetpoint(position=[0.0, 0.0, self.target_z], yaw=float("nan"), timestamp=self.now_us()))
        self.ticks += 1
        if self.status is None:
            if self.ticks % RATE_HZ == 0:
                self.get_logger().info("waiting for PX4's vehicle_status")
            return
        z = self.position.z if self.position is not None else float("nan")
        if self.phase == "stream" and self.ticks >= RATE_HZ:
            # PX4 accepts offboard mode only after it has seen setpoints for a moment.
            self.command(VehicleCommand.VEHICLE_CMD_DO_SET_MODE, 1.0, 6.0)
            self.command(VehicleCommand.VEHICLE_CMD_COMPONENT_ARM_DISARM, 1.0)
            self.get_logger().info(f"offboard mode and arm requested, climbing to {-self.target_z:.1f} m")
            self.phase = "climb"
        elif self.phase == "climb" and abs(z - self.target_z) < 0.3:
            self.get_logger().info(f"at {-z:.2f} m, hovering")
            self.phase, self.ticks = "hover", 0
        elif self.phase == "hover" and self.ticks >= self.hover_ticks:
            self.command(VehicleCommand.VEHICLE_CMD_NAV_LAND)
            self.get_logger().info("landing")
            self.phase, self.ticks = "land", 0
        elif self.phase == "land" and self.status.arming_state != VehicleStatus.ARMING_STATE_ARMED:
            self.get_logger().info("landed and disarmed")
            self.done = True
        elif self.phase == "land" and self.landed and self.ticks % RATE_HZ == 0:
            # PX4 disarms by itself COM_DISARM_LAND seconds after it detects the landing. Ask as well, so the
            # demo ends even where that is off.
            self.command(VehicleCommand.VEHICLE_CMD_COMPONENT_ARM_DISARM, 0.0)
        elif self.phase == "land" and self.ticks >= LAND_TIMEOUT_S * RATE_HZ:
            # PX4 is in its own land mode now and finishes without us. The simulator's altitude estimate can
            # wander enough after touchdown to hold off its land detector for minutes.
            self.get_logger().info(f"still landing after {LAND_TIMEOUT_S} s; PX4 disarms once it detects the touchdown")
            self.done = True
        if self.ticks % RATE_HZ == 0 and self.phase != "stream":
            self.get_logger().info(f"{self.phase}: altitude {-z:.2f} m")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--altitude", type=float, default=5.0, help="hover height in metres")
    parser.add_argument("--hover", type=float, default=10.0, help="seconds to hover before landing")
    arguments, ros_arguments = parser.parse_known_args()
    rclpy.init(args=ros_arguments)
    node = OffboardHover(arguments.altitude, arguments.hover)
    try:
        while rclpy.ok() and not node.done:
            rclpy.spin_once(node, timeout_sec=0.1)
    except (KeyboardInterrupt, ExternalShutdownException):
        pass
    finally:
        node.destroy_node()
        rclpy.try_shutdown()


if __name__ == "__main__":
    main()
