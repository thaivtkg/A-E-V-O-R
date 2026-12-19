import socket, psutil, logging
from zeroconf import Zeroconf, ServiceInfo, IPVersion
from api.server import allowed

TYPE = "_aevor._tcp.local."
PORT = 47431


def addresses(adapters, stats):
    ips = list(
        dict.fromkeys(
            a.address
            for nic, group in adapters.items()
            if nic in stats and stats[nic].isup
            for a in group
            if a.family == socket.AF_INET
            and allowed(a.address)
            and not a.address.startswith("127.")
        )
    )
    return [ip for ip in ips if not ip.startswith("169.254.")] or ips


def publish(s, stop):
    z = None
    info = None
    last = None
    try:
        while not stop.is_set():
            ips = addresses(psutil.net_if_addrs(), psutil.net_if_stats())
            if ips != last:
                s.addresses = ips
                try:
                    if z:
                        z.close()
                        z = None
                    if ips:
                        z = Zeroconf(interfaces=ips, ip_version=IPVersion.V4Only)
                        name = "Aevor-" + s.health["id"]
                        info = ServiceInfo(
                            TYPE,
                            name + "." + TYPE,
                            addresses=[socket.inet_aton(i) for i in ips],
                            port=PORT,
                            properties={k: str(v) for k, v in s.health.items()},
                            server=name + ".local.",
                        )
                        z.register_service(info)
                    last = ips
                except Exception:
                    logging.warning("discovery_unavailable")
            stop.wait(6)
    finally:
        if z:
            z.close()
