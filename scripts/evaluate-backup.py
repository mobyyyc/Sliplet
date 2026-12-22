#!/usr/bin/env python3
"""Local simulator replay. Use --smoke or pass one .slipleteval or .slipletbackup. Only aggregate results leave staging."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import threading

SUITE = "SlipletTests/ReceiptBackupEvaluationTests"


def run(root, args):
    destination = "platform=iOS Simulator,id=" + args.simulator
    build = root / "build"
    common = ["-destination", destination, "-only-testing:" + SUITE, "-parallel-testing-enabled", "NO"]

    def xcode(*flags):
        with (root / "xcode.log").open("wb") as log:
            result = subprocess.run(["xcodebuild", *flags, *common], stdout=log, stderr=log)
        if result.returncode:
            if args.smoke:
                print((root / "xcode.log").read_text(errors="replace")[-2000:])
            raise SystemExit("Evaluation failed at " + flags[0] + ". Check simulator, archive and password.")

    xcode("build-for-testing", "-scheme", "Sliplet", "-derivedDataPath", str(build))
    runner, = (build / "Build/Products").glob("*.xctestrun")
    plan = plistlib.loads(runner.read_bytes())
    plan["SlipletTests"].setdefault("EnvironmentVariables", {})["SLIPLET_EVALUATION_ROOT"] = str(root)
    runner.write_bytes(plistlib.dumps(plan))
    if args.total_comparison:
        (root / "totals").touch()
    if args.vision_scales:
        (root / "scales").touch()
    if args.apple_comparison:
        (root / "apple").touch()
    if args.smoke:
        (root / "smoke").touch()
        password = b"fictional-smoke-password"
    else:
        shutil.copyfile(args.archive, root / ("input" + args.archive.suffix.lower()))
        dialog = 'text returned of (display dialog "Sliplet · Local backup evaluation" default answer "" with hidden answer)'
        result = subprocess.run(["osascript", "-e", dialog], stdout=subprocess.PIPE)
        if result.returncode or not result.stdout.rstrip(b"\n"):
            raise SystemExit("Cancelled.")
        password = result.stdout.removesuffix(b"\n")
    pipe = root / "password"
    os.mkfifo(pipe, 0o600)

    def deliver():
        with pipe.open("wb") as stream:
            stream.write(password)

    threading.Thread(target=deliver, daemon=True).start()
    xcode("test-without-building", "-xctestrun", str(runner))
    report = json.loads((root / "report.json").read_bytes())
    if args.apple_comparison or args.vision_scales or args.total_comparison:
        routes = report["routes"]
        if (args.apple_comparison and not report["modelAvailable"]) or not routes:
            raise SystemExit("No local model or eligible photos for comparison.")
        names = ("vision", "existing", "items")
        if args.vision_scales:
            names = [mode + suffix for mode in ("vision", "contrast", "reduced", "tiles")
                     for suffix in ("", "-rows")]
        if args.total_comparison:
            names = ("before", "after")
        for group in ("_checked", "_other"):
            counts = [routes.get(route + group, {}).get("score", {}).get("attempted", 0)
                      for route in names]
            if len(set(counts)) != 1:
                raise SystemExit("Incomplete paired comparison.")
        report.pop("reviewed")
        report.pop("finishedWithoutCheck")
    print(json.dumps(report, indent=2, sort_keys=True))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", nargs="?", type=Path)
    comparison = parser.add_mutually_exclusive_group()
    comparison.add_argument("--total-comparison", action="store_true", help="Compare total matching on shared Vision lines")
    comparison.add_argument("--vision-scales", action="store_true", help="Compare Vision rendering and row geometry")
    comparison.add_argument("--apple-comparison", action="store_true", help="Pair Vision with independent local Apple model policies")
    parser.add_argument("--smoke", action="store_true")
    parser.add_argument("--simulator", required=True, help="iOS Simulator UDID")
    options = parser.parse_args()
    if options.smoke == bool(options.archive):
        parser.error("Specify exactly one archive or --smoke")
    if options.archive:
        options.archive = options.archive.resolve(strict=True)
        if options.archive.suffix.lower() not in (".slipleteval", ".slipletbackup"):
            parser.error("Select a .slipleteval or .slipletbackup file")
    os.chdir(Path(__file__).resolve().parents[1])
    with tempfile.TemporaryDirectory(dir="/private/tmp") as directory:
        run(Path(directory), options)
