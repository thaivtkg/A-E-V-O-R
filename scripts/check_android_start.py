"""Cold start probe for a dedicated test emulator. Never targets a personal device."""

import argparse
import subprocess
import time
import os
from pathlib import Path
from xml.etree import ElementTree

parser = argparse.ArgumentParser()
parser.add_argument("--serial", required=True)
parser.add_argument("--runs", type=int, default=5)
args = parser.parse_args()
if not args.serial.startswith("emulator-"):
    raise SystemExit("An Android emulator is required")
adb = Path(os.environ["ANDROID_HOME"]) / "platform-tools/adb.exe" if os.environ.get("ANDROID_HOME") else "adb.exe"
package = "vn.aevor.aevor"


def shell(*commands):
    return subprocess.check_output(
        [adb, "-s", args.serial, "shell", *commands], timeout=20
    ).decode("utf8", errors="replace")


for i in range(args.runs):
    shell("am", "force-stop", package)
    time.sleep(1)
    start = time.monotonic()
    result = shell("am", "start", "-W", "-n", package + "/.MainActivity")
    if "Status: ok" not in result:
        raise RuntimeError(result)
    while True:
        if time.monotonic() - start > 15:
            raise RuntimeError("No accessible home screen")
        shell("uiautomator", "dump", "/sdcard/aevor-start.xml")
        if shell("sh", "-c", "'test -f /sdcard/aevor-start.xml && echo ready || echo waiting'").strip() != "ready":
            continue
        xml = shell("cat", "/sdcard/aevor-start.xml")
        shell("rm", "-f", "/sdcard/aevor-start.xml")
        nodes = ElementTree.fromstring(xml).iter("node")
        if any(
            n.get("package") == package
            and "AEVOR" in (n.get("content-desc", "") + n.get("text", ""))
            for n in nodes
        ):
            print(
                "PASS",
                i + 1,
                next(line for line in result.splitlines() if "TotalTime" in line),
                flush=True,
            )
            break
        if time.monotonic() - start > 12:
            raise RuntimeError("Aevor home not rendered")
