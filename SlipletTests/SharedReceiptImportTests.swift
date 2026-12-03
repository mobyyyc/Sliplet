import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import Sliplet

@MainActor
final class SharedReceiptImportTests: XCTestCase {
    private struct Key: ReceiptStoreKeyProvider {
        func loadKey() -> Data? { Data(repeating: 0x59, count: 32) }
        func createKey() -> Data { Data(repeating: 0x59, count: 32) }
    }

    func testCompetingSharesFillInboxWithoutReplacingWaitingPhotos() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedReceiptInbox(directory: directory)
        let images = (0..<(SharedReceiptInbox.maximumCount + 2)).map(fixturePNG)
        let added = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
            for image in images {
                group.addTask {
                    do { try inbox.add(image); return true }
                    catch { return false }
                }
            }
            var count = 0
            for await result in group where result { count += 1 }
            return count
        }
        XCTAssertEqual(added, SharedReceiptInbox.maximumCount)
        let waiting = try inbox.pendingIDs()
        XCTAssertEqual(waiting.count, SharedReceiptInbox.maximumCount)
        XCTAssertEqual(Set(waiting).count, waiting.count)
        XCTAssertThrowsError(try inbox.add(fixturePNG(100))) { XCTAssertEqual($0 as? SharedReceiptInbox.Failure, .full) }
        XCTAssertEqual(try inbox.pendingIDs(), waiting)
        for id in waiting { XCTAssertTrue(images.contains(try inbox.read(id))) }

        let removed = try XCTUnwrap(waiting.first)
        let image = try inbox.read(removed)
        let duplicate = try inbox.add(image)
        XCTAssertTrue(duplicate.ids.isEmpty)
        XCTAssertEqual(duplicate.duplicatesSkipped, 1)
        try inbox.remove(removed)
        try inbox.add(image)
        try inbox.remove(removed)
        let updated = try inbox.pendingIDs()
        XCTAssertEqual(Array(updated.dropLast()), Array(waiting.dropFirst()))
        XCTAssertEqual(updated.count, waiting.count)
        XCTAssertFalse(updated.contains(removed))
    }

    func testConcurrentIdenticalSharesPublishOneImage() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedReceiptInbox(directory: directory)
        let image = fixturePNG(1)
        let totals = try await withThrowingTaskGroup(of: SharedReceiptInbox.Addition.self) { group in
            for _ in 0..<3 { group.addTask { try inbox.add(image) } }
            var ids: [UUID] = []
            var duplicates = 0
            for try await addition in group {
                ids.append(contentsOf: addition.ids)
                duplicates += addition.duplicatesSkipped
            }
            return (ids, duplicates)
        }
        XCTAssertEqual(totals.0.count, 1)
        XCTAssertEqual(totals.1, 2)
        XCTAssertEqual(try inbox.pendingIDs(), totals.0)
    }

    func testLegacyWaitingImageRetainsItsIDAndPosition() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedReceiptInbox(directory: directory)
        XCTAssertTrue(try inbox.pendingIDs().isEmpty)

        let legacy = UUID()
        let image = try SyntheticFixture.imageData()
        try image.write(to: directory.appendingPathComponent(legacy.uuidString).appendingPathExtension("image"))
        XCTAssertEqual(try inbox.add(image).duplicatesSkipped, 1)
        try inbox.add(fixturePNG(1))
        let firstTwo = try inbox.pendingIDs()
        try inbox.add(fixturePNG(2))

        XCTAssertEqual(firstTwo.first, legacy)
        XCTAssertEqual(Array(try inbox.pendingIDs().prefix(2)), firstTwo)
        XCTAssertEqual(try inbox.pendingIDs().count, 3)
        XCTAssertEqual(try inbox.read(legacy), image)
    }

    func testInvalidImageIsNeverPublishedAndAbandonedStageIsRemoved() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedReceiptInbox(directory: directory)
        XCTAssertThrowsError(try inbox.add(Data("not an image".utf8)))
        XCTAssertTrue(try inbox.pendingIDs().isEmpty)
        let interruptedWrite = directory.appendingPathComponent(".incoming")
        try SyntheticFixture.imageData().write(to: interruptedWrite)
        XCTAssertTrue(try inbox.pendingIDs().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: interruptedWrite.path))
        try inbox.add(SyntheticFixture.imageData())
        XCTAssertEqual(try inbox.pendingIDs().count, 1)
    }

    func testBatchKeepsProviderOrderAndSupportsIndividualRemoval() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inboxDirectory = directory.appendingPathComponent("inbox")
        let inbox = SharedReceiptInbox(directory: inboxDirectory)
        let png = try SyntheticFixture.imageData()
        let heic = try makeHEIC(from: png)
        let existingImage = fixturePNG(1)
        try inbox.add(existingImage)
        let existing = try XCTUnwrap(inbox.pendingIDs().first)

        let first = directory.appendingPathComponent("first.png")
        let second = directory.appendingPathComponent("second.heic")
        try png.write(to: first)
        try heic.write(to: second)
        let added = try inbox.addBatch(from: [first, second, first])
        XCTAssertEqual(added.duplicatesSkipped, 1)
        let pending = try inbox.pendingIDs()

        XCTAssertEqual(pending, [existing] + added.ids)
        XCTAssertEqual(try pending.map { try inbox.read($0) }, [existingImage, png, heic])
        let shared = Array(pending.dropFirst())
        for (index, id) in shared.enumerated() {
            try inbox.remove(id)
            XCTAssertEqual(try inbox.pendingIDs(), [existing] + Array(shared.dropFirst(index + 1)))
        }
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(at: inboxDirectory, includingPropertiesForKeys: nil)
            .contains { $0.pathExtension == "batch" })
    }

    func testPhotoSelectionReportsPublishedIDsAndHonorsRevocation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedReceiptInbox(directory: directory)
        let image = fixturePNG(1)
        let selection = [image, fixturePNG(2), image]
        var staged: [Int] = []
        let added = try await inbox.addPhotoSelection(count: selection.count, didStage: { staged.append($0) }) { selection[$0] }
        XCTAssertEqual(staged, [1, 2, 3])
        XCTAssertEqual(added.ids.count, 2)
        XCTAssertEqual(added.duplicatesSkipped, 1)
        XCTAssertEqual(try inbox.pendingIDs(), added.ids)

        let revoked = ReceiptOperationPermit()
        revoked.revoke()
        do {
            let newPhotos = [fixturePNG(3), fixturePNG(4)]
            _ = try await inbox.addPhotoSelection(count: 2, commit: { try revoked.committing($0) }) { newPhotos[$0] }
            XCTFail("A revoked session must not publish the prepared photos")
        } catch is CancellationError {
            XCTAssertEqual(try inbox.pendingIDs(), added.ids)
        }
    }

    func testMalformedOrOverCapacityBatchPublishesNoPhotos() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inboxDirectory = directory.appendingPathComponent("inbox")
        let inbox = SharedReceiptInbox(directory: inboxDirectory)
        let image = try SyntheticFixture.imageData()
        try inbox.add(image)
        let existing = try inbox.pendingIDs()

        let valid = directory.appendingPathComponent("valid.png")
        let invalid = directory.appendingPathComponent("invalid.png")
        try image.write(to: valid)
        try Data("not an image".utf8).write(to: invalid)
        XCTAssertThrowsError(try inbox.addBatch(from: [valid, invalid]))
        XCTAssertEqual(try inbox.pendingIDs(), existing)

        let newFirst = directory.appendingPathComponent("first-new.png")
        let newSecond = directory.appendingPathComponent("second-new.png")
        try fixturePNG(100).write(to: newFirst)
        try fixturePNG(101).write(to: newSecond)
        for number in 0..<(SharedReceiptInbox.maximumCount - 2) { try inbox.add(fixturePNG(number)) }
        let nearlyFull = try inbox.pendingIDs()
        XCTAssertEqual(nearlyFull.count, SharedReceiptInbox.maximumCount - 1)
        XCTAssertThrowsError(try inbox.addBatch(from: [newFirst, newSecond])) {
            XCTAssertEqual($0 as? SharedReceiptInbox.Failure, .full)
        }
        XCTAssertEqual(try inbox.pendingIDs(), nearlyFull)

        let filled = try inbox.addBatch(from: [valid, newFirst])
        XCTAssertEqual(filled.ids.count, 1)
        XCTAssertEqual(filled.duplicatesSkipped, 1)
        XCTAssertEqual(try inbox.pendingIDs(), nearlyFull + filled.ids)
    }

    private func fixturePNG(_ number: Int) -> Data {
        let size = CGSize(width: 64 + number, height: 32)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    func testCameraHEICRemainsReadableAfterHandoff() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let heic = try makeHEIC(from: SyntheticFixture.imageData())
        let inbox = SharedReceiptInbox(directory: directory)
        try inbox.add(heic)
        let id = try XCTUnwrap(inbox.pendingIDs().first)
        let image = try ReceiptImage.decode(inbox.read(id))
        XCTAssertEqual(image.mediaType, "image/heic")
        XCTAssertEqual(image.bytes, heic)
    }

    private func makeHEIC(from bytes: Data) throws -> Data {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil))
        let frame = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let output = NSMutableData()
        let heic = try XCTUnwrap(CGImageDestinationCreateWithData(output, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(heic, frame, nil)
        XCTAssertTrue(CGImageDestinationFinalize(heic))
        return output as Data
    }

    func testHandoffAcceptanceCommitsWithCheckpointAndSurvivesDiscard() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let checkpoint = ReceiptImportCheckpoint(id: UUID(), fromCamera: false, adjustment: .init(),
                                                 step: 0, useAI: false, covers: [], review: nil)
        let image = try SyntheticFixture.imageData()
        let revoked = ReceiptOperationPermit()
        revoked.revoke()
        do {
            try await store.writePendingImport(checkpoint, original: image, sharedHandoff: true, permit: revoked)
            XCTFail("Revoked access should not accept a share")
        } catch {}
        let acceptedBeforeCommit = try await store.acceptedSharedImportIDs().contains(checkpoint.id)
        let pendingBeforeCommit = try await store.hasPendingImport()
        XCTAssertFalse(acceptedBeforeCommit)
        XCTAssertFalse(pendingBeforeCommit)

        try await store.writePendingImport(checkpoint, original: image, sharedHandoff: true)
        try await store.close()
        let reopened = try ReceiptStore(directory: directory, keyProvider: Key())
        let acceptedAfterRelaunch = try await reopened.acceptedSharedImportIDs().contains(checkpoint.id)
        let (resumed, original) = try await reopened.readPendingImport()
        XCTAssertTrue(acceptedAfterRelaunch)
        XCTAssertEqual(resumed.id, checkpoint.id)
        XCTAssertEqual(original.bytes, image)

        try await reopened.discardPendingImport(permit: ReceiptOperationPermit())
        let acceptedAfterDiscard = try await reopened.acceptedSharedImportIDs().contains(checkpoint.id)
        let pendingAfterDiscard = try await reopened.hasPendingImport()
        XCTAssertTrue(acceptedAfterDiscard)
        XCTAssertFalse(pendingAfterDiscard)

        let later = ReceiptImportCheckpoint(id: UUID(), fromCamera: false, adjustment: .init(),
                                           step: 0, useAI: false, covers: [], review: nil)
        try await reopened.writePendingImport(later, original: image, sharedHandoff: true)
        let acceptedBoth = try await reopened.acceptedSharedImportIDs()
        XCTAssertEqual(acceptedBoth, [checkpoint.id, later.id])

        let unrelated = ReceiptImportCheckpoint(id: UUID(), fromCamera: false, adjustment: .init(),
                                               step: 0, useAI: false, covers: [], review: nil)
        do {
            try await reopened.writePendingImport(unrelated, original: image, sharedHandoff: true)
            XCTFail("A waiting share must not replace the current import")
        } catch {
            XCTAssertEqual(error as? ReceiptStoreError, .editConflict)
        }
        let (current, _) = try await reopened.readPendingImport()
        XCTAssertEqual(current.id, later.id)
        try await reopened.forgetAcceptedSharedImports([checkpoint.id], permit: ReceiptOperationPermit())
        let stillAccepted = try await reopened.acceptedSharedImportIDs()
        XCTAssertEqual(stillAccepted, [later.id])
        try await reopened.close()
    }
}
