# Sliplet PaddleOCR simulator probe

Run from the repository root with Xcode selected, Python 3.9+, Git with partial clone
and --no-lazy-fetch, and CocoaPods (tested with 1.17.0). Use a dedicated simulator.
The Xcode test host is the upstream demo with a blank root view, built in a temporary
directory. The default probe uses synthetic data and does not launch Sliplet.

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

## Paired simulator replay

Warm the cache with the default probe first. The comparison also builds SlipletTests.
Use a dedicated simulator and keep the encrypted export outside source control.

```sh
python3 experiments/paddle/run.py --offline --simulator "$SIMULATOR_UDID" --compare-smoke
caffeinate -i python3 -u experiments/paddle/run.py --simulator "$SIMULATOR_UDID" --compare "$ARCHIVE"
```

Private replay forces offline dependency setup and runs the synthetic comparison before
asking for the export password in a local hidden dialog. Only the Sliplet test host
receives the password. The hosts exchange authenticated encrypted images and OCR
observations in a per-run temporary directory. Named pipes carry secrets. A timeout
retries the stage once, reusing complete Paddle observations within that run.
Redirect stdout locally for incremental aggregate results. Exiting removes temporary
files during normal cleanup. A new invocation starts fresh.

Each finished, byte-distinct photo is prepared once, oriented and rendered as sRGB
PNG with a 4096 pixel long-side cap. The same pixels feed single-pass Vision and
both PP-OCRv6 detector/recognizer pairs. No AI enrichment or adaptive OCR retries run.
All observations go through the same Sliplet parser and draft currency handling.
Check photos and exclusions first. Groups ending in checked and other are disjoint.
Missing counters default to zero. Wrong totals equal totals minus correctTotals and
missingTotal. Item matching consumes each exact normalized printed name and signed
amount pair once. Micro precision and recall divide correctItems by predictedItems and
expectedItems respectively. Paired wins and losses compare correct totals or the count
of exact items on each photo against Vision. Evidence hits are diagnostic only.

The comparison builds the Paddle hosts with Swift optimization enabled. The staged
demo extracts one BGR buffer per page and passes that same data to each OpenCV crop.
This avoids repeating full-page conversion for every detected region. Model weights,
detection and recognition parameters and the perspective transform are unchanged.
The runner checks earlier aggregates on each rescore. This checks scoring consistency,
not inference repeatability.

## P35-15 hybrid policies

The paired runner also emits three policy groups per Paddle preset. Each starts
with Vision. No reference fields participate in routing. A single unresolved
TOTAL row takes precedence over the first unassigned price in the right column.
The band spans the page width and seven row heights, clamped to 8–22% of page
height before integral pixel rounding and edge clipping.

- region runs Paddle on the band only, skipping pages with no anchor.
- selective uses the same trigger but rereads the entire page.
- dual always rereads the entire page as an experimental control.

Full-page secondary reads can supply missing merchant and date fields subject
to ambiguity checks. The region policy never reads a header from a crop.
Money requires a unique aligned row, no conflicting currency and either an
empty printed total label or an exact standalone price. Source boxes for
recovered rows are projected to the original oriented photo and kept in the
encrypted session. Disagreements are counted, with Vision values retained.

Timing fields medianMS, meanMS and p95MS cover **all photos in a route** and
are repeated in both label groups. Do not sum them. Other counters are additive.
The runner measures individual reader calls including fresh Paddle session
creation, alternating crop/full order by image index. Hybrid times sum the
calls that policy would use per photo before computing percentiles. They omit
shared preprocessing, crop construction, parsing, merge, review, storage and
test transport. Each preset runs separately on simulator CPU. No phone latency,
warm model reuse or concurrent inference is measured.
