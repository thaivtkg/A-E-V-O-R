import socket
from types import SimpleNamespace as NS
from discovery.service import addresses


def test_disconnected_and_loopback_not_published():
    interfaces = {
        "Ethernet": "169.254.3.1",
        "Wi-Fi": "192.168.1.7",
        "Local": "127.0.0.1",
        "Mobile": "169.254.2.3",
    }
    addrs = {k: [NS(address=v, family=socket.AF_INET)] for k, v in interfaces.items()}
    stats = {k: NS(isup=k != "Ethernet") for k in interfaces}
    assert addresses(addrs, stats) == ["192.168.1.7"]
    stats["Wi-Fi"].isup = False
    assert addresses(addrs, stats) == ["169.254.2.3"]
