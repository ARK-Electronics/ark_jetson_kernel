#!/usr/bin/env python3
"""Print PX4's arming state, flight mode and local position as they arrive over uXRCE-DDS."""
import rclpy
from px4_msgs.msg import VehicleLocalPosition, VehicleStatus
from rclpy.executors import ExternalShutdownException
from rclpy.node import Node
from rclpy.qos import DurabilityPolicy, HistoryPolicy, QoSProfile, ReliabilityPolicy

# PX4 publishes best effort, so a reliable subscriber would never match.
PX4_QOS = QoSProfile(reliability=ReliabilityPolicy.BEST_EFFORT, durability=DurabilityPolicy.TRANSIENT_LOCAL, history=HistoryPolicy.KEEP_LAST, depth=1)

# Mode names from the message definition itself, so they match the px4_msgs branch that was built. rosidl puts
# a message's constants on its metaclass.
NAV_STATES = {getattr(VehicleStatus, name): name[len("NAVIGATION_STATE_"):] for name in dir(type(VehicleStatus)) if name.startswith("NAVIGATION_STATE_")}


def px4_topic(direction: str, name: str, message_type) -> str:
    """PX4 v1.16 and later put a message's version on its topic name, e.g. vehicle_status_v1."""
    version = getattr(message_type, "MESSAGE_VERSION", 0)
    return f"/fmu/{direction}/{name}" + (f"_v{version}" if version else "")


class Px4Status(Node):
    def __init__(self) -> None:
        super().__init__("px4_status")
        self.status = None
        self.position = None
        self.create_subscription(VehicleStatus, px4_topic("out", "vehicle_status", VehicleStatus), self.on_status, PX4_QOS)
        self.create_subscription(VehicleLocalPosition, px4_topic("out", "vehicle_local_position", VehicleLocalPosition), self.on_position, PX4_QOS)
        self.create_timer(1.0, self.report)

    def on_status(self, message: VehicleStatus) -> None:
        self.status = message

    def on_position(self, message: VehicleLocalPosition) -> None:
        self.position = message

    def report(self) -> None:
        if self.status is None:
            self.get_logger().info("waiting for PX4: is the uXRCE-DDS agent running and the flight controller's client connected?")
            return
        armed = "ARMED" if self.status.arming_state == VehicleStatus.ARMING_STATE_ARMED else "disarmed"
        mode = NAV_STATES.get(self.status.nav_state, str(self.status.nav_state))
        line = f"{armed}, mode {mode}"
        if self.position is not None:
            p = self.position
            line += f", position N {p.x:6.2f} E {p.y:6.2f} D {p.z:6.2f} m, heading {p.heading:5.2f} rad"
        self.get_logger().info(line)


def main() -> None:
    rclpy.init()
    node = Px4Status()
    try:
        rclpy.spin(node)
    except (KeyboardInterrupt, ExternalShutdownException):
        pass
    finally:
        node.destroy_node()
        rclpy.try_shutdown()


if __name__ == "__main__":
    main()
