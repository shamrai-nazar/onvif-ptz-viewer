#!/usr/bin/env python3
"""ONVIF WS-Discovery: multicast probe + unicast fallback across the subnet.

Друкує IP-адреси пристроїв, що відповіли ProbeMatches (по одній на рядок).
Аргументи: <subnet, наприклад 192.168.10> [timeout_seconds]
"""
import asyncio
import socket
import sys
import uuid

PROBE_TEMPLATE = """<?xml version="1.0" encoding="UTF-8"?>
<Envelope xmlns="http://www.w3.org/2003/05/soap-envelope"
          xmlns:dn="http://www.onvif.org/ver10/network/wsdl"
          xmlns:wsa="http://schemas.xmlsoap.org/ws/2004/08/addressing"
          xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery">
  <Header>
    <wsa:MessageID>uuid:{msgid}</wsa:MessageID>
    <wsa:To>urn:schemas-xmlsoap-org:ws:2005:04:discovery</wsa:To>
    <wsa:Action>http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</wsa:Action>
  </Header>
  <Body>
    <d:Probe>
      <d:Types>dn:NetworkVideoTransmitter</d:Types>
    </d:Probe>
  </Body>
</Envelope>"""


class DiscoveryProtocol(asyncio.DatagramProtocol):
    def __init__(self, found):
        self.found = found

    def datagram_received(self, data, addr):
        text = data.decode("utf-8", errors="replace")
        if "ProbeMatches" in text or "NetworkVideoTransmitter" in text:
            self.found.add(addr[0])


async def main():
    if len(sys.argv) < 2:
        print("usage: ws_discover_camera.py <subnet> [timeout]", file=sys.stderr)
        sys.exit(2)

    subnet = sys.argv[1]
    timeout = float(sys.argv[2]) if len(sys.argv) > 2 else 1.5

    loop = asyncio.get_event_loop()
    found = set()
    transport, _ = await loop.create_datagram_endpoint(
        lambda: DiscoveryProtocol(found),
        local_addr=("0.0.0.0", 0),
        allow_broadcast=True,
    )

    try:
        sock = transport.get_extra_info("socket")
        sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 4)
    except OSError:
        pass

    transport.sendto(PROBE_TEMPLATE.format(msgid=uuid.uuid4()).encode("utf-8"),
                      ("239.255.255.250", 3702))

    for i in range(1, 255):
        transport.sendto(PROBE_TEMPLATE.format(msgid=uuid.uuid4()).encode("utf-8"),
                          (f"{subnet}.{i}", 3702))

    await asyncio.sleep(timeout)
    transport.close()

    for ip in found:
        print(ip)


if __name__ == "__main__":
    asyncio.run(main())
