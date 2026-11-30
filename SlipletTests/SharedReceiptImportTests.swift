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

    func testCompetingSharesKeepOneReceiptAndStaleRemovalKeepsNextReceipt() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedReceiptInbox(directory: directory)
        let image = try SyntheticFixture.imageData()
        let outcomes = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for _ in 0..<2 {
                group.addTask {
                    do { try inbox.add(image); return true }
                    catch { return false }
                }
            }
            var results = [Bool]()
            for await result in group { results.append(result) }
            return results
        }
        XCTAssertEqual(outcomes.filter { $0 }.count, 1)
        let first = try XCTUnwrap(inbox.pendingID())
        XCTAssertEqual(try inbox.read(first), image)
        XCTAssertThrowsError(try inbox.add(image)) { XCTAssertEqual($0 as? SharedReceiptInbox.Failure, .full) }
        try inbox.remove(first)
        try inbox.add(image)
        let second = try XCTUnwrap(inbox.pendingID())
        XCTAssertNotEqual(first, second)
        try inbox.remove(first)
        XCTAssertEqual(try inbox.pendingID(), second)
        XCTAssertEqual(try inbox.read(second), image)
    }

    func testInvalidImageIsNeverPublishedAndAbandonedStageIsRemoved() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedReceiptInbox(directory: directory)
        XCTAssertThrowsError(try inbox.add(Data("not an image".utf8)))
        XCTAssertNil(try inbox.pendingID())
        let interruptedWrite = directory.appendingPathComponent(".incoming")
        try SyntheticFixture.imageData().write(to: interruptedWrite)
        XCTAssertNil(try inbox.pendingID())
        XCTAssertFalse(FileManager.default.fileExists(atPath: interruptedWrite.path))
        try inbox.add(SyntheticFixture.imageData())
        XCTAssertNotNil(try inbox.pendingID())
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
        let id = try XCTUnwrap(inbox.pendingID())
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
        let acceptedBeforeCommit = try await store.hasAcceptedSharedImport(checkpoint.id)
        let pendingBeforeCommit = try await store.hasPendingImport()
        XCTAssertFalse(acceptedBeforeCommit)
        XCTAssertFalse(pendingBeforeCommit)

        try await store.writePendingImport(checkpoint, original: image, sharedHandoff: true)
        try await store.close()
        let reopened = try ReceiptStore(directory: directory, keyProvider: Key())
        let acceptedAfterRelaunch = try await reopened.hasAcceptedSharedImport(checkpoint.id)
        let (resumed, original) = try await reopened.readPendingImport()
        XCTAssertTrue(acceptedAfterRelaunch)
        XCTAssertEqual(resumed.id, checkpoint.id)
        XCTAssertEqual(original.bytes, image)

        try await reopened.discardPendingImport(permit: ReceiptOperationPermit())
        let acceptedAfterDiscard = try await reopened.hasAcceptedSharedImport(checkpoint.id)
        let pendingAfterDiscard = try await reopened.hasPendingImport()
        XCTAssertTrue(acceptedAfterDiscard)
        XCTAssertFalse(pendingAfterDiscard)
        try await reopened.close()
    }
}
