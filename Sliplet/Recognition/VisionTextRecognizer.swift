import Foundation
import Vision
import ImageIO

struct OCRResult: Sendable {
    let lines: [ReceiptOCRLine]
    let revision: Int
    var readingEvidence: ReceiptReadingEvidence? = nil
}

/// The request can be cancelled from the main actor while Vision runs off the UI thread.
final class ReceiptRecognitionJob: @unchecked Sendable {
    private let lock = NSLock()
    private var request: VNRecognizeTextRequest?
    private var cancelled = false
    func cancel() {
        lock.lock(); cancelled = true; let request = request; lock.unlock()
        request?.cancel()
    }
    private func checkCancellation() throws {
        lock.lock(); let stopped = cancelled; lock.unlock()
        if stopped || Task.isCancelled { throw CancellationError() }
    }
    /// Photo imports check near-miss headers. Broader retry triggers remain lab-only.
    func run(_ image: ReceiptImage, adaptive: Bool = false, pixels: CGImage? = nil,
             checkMerchant: Bool = false, reader: ((Bool, TimeInterval?) throws -> OCRResult)? = nil) throws -> OCRResult {
        try checkCancellation()
        let start = ProcessInfo.processInfo.systemUptime
        let baseline = try reader?(false, nil) ?? recognize(image, pixels: pixels, correction: false, timeout: nil)
        try checkCancellation()
        guard adaptive || (checkMerchant && ReceiptAdaptiveReading.hasRetryTarget(baseline)) else { return baseline }
        let pass = ReceiptReadingPass(lines: baseline.lines, revision: baseline.revision, usesLanguageCorrection: false)
        // Never allow optional extra evidence to make a previously usable import unsavable.
        guard (try? pass.validate()) != nil else { return baseline }
        func result(_ outcome: ReceiptReadingEvidence.Outcome, _ candidate: OCRResult? = nil) -> OCRResult {
            let corrected = candidate.map { ReceiptReadingPass(lines: $0.lines, revision: $0.revision, usesLanguageCorrection: true) }
            let evidence = ReceiptReadingEvidence(baseline: pass, corrected: corrected, outcome: outcome)
            return OCRResult(lines: evidence.selected.lines, revision: evidence.selected.revision, readingEvidence: evidence)
        }
        let parsed = ReceiptParser.parse(baseline.lines)
        let uncertain = parsed.total == nil || parsed.lines.isEmpty || parsed.issues.contains {
            ["unpaired_amount", "item_amount_ambiguous", "amount_unparsed_check_source", "unpriced_source_row"].contains($0.code)
        }
        if !adaptive {
            guard parsed.merchant == nil, !parsed.issues.contains(where: {
                ["merchant_conflicting", "currency_conflicting", "geometry_incomplete"].contains($0.code)
            }) else { return baseline }
        } else if !uncertain { return result(.notNeeded) }
        guard ProcessInfo.processInfo.systemUptime - start <= 1.2,
              Int64(pixels?.width ?? image.pixelWidth) * Int64(pixels?.height ?? image.pixelHeight) <= 20_000_000 else { return result(.budgetExceeded) }
        try checkCancellation()
        do {
            let retryStart = ProcessInfo.processInfo.systemUptime
            let candidate = try reader?(true, 1.25) ?? recognize(image, pixels: pixels, correction: true, timeout: 1.25)
            try checkCancellation()
            guard ProcessInfo.processInfo.systemUptime - retryStart <= 1.25 else { throw ReceiptReadingFailure.timedOut }
            let candidatePass = ReceiptReadingPass(lines: candidate.lines, revision: candidate.revision, usesLanguageCorrection: true)
            try candidatePass.validate()
            let outcome: ReceiptReadingEvidence.Outcome = ReceiptAdaptiveReading.shouldSelect(baseline: baseline, corrected: candidate, parsed: parsed) ? .correctionSelected : .baselineRetained
            try checkCancellation()
            let output = result(outcome, candidate)
            try output.readingEvidence?.validate(selectedLines: output.lines)
            return output
        } catch {
            // User/session cancellation always wins over candidate timeout or failure.
            try checkCancellation()
            if error is CancellationError { throw error }
            return result(error is ReceiptReadingFailure ? .timedOut : .failed)
        }
    }
    private func recognize(_ image: ReceiptImage, pixels: CGImage?, correction: Bool, timeout: TimeInterval?) throws -> OCRResult {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = correction
        let supported = try request.supportedRecognitionLanguages()
        request.recognitionLanguages = ["en-US", "fr-FR", "zh-Hans", "zh-Hant"].filter(supported.contains)
        lock.lock()
        let stopped = cancelled
        if !stopped { self.request = request }
        lock.unlock()
        guard !stopped else { throw CancellationError() }
        defer { lock.lock(); self.request = nil; lock.unlock() }
        let handler: VNImageRequestHandler
        if let pixels {
            handler = VNImageRequestHandler(cgImage: pixels, orientation: .up)
        } else {
            guard let source = CGImageSourceCreateWithData(image.bytes as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else {
                throw ImportFailure.unsupportedImage
            }
            handler = VNImageRequestHandler(cgImage: cgImage, orientation: image.orientation)
        }
        let deadline = timeout.map { ReceiptReadingDeadline(request: request, seconds: $0) }
        defer { deadline?.finish() }
        do { try handler.perform([request]) }
        catch {
            try checkCancellation()
            if deadline?.expired == true { throw ReceiptReadingFailure.timedOut }
            throw error
        }
        try checkCancellation()
        if deadline?.expired == true { throw ReceiptReadingFailure.timedOut }
        let lines = (request.results ?? []).compactMap { observation -> ReceiptOCRLine? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = Self.visibleBox(observation.boundingBox)
            return ReceiptOCRLine(id: UUID(), text: candidate.string, engineConfidence: candidate.confidence, boundingBox: box)
        }
        return OCRResult(lines: lines, revision: request.revision)
    }

    /// Clip both edges. Moving the origin alone inflates partially visible rows.
    static func visibleBox(_ bounds: CGRect) -> ReceiptOCRBox? {
        let clipped = bounds.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !clipped.isEmpty else { return nil }
        return try? ReceiptOCRBox(x: clipped.minX, y: clipped.minY, width: min(clipped.width, 1 - clipped.minX),
                                  height: min(clipped.height, 1 - clipped.minY))
    }
}

/// T01's synthetic recognition boundary remains available for diagnostics.
actor VisionTextRecognizer {
    func recognize(imageData: Data) throws -> RecognizedText {
        let result = try ReceiptRecognitionJob().run(ReceiptImage.decode(imageData))
        return RecognizedText(lines: result.lines.map(\.text))
    }
}


enum ReceiptReadingFailure: Error { case timedOut }

/// Thread-safe, request-specific deadline; a late timer can never cancel the next pass.
private final class ReceiptReadingDeadline: @unchecked Sendable {
    private let lock = NSLock()
    private let request: VNRecognizeTextRequest
    private var finished = false
    private var timedOut = false
    var expired: Bool { lock.lock(); defer { lock.unlock() }; return timedOut }
    init(request: VNRecognizeTextRequest, seconds: TimeInterval) {
        self.request = request
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            self.lock.lock(); defer { self.lock.unlock() }
            guard !self.finished else { return }
            self.timedOut = true; self.request.cancel()
        }
    }
    func finish() { lock.lock(); finished = true; lock.unlock() }
}

enum ReceiptAdaptiveReading {
    static func hasRetryTarget(_ baseline: OCRResult) -> Bool {
        guard baseline.lines.prefix(12).contains(where: { ReceiptMerchantDirectory.retryTarget($0.text) != nil }) else { return false }
        let headings = ReceiptParser.merchantHeadingCandidates(from: baseline.lines)
        return headings.filter { ReceiptMerchantDirectory.retryTarget($0.text) != nil }.count == 1
    }

    /// A second pass may identify one missing merchant. It must preserve all
    /// financial text, line order, source associations and discount ownership.
    static func shouldSelect(baseline: OCRResult, corrected: OCRResult, parsed: ParsedReceipt? = nil) -> Bool {
        guard baseline.revision == corrected.revision, baseline.lines.count == corrected.lines.count,
              Set(baseline.lines.map(\.id)).count == baseline.lines.count,
              Set(corrected.lines.map(\.id)).count == corrected.lines.count else { return false }
        var changed: UUID?
        for (a, b) in zip(baseline.lines, corrected.lines) {
            guard let x = a.boundingBox, let y = b.boundingBox,
                  abs(x.x-y.x) < 0.02, abs(x.y-y.y) < 0.02,
                  abs(x.width-y.width) < 0.04, abs(x.height-y.height) < 0.02,
                  abs((x.y + x.height / 2) - (y.y + y.height / 2)) < min(x.height, y.height) * 0.4 else { return false }
            guard a.text != b.text else { continue }
            guard changed == nil, let target = ReceiptMerchantDirectory.retryTarget(a.text),
                  ReceiptMerchantDirectory.match(b.text) != nil,
                  let confidence = b.engineConfidence, confidence >= 0.75, confidence >= (a.engineConfidence ?? 0) else { return false }
            // Match the entire expected header, preserving any printed currency.
            func compact(_ text: String) -> String { ReceiptParser.fieldText(text).filter { !$0.isWhitespace } }
            let currency = ReceiptParser.first(#"\s+(?:CAD|USD|HKD|EUR|GBP|CNY|JPY)\s*$"#, a.text) ?? ""
            guard compact(b.text) == target + compact(currency) else { return false }
            changed = a.id
        }
        guard let changed, ReceiptParser.merchantHeadingCandidates(from: baseline.lines).contains(where: { $0.id == changed }) else { return false }
        let a = parsed ?? ReceiptParser.parse(baseline.lines), b = ReceiptParser.parse(corrected.lines)
        guard a.merchant == nil, b.merchant != nil,
              !a.issues.contains(where: { ["merchant_conflicting", "currency_conflicting"].contains($0.code) }),
              a.date == b.date, a.currency == b.currency, a.subtotal == b.subtotal, a.total == b.total,
              a.lines.count == b.lines.count else { return false }
        let sources = Dictionary(uniqueKeysWithValues: zip(corrected.lines, baseline.lines).map { ($0.id, $1.id) })
        let items = Dictionary(uniqueKeysWithValues: zip(b.lines, a.lines).map { ($0.id, $1.id) })
        for (before, after) in zip(a.lines, b.lines) {
            var mapped = after
            mapped.id = before.id
            mapped.sourceLineIDs = after.sourceLineIDs.compactMap { sources[$0] }
            if case let .item(id) = after.discountScope {
                guard let original = items[id] else { return false }
                mapped.discountScope = .item(original)
            }
            guard mapped == before else { return false }
        }
        return true
    }
}
