"""Build the isolated Sliplet PaddleOCR simulator experiment. Private replay requires --compare."""
import argparse
import hashlib
import json
import os
import plistlib
import threading
from pathlib import Path
import shutil
import subprocess as sp
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = Path(__file__).resolve().parent
PADDLE = "5cf92330404ea5860077b488557bdce2268e980e"
ORT = "3a728b75062256951b6e19ce718907cf1a1d4cf0"
MODELS = {
    "small_det": "d218f6fbf0f1c23d2161bd6ac7f5eaa6104fa89955c09290497e31008e2618e4",
    "small_rec": "d267ab077a44a0eedb1ea8f8c542d263f211de8e9d7a029bf9fcfff7e5a88fb1",
    "tiny_det": "ff6ab415b0a6e0c488550f2fb5d5046f1719848df220b2dc21b56402a65bc05d",
    "tiny_rec": "1e13b22717b1edd89d4cde4fda272b6c17d5b505c97c2baea99da1a3a2d54b29",
}
BASE = "https://paddle-model-ecology.bj.bcebos.com/paddlex/official_inference_model/paddle3.0.0/"
FILES = {
    "ort.zip": ("https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.24.3/microsoft.ml.onnxruntime.1.24.3.nupkg",
                "e4ab3b236c1b803e1e7167fe9a75caa1b82a2fd4ae82abbd130937c07517bcdb"),
    "cv.zip": ("https://github.com/yeatse/opencv-spm/releases/download/4.13.0/opencv2.xcframework.zip",
               "41fc3bf0f2af1660e24694a3e05d5c56e5869a133cea7084a7e262d54dd5b675"),
}
for key, digest in MODELS.items():
    name = f"PP-OCRv6_{key}_onnx_infer.tar"
    FILES[name] = (BASE + name, digest)


def fetch(name):
    url, digest = FILES[name]
    path = cache / name
    if not path.is_file():
        if args.offline:
            sys.exit("Missing " + name)
        with tempfile.NamedTemporaryFile(dir=cache) as part:
            sp.run(["curl", "-fsSL", "--retry", "3", url, "-o", part.name], check=True)
            shutil.copyfile(part.name, path)
    sha = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1048576), b""):
            sha.update(chunk)
    if sha.hexdigest() != digest:
        sys.exit("Checksum mismatch: " + name)


def archive(repo, remote, rev, folder, dest):
    checkout = cache / repo
    if not checkout.exists() and not args.offline:
        sp.run(["git", "init", "-q", checkout], check=True)
        sp.run(["git", "-C", checkout, "remote", "add", "origin", "https://github.com/" + remote + ".git"], check=True)
    if not args.offline:
        sp.run(["git", "-C", checkout, "config", "remote.origin.promisor", "true"], check=True)
        sp.run(["git", "-C", checkout, "config", "remote.origin.partialclonefilter", "blob:none"], check=True)
        sp.run(["git", "-C", checkout, "fetch", "--depth=1", "--filter=blob:none", "origin", rev], check=True)
    dest.mkdir()
    with tempfile.TemporaryFile() as f:
        git = ["git", "--no-lazy-fetch"] if args.offline else ["git"]
        sp.run([*git, "-C", checkout, "archive", rev + ":" + folder], stdout=f, check=True)
        f.seek(0)
        sp.run(["tar", "-xf", "-", "-C", dest], stdin=f, check=True)


def build(root, comparison=False):
    lab = root / "lab"
    archive("source", "PaddlePaddle/PaddleOCR", PADDLE, "deploy/ios_demo", lab)
    (root / "ortsrc").mkdir()
    archive("ortsrc", "microsoft/onnxruntime", ORT, "objectivec", root / "ortsrc/objectivec")
    sp.run(["unzip", "-q", cache / "cv.zip", "build/opencv2.xcframework/ios-arm64*",
            "build/opencv2.xcframework/Info.plist"], cwd=root, check=True)
    with (root / "ios.zip").open("wb") as f:
        sp.run(["unzip", "-p", cache / "ort.zip", "runtimes/ios/native/onnxruntime.xcframework.zip"], stdout=f, check=True)
    sp.run(["unzip", "-q", "ios.zip"], cwd=root, check=True)
    shutil.copy(HERE / "SlipletRuntime.podspec", root)
    for file in ["Podfile", "Podfile.lock"]:
        shutil.copy(HERE / file, lab)
    project = lab / "PaddleOCRDemo.xcodeproj/project.pbxproj"
    config = project.read_text().replace("$(PODS_ROOT)/onnxruntime-objc", "$(SRCROOT)/../ortsrc")
    headers = '"$(SRCROOT)/../ortsrc/objectivec/include",'
    project.write_text(config.replace(headers, headers + '\n"$(SRCROOT)/../onnxruntime.xcframework/ios-arm64/onnxruntime.framework/Headers",'))
    sp.run([sys.executable, HERE / "stage.py", lab], check=True)
    sp.run(["pod", "install", "--deployment"], cwd=lab, check=True)
    for size in ("small", "tiny"):
        for role in ("det", "rec"):
            dest = lab / "PaddleOCRDemo/Models" / role
            dest.mkdir(parents=True, exist_ok=True)
            model = cache / f"PP-OCRv6_{size}_{role}_onnx_infer.tar"
            sp.run(["tar", "-xf", model, "--strip-components", "1", "-C", dest], check=True)
        if comparison:
            prepare_runner(lab, root / size, "PaddleOCRDemoTests", "PaddleOCRDemo", "PairedReplay")
            continue
        cmd = ["xcodebuild", "-workspace", "PaddleOCRDemo.xcworkspace", "-scheme", "PaddleOCRDemo",
               "-destination", "platform=iOS Simulator,id=" + args.simulator, "-derivedDataPath", str(root / "dd"),
               "-parallel-testing-enabled", "NO", "-only-testing:PaddleOCRDemoTests/SlipletPaddleTests",
               "IPHONEOS_DEPLOYMENT_TARGET=16.0", "test"]
        result = sp.run(cmd, cwd=lab, stdout=sp.PIPE, stderr=sp.STDOUT, text=True)
        for line in result.stdout.splitlines():
            if "SLIPLET_PROBE" in line or "error:" in line or "Executed " in line:
                print(line[:350], flush=True)
        if result.returncode or f"SLIPLET_PROBE PP-OCRv6_{size}_det PP-OCRv6_{size}_rec" not in result.stdout:
            sys.exit(result.stdout[-1200:])


def prepare_runner(cwd, build_dir, target, scheme, suite):
    print("Building", build_dir.name, flush=True)
    cmd = ["xcodebuild", "build-for-testing", "-scheme", scheme, "-derivedDataPath", str(build_dir),
           "-destination", "platform=iOS Simulator,id=" + args.simulator, "-only-testing:" + target + "/" + suite]
    if target == "PaddleOCRDemoTests":
        cmd.extend(["-workspace", "PaddleOCRDemo.xcworkspace", "IPHONEOS_DEPLOYMENT_TARGET=16.0", "SWIFT_OPTIMIZATION_LEVEL=-O"])
    result = sp.run(cmd, cwd=cwd, stdout=sp.PIPE, stderr=sp.STDOUT, text=True)
    if result.returncode:
        sys.exit("\n".join(x[:250] for x in result.stdout.splitlines() if "error:" in x) or result.stdout[-1000:])


def deliver(path, secret):
    os.mkfifo(path, 0o600)

    def send():
        with path.open("wb") as stream:
            stream.write(secret)

    threading.Thread(target=send, daemon=True).start()


def phase(root, data, name, secret, key, smoke, arms):
    vision = name in ("prepare", "score")
    build_dir = root / ("vision" if vision else name)
    target = "SlipletTests" if vision else "PaddleOCRDemoTests"
    suite = "ReceiptBackupEvaluationTests" if vision else "PairedReplay"
    runner, = (build_dir / "Build/Products").glob("*.xctestrun")
    plan = plistlib.loads(runner.read_bytes())
    env = {"SLIPLET_EVALUATION_ROOT": str(data), "OCR_PHASE": name, "OCR_ARMS": str(arms)} if vision else {
        "OCR_CHANNEL": str(data), "OCR_SIZE": name}
    targets = [t for c in plan.get("TestConfigurations", []) for t in c["TestTargets"] if t["BlueprintName"] == target]
    entry = targets[0] if targets else plan[target]
    entry.setdefault("EnvironmentVariables", {}).update(env)
    runner.write_bytes(plistlib.dumps(plan))
    print("Running", name, flush=True)
    cmd = ["xcodebuild", "test-without-building", "-xctestrun", str(runner),
           "-destination", "platform=iOS Simulator,id=" + args.simulator,
           "-parallel-testing-enabled", "NO", "-only-testing:" + target + "/" + suite]
    for attempt in range(2):
        if vision:
            deliver(data / "password", secret)
        deliver(data / "key", key)
        try:
            result = sp.run(cmd, stdout=sp.PIPE, stderr=sp.STDOUT, text=True, timeout=420)
            break
        except sp.TimeoutExpired:
            if attempt:
                sys.exit("Timed out at " + name)
            print("Retrying", name, flush=True)
        finally:
            for pipe in ["key", "password"]:
                (data / pipe).unlink(missing_ok=True)
    if result.returncode or "Executed " not in result.stdout or "Executed 0 tests" in result.stdout:
        if smoke:
            print(result.stdout[-2200:])
        sys.exit("Comparison stopped at " + name)


def compare(root, archive_path):
    with tempfile.TemporaryDirectory(dir="/private/tmp") as folder:
        data = Path(folder)
        if archive_path is None:
            (data / "smoke").touch()
            secret = b"fictional-probe-password"
        else:
            shutil.copyfile(archive_path, data / "input.slipleteval")
            dialog = 'text returned of (display dialog "Sliplet · Vision / Small / Tiny" default answer "" with hidden answer)'
            response = sp.run(["osascript", "-e", dialog], stdout=sp.PIPE, check=True)
            secret = response.stdout.removesuffix(b"\n")
        key = os.urandom(32)
        smoke = archive_path is None
        confirmed = {}
        for arms, name in enumerate(["vision", "small", "tiny"], 1):
            phase(root, data, "prepare" if arms == 1 else name, secret, key, smoke, arms)
            coverage = json.loads((data / "coverage.json").read_text())
            report = data / "scores.json"
            report.unlink(missing_ok=True)
            phase(root, data, "score", secret, key, smoke, arms)
            scores = json.loads(report.read_text())
            if any(scores.get(k) != v for k, v in confirmed.items()):
                sys.exit("Aggregate scores changed during replay")
            confirmed = scores
            current = {k: v for k, v in scores.items() if k.startswith((name + "_", name + "-"))}
            routes = [name] if arms == 1 else [name, name + "-dual", name + "-selective", name + "-region"]
            if any(sum(v["score"]["attempted"] for k, v in current.items()
                       if k.startswith(route + "_")) != coverage["photos"] for route in routes):
                sys.exit("Coverage mismatch")
            if smoke:
                if any(v["score"]["failures"] for v in current.values()):
                    sys.exit("Synthetic reader failure")
                continue
            if arms == 1:
                print(coverage, flush=True)
            for group, stats in sorted(current.items()):
                counters = stats["score"]
                stats = {k: v for k, v in stats.items() if k != "score"}
                print(group, {**stats, **{k: v for k, v in counters.items() if isinstance(v, int) and v}}, flush=True)
        if smoke:
            print("Synthetic comparison passed", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulator", required=True)
    parser.add_argument("--compare", type=Path, help="Encrypted .slipleteval file, local simulator only")
    parser.add_argument("--compare-smoke", action="store_true")
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--cache", type=Path, default=Path.home() / "Library/Caches/SlipletPaddle")
    args = parser.parse_args()
    if args.compare:
        if args.compare.suffix.lower() != ".slipleteval" or not args.compare.is_file() or args.compare_smoke:
            parser.error("Select an existing .slipleteval file or run --compare-smoke")
        args.offline = True
    cache = args.cache.resolve()
    cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(fetch, FILES))
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory).resolve()
        if args.compare or args.compare_smoke:
            build(root, comparison=True)
            prepare_runner(HERE.parents[1], root / "vision", "SlipletTests", "Sliplet", "ReceiptBackupEvaluationTests")
            compare(root, None)
            if args.compare:
                compare(root, args.compare)
        else:
            build(root)
