#!/usr/bin/env python3
"""Print a flight controller's flight mode, battery and position over MAVLink with MAVSDK.

    mavsdk_telemetry.py [--url udpin://0.0.0.0:14569] [--seconds 20]

ARK-OS's mavlink-router forwards the flight controller's MAVLink to 127.0.0.1:14569 for programs like this
one, so the default URL works on any ARK carrier with the flight controller connected. For the PX4 simulator
on the Jetson, use udpin://0.0.0.0:14540.

This uses MAVSDK 4's Python API, which calls the MAVSDK library directly instead of a mavsdk_server process.
"""
import argparse
import asyncio

from mavsdk import ComponentType, Configuration
from mavsdk.asyncio import Mavsdk
from mavsdk.asyncio.plugins.info import InfoAsync
from mavsdk.asyncio.plugins.telemetry import TelemetryAsync


async def report(stream, describe, every: float = 1.0) -> None:
    async for value in stream:
        print(describe(value))
        await asyncio.sleep(every)


async def main(url: str, seconds: float) -> None:
    configuration = Configuration.create_with_component_type(ComponentType.COMPANION_COMPUTER)
    async with Mavsdk(configuration) as mavsdk:
        await mavsdk.add_any_connection(url)
        print(f"waiting for a flight controller on {url}")
        system = await mavsdk.first_autopilot(timeout_s=30.0)
        if system is None:
            raise SystemExit("no flight controller answered within 30 s")
        version = await InfoAsync(system).get_version()
        print(f"connected: flight software {version.flight_sw_major}.{version.flight_sw_minor}.{version.flight_sw_patch}")
        telemetry = TelemetryAsync(system)
        tasks = [
            asyncio.create_task(report(telemetry.subscribe_flight_mode(), lambda mode: f"flight mode {mode.name}")),
            asyncio.create_task(report(telemetry.subscribe_battery(), lambda b: f"battery {b.voltage_v:.2f} V, {b.remaining_percent:.0f}%")),
            asyncio.create_task(report(telemetry.subscribe_position(), lambda p: f"position {p.latitude_deg:.6f}, {p.longitude_deg:.6f}, {p.relative_altitude_m:.1f} m above home")),
        ]
        await asyncio.sleep(seconds)
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--url", default="udpin://0.0.0.0:14569")
    parser.add_argument("--seconds", type=float, default=20.0)
    arguments = parser.parse_args()
    asyncio.run(main(arguments.url, arguments.seconds))
