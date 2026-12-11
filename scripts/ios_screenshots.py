#!/usr/bin/env python3
"""Capture the App Store screenshots of the modern UI from the showcase fixture.

Runs ConnectStatsUITests/ScreenshotUITests (the Debug app in fixture mode on
`ConnectStatsUITests/fixtures/showcase/`, an invented athlete, see
designs/ui-testing.md) on each device and appearance, with the status bar pinned
to Apple's marketing state (9:41, full battery and signal), and exports the
captures as PNGs named by screen:

    build/appstore-screenshots/<device>/<light|dark>/NN-screen.png

That is the layout `scripts/asc.py screenshots` and `asc.py stage --screenshots`
read. The default devices are the sizes App Store Connect requires: iPhone 17
(6.3", 1206x2622), iPhone 18 Pro Max (6.9", 1320x2868) and iPad Pro 13"
(2064x2752). The store scales the other sizes down from those.

A successful run writes `manifest.json` next to the captures with the commit it
captured from. `--if-changed` skips the run when nothing that can show up in a
screenshot (CAPTURE_INPUTS) changed since then; `asc.py` then finds the store
already matches and uploads nothing.

Usage:
    python3 scripts/ios_screenshots.py
    python3 scripts/ios_screenshots.py --if-changed --wait
    python3 scripts/ios_screenshots.py --device "iPhone 18 Pro Max" --appearance light --appearance dark

Ported from flyfun-weather's scripts/ios_screenshots.py (2026-12).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT = "ConnectStats.xcodeproj"
SCHEME = "ConnectStatsUITests"
TEST = "ConnectStatsUITests/ScreenshotUITests/testCaptureStoreScreenshots"
DEFAULT_DEVICES = ["iPhone 17", "iPhone 18 Pro Max", "iPad Pro 13-inch (M5)"]
BUNDLE_ID = "net.ro-z.connectstats"
# What ScreenshotUITests captures: a run missing any of them fails. Keep in step with
# the journey's comment.
EXPECTED = ["01-list", "02-detail", "03-graph", "04-map", "05-stats", "06-calendar"]
# iPad: the list and the detail share 01 in the two-column split.
IPAD_SKIPS = {"02-detail"}
# What can change a screenshot: the modern UI, its colours and strings, the fixture
# and how it is installed, the journey and this script. Force a capture by running
# without --if-changed.
CAPTURE_INPUTS = [
    "ConnectStats/src/UI",
    "ConnectStats/Media.xcassets/Theme",
    "ConnectStats/en.lproj",
    "ConnectStats/src/UITestFixture.swift",
    "ConnectStatsUITests",
    "scripts/ios_screenshots.py",
]
# A capture that stops producing output for this long is stuck (a hung simulator).
STALL_SECONDS = 600


def git(*args: str) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True,
                          text=True).stdout.strip()


def slug(device: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", device.lower()).strip("-")


def resolve_device(name: str) -> str:
    """UDID of the available simulator called `name` (the newest runtime if several)."""
    out = subprocess.run(["xcrun", "simctl", "list", "devices", "available", "--json"],
                         check=True, capture_output=True, text=True).stdout
    found = [(runtime, d["udid"]) for runtime, devices in json.loads(out)["devices"].items()
             for d in devices if d["name"] == name]
    if not found:
        sys.exit(f"error: no available simulator named {name!r} (xcrun simctl list devices available)")
    return sorted(found)[-1][1]


def other_xcodebuild_test() -> str:
    """Another `xcodebuild ... test` running on this Mac, or ''. Two at once fight over
    the simulators and both fail in confusing ways."""
    out = subprocess.run(["pgrep", "-fl", "xcodebuild"], capture_output=True, text=True).stdout
    # `pgrep -fl` prints "<pid> <command line>". This script is never an xcodebuild
    # process, but compare the pid field exactly anyway: a substring match on a short pid
    # could hide a real concurrent run.
    me = str(os.getpid())
    return "\n".join(line for line in out.splitlines()
                     if " test" in line and line.split(maxsplit=1)[0] != me)


def changed_since_capture(out: Path, devices: list[str], appearances: list[str]) -> str | None:
    """Why a capture is needed, or None when the one in `out` is still current."""
    try:
        manifest = json.loads((out / "manifest.json").read_text())
    except (OSError, ValueError):
        return "no previous capture manifest"
    captured = manifest.get("captures", {})
    dirty = git("status", "--porcelain", "--", *CAPTURE_INPUTS)
    for device in devices:
        slot = captured.get(slug(device))
        for appearance in appearances:
            entry = slot.get(appearance) if isinstance(slot, dict) else None
            if not isinstance(entry, dict):
                return f"{device} / {appearance} was not in the last capture"
            if entry.get("dirty"):
                return f"{device} / {appearance} was captured on uncommitted screen changes"
            try:
                diff = git("diff", "--name-only", entry["commit"], "HEAD", "--", *CAPTURE_INPUTS)
            except (KeyError, subprocess.CalledProcessError):
                return f"{device} / {appearance}: its capture commit is unknown here"
            if diff or dirty:
                files = (diff + "\n" + dirty).split()
                return (f"{len(files)} screen input(s) changed since {device} / {appearance} "
                        f"was captured at {entry['commit'][:8]}, e.g. {files[-1]}")
    return None


def write_manifest(out: Path, devices: list[str], appearances: list[str]) -> None:
    """Record what this run captured, per device and appearance, keeping earlier entries.

    Each entry carries its own commit: a partial run (`--device X`) must not drop the
    other devices, nor vouch for them at a commit they weren't shot at.
    """
    out.mkdir(parents=True, exist_ok=True)
    path = out / "manifest.json"
    try:
        captures = json.loads(path.read_text()).get("captures", {})
    except (OSError, ValueError):
        captures = {}
    entry = {
        "commit": git("rev-parse", "HEAD"),
        "dirty": bool(git("status", "--porcelain", "--", *CAPTURE_INPUTS)),
        "captured_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }
    for device in devices:
        slot = captures.get(slug(device))
        slot = slot if isinstance(slot, dict) else {}
        for appearance in appearances:
            slot[appearance] = entry
        captures[slug(device)] = slot
    path.write_text(json.dumps({"captures": captures}, indent=2) + "\n")


def simctl(*args: str) -> None:
    subprocess.run(["xcrun", "simctl", *args], check=True, capture_output=True)


def prepare(udid: str, appearance: str) -> None:
    """Boot, pin the status bar and set the appearance (both persist until reboot).

    Also uninstalls the app, which xcodebuild then reinstalls, so nothing a previous run
    left in the app's defaults reaches the screenshots (the fixture replaces Documents,
    not UserDefaults).
    """
    subprocess.run(["xcrun", "simctl", "boot", udid], capture_output=True)  # already booted is fine
    simctl("bootstatus", udid)
    subprocess.run(["xcrun", "simctl", "uninstall", udid, BUNDLE_ID], capture_output=True)
    simctl("status_bar", udid, "override", "--time", "9:41", "--dataNetwork", "wifi",
           "--wifiMode", "active", "--wifiBars", "3", "--cellularMode", "active",
           "--cellularBars", "4", "--batteryState", "charged", "--batteryLevel", "100")
    simctl("ui", udid, "appearance", appearance)


def run_test(udid: str, bundle: Path, log: Path) -> int:
    """Run the store journey on one simulator; kill it if it stops making progress."""
    cmd = ["xcodebuild", "-project", PROJECT, "-scheme", SCHEME,
           "-destination", f"platform=iOS Simulator,id={udid}",
           "-only-testing", TEST, "-resultBundlePath", str(bundle),
           "-collect-test-diagnostics", "never", "test"]
    env = dict(os.environ, TEST_RUNNER_CS_SCREENSHOTS="1")
    with log.open("w") as out:
        proc = subprocess.Popen(cmd, cwd=ROOT, env=env, stdout=out, stderr=subprocess.STDOUT)
        last_size, last_change = -1, time.time()
        while proc.poll() is None:
            time.sleep(5)
            size = log.stat().st_size
            if size != last_size:
                last_size, last_change = size, time.time()
            elif time.time() - last_change > STALL_SECONDS:
                proc.kill()
                print(f"  no progress for {STALL_SECONDS}s, killed (log: {log})", file=sys.stderr)
                return 1
    return proc.returncode


def png_size(path: Path) -> tuple[int, int]:
    head = path.read_bytes()[:24]
    return int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")


def to_landscape(path: Path) -> None:
    """The iPad app is landscape only, but the simulator's screen capture is the panel's
    portrait buffer with the app drawn sideways: turn it a quarter left (macOS `sips`)."""
    width, height = png_size(path)
    if height > width:
        subprocess.run(["sips", "-r", "270", str(path)], check=True, capture_output=True)


def strip_exif(path: Path) -> None:
    """Drop the PNG's eXIf chunk. The iPad capture carries EXIF Orientation 8 (landscape),
    which `sips -r` keeps after turning the pixels: App Store Connect honours the tag and
    shows the already-landscape screenshot turned a second time. The pixels are the truth."""
    data = path.read_bytes()
    out, i = bytearray(data[:8]), 8
    while i < len(data):
        length = int.from_bytes(data[i:i + 4], "big")
        if data[i + 4:i + 8] != b"eXIf":
            out += data[i:i + 12 + length]
        i += 12 + length
    if len(out) != len(data):
        path.write_bytes(bytes(out))


def export(bundle: Path, dest: Path, landscape: bool = False) -> list[Path]:
    """The named captures (`NN-screen`) from a result bundle, as dest/NN-screen.png."""
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["xcrun", "xcresulttool", "export", "attachments",
                        "--path", str(bundle), "--output-path", tmp], check=True, capture_output=True)
        manifest = json.loads((Path(tmp) / "manifest.json").read_text())
        dest.mkdir(parents=True, exist_ok=True)
        # A screen the journey no longer shoots must not survive from an earlier capture
        # and get uploaded.
        for stale in dest.glob("[0-9][0-9]-*.png"):
            stale.unlink()
        written = []
        for test in manifest:
            for a in test["attachments"]:
                name = a["suggestedHumanReadableName"].split("_")[0]
                if name[:2].isdigit() and a["exportedFileName"].endswith(".png"):
                    out = dest / f"{name}.png"
                    shutil.copy(Path(tmp) / a["exportedFileName"], out)
                    if landscape:
                        to_landscape(out)
                    strip_exif(out)
                    written.append(out)
        return sorted(written)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--device", action="append", help=f"simulator name (repeatable; default {DEFAULT_DEVICES})")
    ap.add_argument("--appearance", action="append", choices=["light", "dark"],
                    help="repeatable; default light")
    ap.add_argument("--out", type=Path, default=ROOT / "build/appstore-screenshots")
    ap.add_argument("--wait", action="store_true",
                    help="queue behind another running `xcodebuild test` instead of exiting 3")
    ap.add_argument("--if-changed", action="store_true",
                    help="skip (exit 0) when no screen input changed since the last capture in --out")
    args = ap.parse_args()
    devices = args.device or DEFAULT_DEVICES
    appearances = args.appearance or ["light"]

    if args.if_changed:
        reason = changed_since_capture(args.out, devices, appearances)
        if reason is None:
            print(f"screenshots in {args.out} are current: nothing on screen changed; skipping")
            return 0
        print(f"capturing: {reason}")

    while (other := other_xcodebuild_test()):
        if not args.wait:
            print(f"another `xcodebuild test` is running, one at a time:\n{other}", file=sys.stderr)
            return 3
        time.sleep(15)

    failed = False
    work = Path(tempfile.mkdtemp(prefix="cs-screenshots-"))
    for device in devices:
        udid = resolve_device(device)
        for appearance in appearances:
            prepare(udid, appearance)
            bundle = work / f"{slug(device)}-{appearance}.xcresult"
            log = work / f"{slug(device)}-{appearance}.log"
            try:
                code = run_test(udid, bundle, log)
            finally:
                simctl("status_bar", udid, "clear")
            dest = args.out / slug(device) / appearance
            shots = export(bundle, dest, landscape=device.startswith("iPad")) if bundle.exists() else []
            expected = set(EXPECTED) - (IPAD_SKIPS if device.startswith("iPad") else set())
            missing = sorted(expected - {s.stem for s in shots})
            print(f"{device} / {appearance}: {len(shots)} screenshots -> {dest}"
                  + (f"  MISSING {missing}" if missing else "")
                  + (f"  (xcodebuild exit {code}, log {log})" if code else ""))
            failed |= code != 0 or bool(missing)
    if failed:
        return 1
    write_manifest(args.out, devices, appearances)
    return 0


if __name__ == "__main__":
    sys.exit(main())
