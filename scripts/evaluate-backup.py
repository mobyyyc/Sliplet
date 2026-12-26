#!/usr/bin/env python3
"""Local simulator replay. Use --smoke or pass one .slipleteval or .slipletbackup. Only aggregate results leave staging."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import threading

SUITE = "SlipletTests/ReceiptBackupEvaluationTests"


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def local_path(archive):
    folder = Path.home() / "Library/Application Support/SlipletEvaluation"
    return folder / (digest(archive) + ".slipletplain")


def publish(source, target):
    target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as staging:
        temp = Path(staging) / "copy.slipletplain"
        shutil.copyfile(source, temp)
        temp.chmod(0o600)
        if digest(temp) != digest(source):
            raise SystemExit("Local copy verification failed.")
        os.link(temp, target)


def run(root, args):
    destination = "platform=iOS Simulator,id=" + args.simulator
    build = root / "build"
    common = ["-destination", destination, "-only-testing:" + SUITE, "-parallel-testing-enabled", "NO"]

    if args.item_comparison or args.fiscal_comparison:
        (root / "source").mkdir(mode=0o700)
        (root / "source" / ("fiscal" if args.fiscal_comparison else "items")).touch()
        if args.fiscal_comparison:
            common.append("-only-testing:SlipletTests/ReceiptCurrencyContextTests")
        common.extend("-only-testing:SlipletTests/" + suite for suite in
                      ("ReceiptPurchaseAssemblyTests", "ReceiptRetailerParserTests", "ReceiptSummaryParserTests", "ReceiptModelTests"))
    if args.resolver_comparison:
        (root / "source").mkdir(mode=0o700)
        (root / "source" / "resolver").touch()
        common.extend("-only-testing:SlipletTests/" + suite for suite in
                      ("ReceiptFocusedGuidanceTests", "ReceiptAssistedReadingTests", "ReceiptSummaryParserTests"))
    if args.source_replay:
        common.extend("-only-testing:SlipletTests/" + suite for suite in
                      ("ReceiptSourceSnapshotTests", "FrozenReceiptSourceTests", "ReceiptPhotoPreprocessorTests"))
        (root / "source").mkdir(mode=0o700)
    if args.resolution:
        common.append("-only-testing:SlipletTests/VisionScaleReplayTests")
        (root / "resolution").touch()
    if args.line_controls:
        common.append("-only-testing:SlipletTests/LineControlTests")
        (root / "line-controls").touch()
    if args.verified_lines:
        shutil.copyfile(args.verified_lines, root / "verified.json")
    if args.trace_stages:
        common.append("-only-testing:SlipletTests/RecognitionTraceTests")
        (root / "trace").touch()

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
    if args.audit_totals:
        (root / "audit").touch()
    if args.total_regions:
        (root / "regions").touch()
    if args.total_geometry:
        (root / "geometry").touch()
    if args.total_comparison:
        (root / "totals").touch()
    if args.vision_scales:
        (root / "scales").touch()
    if args.vision_text_model:
        (root / "text-model").touch()
    if args.direct_photo:
        (root / "direct").touch()
    if args.documents:
        (root / "documents").touch()
    if args.apple_comparison:
        (root / "apple").touch()
    password = None
    local = root / "input.slipletplain"
    if args.make_local_copy:
        (root / "unpack").touch()
    if args.smoke:
        (root / "smoke").touch()
        password = b"fictional-smoke-password"
    else:
        archive = args.archive
        if archive.suffix.lower() == ".slipleteval":
            target = local_path(archive)
            if target.is_file():
                if args.make_local_copy:
                    raise SystemExit("Local copy already exists.")
                archive = target
        if archive.suffix.lower() == ".slipletplain":
            shutil.copyfile(archive, local)
        else:
            staged = root / ("input" + archive.suffix.lower())
            shutil.copyfile(archive, staged)
            if args.make_local_copy and local_path(staged) != target:
                raise SystemExit("Archive changed during copy.")
            title = "Sliplet · Create local plaintext copy" if args.make_local_copy else "Sliplet · Local backup evaluation"
            dialog = f'text returned of (display dialog "{title}" default answer "" with hidden answer)'
            result = subprocess.run(["osascript", "-e", dialog], stdout=subprocess.PIPE)
            if result.returncode or not result.stdout.rstrip(b"\n"):
                raise SystemExit("Cancelled.")
            password = result.stdout.removesuffix(b"\n")
    if password is not None:
        pipe = root / "password"
        os.mkfifo(pipe, 0o600)

        def deliver():
            with pipe.open("wb") as stream:
                stream.write(password)

        threading.Thread(target=deliver, daemon=True).start()
    xcode("test-without-building", "-xctestrun", str(runner))
    report = json.loads((root / "report.json").read_bytes())
    if args.source_replay:
        (root / "source" / "replay").touch()
        if password is not None:
            threading.Thread(target=deliver, daemon=True).start()
        xcode("test-without-building", "-xctestrun", str(runner))
        replay = json.loads((root / "report.json").read_bytes())
        count = report["audit"].pop("visionCalls", 0)
        if (not count or replay["audit"].pop("verified", 0) != count
                or report["audit"] != replay["audit"]
                or report["audit"]["linkedTokens"] != report["audit"]["sourceTokens"]
                or sum(v["score"]["attempted"] for v in report["routes"].values()) != count
                or report["routes"].keys() != replay["routes"].keys()):
            raise SystemExit("Incomplete source replay.")
        for key, route in report["routes"].items():
            if route["score"] != replay["routes"][key]["score"]:
                raise SystemExit("Source replay score changed.")
        report = dict(audit=report["audit"], captured=count, verified=count,
                      native=report["routes"], replay=replay["routes"])
    if args.make_local_copy:
        if not args.smoke:
            publish(local, target)
        else:
            (root / "unpack").unlink()
            (root / "smoke").unlink()
            (root / "input.slipleteval").unlink()
            (root / "password").unlink()
            (root / "totals").touch()
            xcode("test-without-building", "-xctestrun", str(runner))
            replay = json.loads((root / "report.json").read_bytes())
            if replay["routes"]["after_checked"]["score"]["attempted"] != 1:
                raise SystemExit("Plaintext replay failed.")
    if args.trace_stages:
        for key in ("trace_checked", "trace_other"):
            score = report["routes"].get(key, {}).get("score", {})
            events = score.get("events", {})
            def count(prefix):
                return sum(value for name, value in events.items() if name.startswith(prefix))
            if args.line_controls and (count("anchor.") != score.get("expectedItems", 0)
                    or events.get("anchor.located", 0) != events.get("kept.attempted", 0) + events.get("missed.attempted", 0)):
                raise SystemExit("Incomplete line controls.")
            if (count("item.") != score.get("expectedItems", 0)
                    or count("total.") != score.get("attempted", 0)
                    or count("extra.") + score.get("correctItems", 0) != score.get("predictedItems", 0)):
                raise SystemExit("Incomplete stage trace.")
        if not report["routes"]:
            raise SystemExit("No eligible photos for stage trace.")
        report.pop("reviewed")
        report.pop("finishedWithoutCheck")
    if args.resolver_comparison or args.fiscal_comparison or args.item_comparison or args.resolution or args.vision_text_model or args.direct_photo or args.documents or args.apple_comparison or args.vision_scales or args.total_comparison or args.total_regions:
        routes = report["routes"]
        if (args.apple_comparison and not report["modelAvailable"]) or not routes:
            raise SystemExit("No local model or eligible photos for comparison.")
        names = ("vision", "existing", "items")
        if args.resolver_comparison:
            names = ("base", "first", "afm", "fill")
            if not report["modelAvailable"] or report["audit"].get("calls", 0) <= report["audit"].get("errors", 0):
                raise SystemExit("No AFM comparison completed.")
        if args.item_comparison or args.fiscal_comparison:
            names = ("legacy", "linked")
            if sum(v["score"]["attempted"] for k, v in routes.items() if k.startswith("legacy_")) != report["audit"].get("visionCalls", 0):
                raise SystemExit("Missing native read.")
        if args.resolution:
            names = ("native", "replay", "two", "four")
        if args.vision_text_model:
            names = ("vision", "text")
        if args.direct_photo:
            names = ("direct",)
        if args.documents:
            names = ("vision", "document", "document-rows", "production")
        if args.vision_scales:
            names = [mode + suffix for mode in ("vision", "contrast", "reduced", "tiles")
                     for suffix in ("", "-rows")]
        if args.total_comparison:
            names = ("before", "after")
        if args.total_regions:
            names = ("vision", "original", "contrast", "footer", "original-review", "contrast-review")
        for group in ("_checked", "_other"):
            counts = [routes.get(route + group, {}).get("score", {}).get("attempted", 0)
                      for route in names]
            if len(set(counts)) != 1:
                raise SystemExit("Incomplete paired comparison.")
            if args.resolution and counts[0]:
                baseline = routes["replay" + group]["score"]
                for name, seams in zip(names, (0, 0, 1, 3)):
                    score = routes[name + group]["score"]
                    events = score["events"]
                    if (score["failures"] or score["expectedItems"] != baseline["expectedItems"]
                            or events.get("seams", 0) != seams * counts[0]
                            or score["correctItems"] - baseline["correctItems"]
                            != events.get("gained", 0) - events.get("lost", 0)):
                        raise SystemExit("Inconsistent resolution probe.")
        report.pop("reviewed")
        report.pop("finishedWithoutCheck")
    if args.audit_totals:
        groups = (report["reviewed"], report["finishedWithoutCheck"])
        if sum(report["audit"].values()) != sum(g["totals"] - g["correctTotals"] for g in groups):
            raise SystemExit("Incomplete total audit.")
    print(json.dumps(report, indent=2, sort_keys=True))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", nargs="?", type=Path)
    comparison = parser.add_mutually_exclusive_group()
    comparison.add_argument("--make-local-copy", action="store_true",
                            help="Store a plaintext evaluation copy under this Mac account for future runs")
    comparison.add_argument("--audit-totals", action="store_true", help="Audit failed totals locally using fixed diagnostic categories")
    comparison.add_argument("--total-regions", action="store_true", help="Compare high-resolution total crops")
    comparison.add_argument("--total-geometry", action="store_true", help="Compare tilted total pairing on shared Vision lines")
    comparison.add_argument("--total-comparison", action="store_true", help="Compare total matching on shared Vision lines")
    comparison.add_argument("--resolver-comparison", action="store_true", help="Compare AFM ID selection with identical local evidence")
    comparison.add_argument("--fiscal-comparison", action="store_true", help="Compare summary roles and currency on shared native Vision reads")
    comparison.add_argument("--item-comparison", action="store_true", help="Compare purchase links on shared native Vision observations")
    comparison.add_argument("--source-replay", action="store_true", help="Freeze native reads and verify a second run without OCR")
    comparison.add_argument("--resolution", action="store_true", help="Pair native Vision pixels with PNG replay and two or four tiles")
    comparison.add_argument("--line-controls", action="store_true", help="Probe isolated parser rows and original line crops")
    comparison.add_argument("--trace-stages", action="store_true", help="Audit Vision evidence through review without model calls")
    comparison.add_argument("--vision-text-model", action="store_true", help="AFM 3 Core Advanced with Vision text and coordinates only")
    comparison.add_argument("--direct-photo", action="store_true", help="AFM 3 Core Advanced original photo only")
    comparison.add_argument("--documents", action="store_true", help="Compare text Vision with document lines and table hints")
    comparison.add_argument("--vision-scales", action="store_true", help="Compare Vision rendering and row geometry")
    comparison.add_argument("--apple-comparison", action="store_true", help="Pair Vision with independent local Apple model policies")
    parser.add_argument("--verified-lines", type=Path, help="Private hand-transcribed JSON for --line-controls or --resolution")
    parser.add_argument("--smoke", action="store_true")
    parser.add_argument("--simulator", required=True, help="iOS Simulator UDID")
    options = parser.parse_args()
    if options.verified_lines and (not (options.line_controls or options.resolution) or options.smoke):
        parser.error("--verified-lines requires --line-controls or --resolution and an archive")
    if options.line_controls:
        options.trace_stages = True
    if options.total_geometry:
        options.total_comparison = True
    if options.smoke == bool(options.archive):
        parser.error("Specify exactly one archive or --smoke")
    if options.archive:
        options.archive = options.archive.resolve(strict=True)
        if options.make_local_copy and options.archive.suffix.lower() != ".slipleteval":
            parser.error("Only .slipleteval exports can be unpacked.")
        if options.archive.suffix.lower() not in (".slipleteval", ".slipletbackup", ".slipletplain"):
            parser.error("Select a .slipleteval or .slipletbackup file")
    os.chdir(Path(__file__).resolve().parents[1])
    with tempfile.TemporaryDirectory(dir="/private/tmp") as directory:
        run(Path(directory), options)
