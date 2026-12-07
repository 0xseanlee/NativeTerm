#!/usr/bin/env python3
"""Guest network ABI regression. Requires Python 3; no external host."""
import socket
import struct
import sys

def interfaces():
    result = socket.if_nameindex()
    assert result, "empty interface list"
    return result

def multicast4():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        for opt, value in [(socket.IP_MULTICAST_TTL, 255), (socket.IP_MULTICAST_LOOP, 1)]:
            s.setsockopt(socket.IPPROTO_IP, opt, value)
            assert s.getsockopt(socket.IPPROTO_IP, opt) == value
        s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton("127.0.0.1"))
        lo = next(i for i, n in socket.if_nameindex() if n in ("lo", "lo0"))
        req = struct.pack("=4s4si", bytes(4), bytes(4), lo)
        s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, req)

def multicast6():
    with socket.socket(socket.AF_INET6, socket.SOCK_DGRAM) as s:
        for opt, value in [(socket.IPV6_MULTICAST_HOPS, 255), (socket.IPV6_MULTICAST_LOOP, 1)]:
            s.setsockopt(socket.IPPROTO_IPV6, opt, value)
            assert s.getsockopt(socket.IPPROTO_IPV6, opt) == value

def membership():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        req = socket.inet_aton("224.0.0.251") + socket.inet_aton("127.0.0.1")
        s.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, req)
        s.setsockopt(socket.IPPROTO_IP, socket.IP_DROP_MEMBERSHIP, req)

def tcp():
    with socket.socket() as server:
        server.settimeout(5)
        server.bind(("127.0.0.1", 0))
        server.listen(1)
        with socket.create_connection(server.getsockname(), timeout=5) as client:
            with server.accept()[0] as peer:
                peer.settimeout(5)
                client.sendall(b"NativeTerm")
                assert peer.recv(10, socket.MSG_WAITALL) == b"NativeTerm"
                peer.sendall(b"OK")
                assert client.recv(2, socket.MSG_WAITALL) == b"OK"

failures = []
for name, fn in [("interfaces", interfaces), ("IPv4 options", multicast4),
                 ("IPv6 options", multicast6), ("IPv4 membership", membership),
                 ("TCP loopback", tcp)]:
    try:
        print("PASS", name, fn(), flush=True)
    except Exception as exc:
        print("FAIL", name, repr(exc), flush=True)
        failures.append(name)
print("RESULT:", "FAIL " + ", ".join(failures) if failures else "PASS", flush=True)
sys.exit(bool(failures))
