"""Build the isolated Sliplet PaddleOCR simulator experiment. Never reads wallet data."""
import argparse
import hashlib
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


def build(root):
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


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulator", required=True)
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--cache", type=Path, default=Path.home() / "Library/Caches/SlipletPaddle")
    args = parser.parse_args()
    cache = args.cache.resolve()
    cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(fetch, FILES))
    with tempfile.TemporaryDirectory() as directory:
        build(Path(directory).resolve())
