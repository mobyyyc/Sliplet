import Foundation

/// The same evidence and editable draft are used for review and checkpoint recovery.
struct ReceiptReading: Codable, Equatable, Sendable {
    let extraction: ReceiptExtraction
    let draft: ReceiptReviewDraft
}

protocol ReceiptReader: Sendable {
    func recognize(_ image: ReceiptImage) async throws -> ReceiptRecognitionOutput
}

enum ReceiptRecognitionOutput: Sendable {
    case parsed(ReceiptExtraction)
    case structured(ReceiptModelPayload, provider: String, model: String)
}

/// Callers select exactly one reader after any necessary authorization. No fallback or retry.
enum ReceiptRecognitionEngine {
    static func read(_ image: ReceiptImage, using reader: any ReceiptReader) async throws -> ReceiptReading {
        try Task.checkCancellation()
        let output = try await reader.recognize(image)
        try Task.checkCancellation()
        let reading: ReceiptReading
        switch output {
        case .parsed(let extraction):
            try extraction.validate()
            let parsed = try JSONDecoder().decode(ParsedReceipt.self, from: extraction.rawParserOutput)
            guard parsed.fields() == extraction.fields, parsed.issues == extraction.issues else {
                throw ReceiptValidationError.invalidEvidence
            }
            reading = ReceiptReading(extraction: extraction, draft: ReceiptReviewDraft(parsed: parsed, useDefaultCurrency: true))
        case let .structured(payload, provider, model):
            let started = ReceiptImportTiming.begin()
            defer { ReceiptImportTiming.end(.aiDecode, since: started) }
            reading = try ReceiptModelAdapter.decode(payload, provider: provider, model: model)
        }
        try Task.checkCancellation()
        return reading
    }
}

struct VisionReceiptReader: ReceiptReader {
    let adjustment: ReceiptPhotoAdjustment
    let adaptive: Bool
    let job: ReceiptRecognitionJob

    func recognize(_ image: ReceiptImage) async throws -> ReceiptRecognitionOutput {
        try Task.checkCancellation()
        let imageStarted = ReceiptImportTiming.begin()
        let prepared = try adjustment.prepare(image)
        let enhanced = try ReceiptPhotoPreprocessor.prepare(prepared)
        ReceiptImportTiming.end(.localImage, since: imageStarted)
        let visionStarted = ReceiptImportTiming.begin()
        let extraction: ReceiptExtraction
        if prepared.pdfBytes != nil {
            extraction = try ReceiptPDF.read(prepared) { try job.run(prepared, adaptive: adaptive) }
        } else {
            let result = try job.run(prepared, adaptive: adaptive, pixels: enhanced?.pixels, checkMerchant: !adaptive)
            ReceiptImportTiming.end(.localVision, since: visionStarted)
            try Task.checkCancellation()
            let local = try await AppleReceiptReader.read(result, photo: prepared)
            extraction = try adjustment.sourceEvidence(local, undoDeskew: enhanced?.originalBox)
        }
        return .parsed(extraction)
    }
}
