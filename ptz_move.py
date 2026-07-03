#!/usr/bin/env python3
"""PTZ-рух камери через ONVIF ContinuousMove + Stop (RelativeMove ігнорується прошивкою).

Використання: ptz_move.py <ip> <onvif_port> <profile_token> <left|right|up|down> [duration_s] [velocity]
"""
import sys
import time
import urllib.request

MOVE_TEMPLATE = """<?xml version="1.0" encoding="UTF-8"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
  <s:Body>
    <ContinuousMove xmlns="http://www.onvif.org/ver20/ptz/wsdl">
      <ProfileToken>{profile}</ProfileToken>
      <Velocity>
        <PanTilt x="{x}" y="{y}" xmlns="http://www.onvif.org/ver10/schema"/>
      </Velocity>
    </ContinuousMove>
  </s:Body>
</s:Envelope>"""

STOP_TEMPLATE = """<?xml version="1.0" encoding="UTF-8"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
  <s:Body>
    <Stop xmlns="http://www.onvif.org/ver20/ptz/wsdl">
      <ProfileToken>{profile}</ProfileToken>
      <PanTilt>true</PanTilt>
      <Zoom>true</Zoom>
    </Stop>
  </s:Body>
</s:Envelope>"""

DIRECTIONS = {
    "left": (-1.0, 0.0),
    "right": (1.0, 0.0),
    "up": (0.0, 1.0),
    "down": (0.0, -1.0),
}

DEFAULT_VELOCITY = 0.7


def send(ip, port, body):
    req = urllib.request.Request(
        f"http://{ip}:{port}/onvif/ptz_service",
        data=body.encode("utf-8"),
        headers={"Content-Type": "application/soap+xml; charset=utf-8"},
    )
    urllib.request.urlopen(req, timeout=3)


def main():
    if len(sys.argv) < 5:
        print("usage: ptz_move.py <ip> <onvif_port> <profile_token> <left|right|up|down> [duration_s] [velocity]",
              file=sys.stderr)
        sys.exit(2)

    ip, port, profile, direction = sys.argv[1:5]
    duration = float(sys.argv[5]) if len(sys.argv) > 5 else 0.3
    velocity = float(sys.argv[6]) if len(sys.argv) > 6 else DEFAULT_VELOCITY

    dx, dy = DIRECTIONS[direction]
    move_body = MOVE_TEMPLATE.format(profile=profile, x=dx * velocity, y=dy * velocity)
    stop_body = STOP_TEMPLATE.format(profile=profile)

    try:
        send(ip, port, move_body)
        time.sleep(duration)
    finally:
        send(ip, port, stop_body)


if __name__ == "__main__":
    main()
