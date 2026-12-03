import ImageIO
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
        let image = try SyntheticFixture.imageData()
        let added = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
            for _ in 0..<(SharedReceiptInbox.maximumCount + 2) {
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
        XCTAssertThrowsError(try inbox.add(image)) { XCTAssertEqual($0 as? SharedReceiptInbox.Failure, .full) }
        XCTAssertEqual(try inbox.pendingIDs(), waiting)
        for id in waiting { XCTAssertEqual(try inbox.read(id), image) }

        let removed = try XCTUnwrap(waiting.first)
        try inbox.remove(removed)
        try inbox.add(image)
        try inbox.remove(removed)
        let updated = try inbox.pendingIDs()
        XCTAssertEqual(Array(updated.dropLast()), Array(waiting.dropFirst()))
        XCTAssertEqual(updated.count, waiting.count)
        XCTAssertFalse(updated.contains(removed))
    }

    func testLegacyWaitingImageRetainsItsIDAndPosition() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedReceiptInbox(directory: directory)
        XCTAssertTrue(try inbox.pendingIDs().isEmpty)

        let legacy = UUID()
        let image = try SyntheticFixture.imageData()
        try image.write(to: directory.appendingPathComponent(legacy.uuidString).appendingPathExtension("image"))
        try inbox.add(image)
        let firstTwo = try inbox.pendingIDs()
        try inbox.add(image)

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

    func testCameraHEICRemainsReadableAfterHandoff() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bytes = try SyntheticFixture.imageData()
        let source = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil))
        let frame = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let output = NSMutableData()
        let heic = try XCTUnwrap(CGImageDestinationCreateWithData(output, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(heic, frame, nil)
        XCTAssertTrue(CGImageDestinationFinalize(heic))
        let inbox = SharedReceiptInbox(directory: directory)
        try inbox.add(output as Data)
        let id = try XCTUnwrap(inbox.pendingIDs().first)
        let image = try ReceiptImage.decode(inbox.read(id))
        XCTAssertEqual(image.mediaType, "image/heic")
        XCTAssertEqual(image.bytes, output as Data)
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
