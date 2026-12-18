"""Run the five checked development purchases offline. Emit only aggregate metrics."""
import collections
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[1]
PRIVATE = ROOT / "private-receipts"
PIN = "e3c90e1d218f63c7c39c98008e17e8005983c1f6"
SOURCES = """
Domain/ReceiptTags Domain/ReceiptSearch Domain/PurchaseLinks Domain/PurchasePriceComparison
Domain/ReceiptRefundLink Domain/Receipt Domain/ReceiptReview Domain/ReceiptSplit Domain/RecognizedText
Parsing/Parsing Parsing/ReceiptMerchantDirectory Recognition/ReceiptImage Recognition/VisionTextRecognizer
""".split()


def run(*cmd):
    return subprocess.run(cmd, check=True, capture_output=True, text=True).stdout


def check(condition):
    if not condition:
        raise ValueError("audit check failed")


def main():
    os.chdir(ROOT)
    os.umask(0o077)
    check(run("git", "check-ignore", "private-receipts/evaluation/p35-run").strip())
    work = Path(tempfile.mkdtemp(prefix="p35-", dir=PRIVATE / "evaluation"))
    # Recover only the pinned offline scorer and verifier. No private data in Git.
    for folder, files in [("receipt-audit", "Worker.swift audit.py verify.py test_audit.py build.sh"),
                          ("receipt-eval", "evaluate.py")]:
        dest = work / "evaluation" / folder
        dest.mkdir(parents=True)
        for name in files.split():
            path = dest / name
            path.write_text(run("git", "show", f"{PIN}:{path.relative_to(work)}"))
    for name in ("Sliplet", "Sliplet.xcodeproj", "scripts"):
        (work / name).symlink_to(ROOT / name, target_is_directory=True)
    harness = work / "evaluation/receipt-audit"
    worker = harness / "Worker.swift"
    # Record production grouping separately from the historical Python heuristic.
    source = worker.read_text().replace("let status: String", "let rows: [[UUID]]\n    let status: String")
    source = source.replace("let response = AuditResponse(status:",
                            "let response = AuditResponse(rows: ReceiptParser.rows(observations).map { $0.ids }, status:")
    worker.write_text(source)
    run(sys.executable, "-m", "unittest", "discover", "-s", str(harness))
    sys.path.insert(0, str(harness))
    import audit
    import verify
    audit.e.PRIVATE = PRIVATE
    files = [f"Sliplet/{s}.swift" for s in SOURCES]
    audit.SOURCE_FILES = tuple(sorted(set(audit.SOURCE_FILES) | set(files) | {"scripts/recognition-baseline.py"}))
    inputs = {f: audit.e.input_digest(work / f) for f in audit.SOURCE_FILES}
    binary = work / "worker"
    print("Building local worker", flush=True)
    run("xcrun", "swiftc", "-O", "-parse-as-library", "-o", str(binary), str(worker), *files)
    evidence = PRIVATE / "evaluation"
    args = SimpleNamespace(worker=binary, run=work / "capture", archived=evidence / "real-final",
                           labels=evidence / "real-v1/ground-truth.json")
    print("Scoring frozen and fresh OCR", flush=True)
    audit.run(args)
    verify.verify(args.run, args.archived, args.labels)
    report = json.loads((args.run / "aggregate.json").read_text())
    check(report["source_sha256"] == inputs and report["checked_purchases"] == 5)
    causes = collections.Counter()
    checks = collections.Counter()
    times = collections.defaultdict(list)
    for folder in ("current", "frozen-swift"):
        paths = list((args.run / folder).glob("*.json"))
        check(len(paths) == (10 if folder == "current" else 5))
        for path in paths:
            result = json.loads(path.read_text())
            observations = {o["id"]: o["text"] for o in result["observations"]}
            check(len(observations) == len(result["observations"]))
            check(sorted(i for row in result["rows"] for i in row) == sorted(observations))
            for line in result["parsed"]["lines"]:
                check(line["sourceLineIDs"] and set(line["sourceLineIDs"]) <= observations.keys())
            if folder == "current":
                for stage in ("decodeMS", "ocrMS", "parserMS", "processWallMS"):
                    times[stage].append(result[stage])
            if not path.name.endswith("-pass1.json"):
                continue
            filename = path.name[:-len("-pass1.json")] + ".json"
            ref = json.loads((args.run / "scores" / filename).read_text())
            frozen = json.loads((args.run / "frozen-swift" / filename).read_text())
            checks["same_as_frozen"] += int(audit.stable_response(result) == audit.stable_response(frozen))
            total = ref["expected"]["total"]
            if total is not None and ref["receipt"]["total"] != total:
                checks["missing_total" if ref["receipt"]["total"] is None else "wrong_total"] += 1
                checks["total_token_present"] += int(any(audit.money_in(t, total) for t in observations.values()))
            rows = [" ".join(observations[i] for i in row) for row in result["rows"]]
            pairs, extras = audit.match_lines(ref["receipt"], ref["expected"])
            # Coincident amounts flag possible description mismatches, never matches.
            for _, extra in extras:
                checks["extra_" + extra["kind"]] += 1
                checks["extra_amount_overlap"] += int(any(
                    not match and line["kind"] == extra["kind"] and line["amount"] == extra["amount"]
                    for _, line, match in pairs))
            for _, line, found in pairs:
                if found and found[1]["amount"] == line["amount"]:
                    continue
                if not found:
                    checks["missing_" + line["kind"]] += 1
                names = [r for r in rows if audit.e.norm(line["description"]) in audit.e.norm(r)]
                amounts = [r for r in rows if audit.money_in(r, line["amount"])]
                category = ("same_row" if set(names).intersection(amounts) else
                            "different_rows" if names and amounts else
                            "name_only" if names else "amount_only" if amounts else "neither")
                causes[category] += 1
    for key in ("production_swift_frozen_ocr", "production_swift_fresh_ocr"):
        print(key, json.dumps(report[key]["all"], sort_keys=True))
    print("Diagnostics", dict(checks))
    for stage, values in times.items():
        print(stage, "median/max", round(statistics.median(values)), round(max(values)),
              "over 2 seconds", sum(v > 2000 for v in values))
    print("Repeat matches", report["equal_successful_repeat_pairs"], "production row clues", dict(causes))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        sys.exit(f"Local baseline stopped ({type(error).__name__}). Private diagnostics withheld.")
