"""Run the real UIKit editor in a disposable iPad simulator, without game data."""
import json
from pathlib import Path
import platform
import plistlib
import subprocess
import tempfile


def sim(*args, **kwargs):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, **kwargs).strip()


def run():
    # Pick an installed iPad/runtime combination without touching an existing tablet.
    devices = json.loads(sim("list", "devices", "available", "--json"))["devices"]
    runtime, model = next((runtime, device["deviceTypeIdentifier"])
                          for runtime, group in reversed(list(devices.items()))
                          if ".iOS-" in runtime for device in group
                          if ".iPad" in device.get("deviceTypeIdentifier", ""))
    print(runtime, model, flush=True)
    bundle = "org.openpal4.tests.pad"
    with tempfile.TemporaryDirectory() as tmp:
        app = Path(tmp) / "PadTest.app"
        app.mkdir()
        (app / "Info.plist").write_bytes(plistlib.dumps(dict(
            CFBundleIdentifier=bundle, CFBundleName="PadTest", CFBundleExecutable="PadTest",
            CFBundlePackageType="APPL", CFBundleVersion="1", CFBundleShortVersionString="1.0",
            CFBundleSupportedPlatforms=["iPhoneSimulator"], UIDeviceFamily=[2],
            MinimumOSVersion="15.0", UILaunchScreen={})))
        subprocess.run(["xcrun", "--sdk", "iphonesimulator", "clang++", "-std=c++20", "-fobjc-arc",
                        "-target", platform.machine()+"-apple-ios15.0-simulator", "-I.",
                        "-framework", "UIKit", "-framework", "Foundation", "-framework", "QuartzCore",
                        "-framework", "CoreGraphics",
                        str(Path(__file__).with_name("pad_tracking.mm")), "-o", str(app / "PadTest")],
                       check=True)
        udid = sim("create", "PadTracking", model, runtime)
        try:
            sim("bootstatus", udid, "-b", timeout=300)
            sim("install", udid, str(app))
            output = sim("launch", "--console", udid, bundle, timeout=180)
            print(output)
            if "PAD_TRACKING_OK" not in output:
                raise RuntimeError("Pad editor simulator checks did not complete")
        finally:
            sim("delete", udid)


if __name__ == "__main__":
    run()
