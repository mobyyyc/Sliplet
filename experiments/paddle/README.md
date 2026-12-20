# Sliplet PaddleOCR simulator probe

Run from the repository root with Xcode selected, Python 3.9+, Git with partial clone
and --no-lazy-fetch, and CocoaPods (tested with 1.17.0). Use a dedicated simulator.
The Xcode test host is the upstream demo with a blank root view, built in a temporary
directory. No Sliplet target, keychain, database or receipt file is opened.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun simctl list devices booted
python3 experiments/paddle/run.py --simulator "$SIMULATOR_UDID"
python3 experiments/paddle/run.py --offline --simulator "$SIMULATOR_UDID"
```

Set SIMULATOR_UDID from the device list. The first run needs network for pinned sources,
binary archives, CocoaPods specs and Yams. Archives and partial Git clones are cached
under ~/Library/Caches/SlipletPaddle. Use a separate --cache directory for parallel runs.
A mismatched archive stops setup. Delete only the indicated cached file before retrying.
Offline mode skips archive downloads and Git fetches and requires a warm CocoaPods cache.
It does not disable the Mac's network. Inference uses bundled models and CPU sessions.

The runner builds each preset in turn and checks both model names in the test output.
The synthetic test checks a heading, total label and amount, Chinese and accented French
tokens and vertical placement. Geometry tests use supplied inverse transforms in top-left
pixel space. Caller responsibilities include EXIF orientation and providing the inverse
of any preprocessing. Quadrilaterals stay in prepared pixels. ReceiptOCRBox uses original
oriented normalized lower-left coordinates. The staging script copies the current Sliplet
types and inserts cancellation and allocation guards into a disposable upstream source tree.

Limits are 4096 pixels per side, 500 boxes and 64 MiB of retained crop storage. These
are not peak memory measurements. Background cancellation uses a simulated notification.
A running native kernel may finish before cancellation is observed. No latency or accuracy
comparison can be inferred from the synthetic XCTest durations.

## Dependency review

- [PaddleOCR iOS example](https://github.com/PaddlePaddle/PaddleOCR/tree/5cf92330404ea5860077b488557bdce2268e980e/deploy/ios_demo)
  uses Apache-2.0. Its NOTICE covers bundled Clipper (BSL-1.0). Model tar checksums
  cover both ONNX bytes and inference.yml including the recognition dictionary.
- [ONNX Runtime](https://github.com/microsoft/onnxruntime/tree/v1.24.3) is MIT with
  ThirdPartyNotices.txt. The Microsoft.ML.OnnxRuntime NuGet archive supplies the iOS
  XCFramework. Objective-C sources use the matching Git revision. This avoids the
  unavailable CocoaPods binary host without bypassing TLS verification.
- [OpenCV 4.13.0](https://github.com/yeatse/opencv-spm/tree/4.13.0) uses an arm64
  simulator-capable XCFramework verified against the package checksum. OpenCV is
  Apache-2.0 with additional third-party notices. Yams 5.0.6 is MIT.
- Local evaluation only. Before distribution verify weight and dictionary licensing,
  collect binary and transitive notices, and include all required attribution.
