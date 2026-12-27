import CryptoKit
import XCTest
@testable import Sliplet

// In-memory feasibility drill only. No CKContainer, device credentials or app data.
@MainActor final class PrivateSyncRecoveryTests: XCTestCase {
    private struct Payload: Codable, Equatable {
        let fields: ReceiptFields
        let original: Data
    }

    private struct Scope {
        let account: UUID
        let library: UUID
        let epoch: UUID
        var prefix: String { "Sliplet/sync/v1/\(account)/\(library)/\(epoch)/" }
    }

    private struct FakeZone {
        let wrappedKey: Data
        let records: [UUID: Data]

        func recover(_ id: UUID, scope: Scope, recovery: Data) throws -> Data {
            let key = try ReceiptStoreCipher(key: recovery).open(wrappedKey, context: scope.prefix + "key")
            let blob = try XCTUnwrap(records[id])
            return try ReceiptStoreCipher(key: key).open(blob, context: scope.prefix + "receipt/\(id)")
        }
    }

    private func randomKey() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    private func publish(_ id: UUID, payload: Payload, scope: Scope, recovery: Data) throws -> FakeZone {
        let key = randomKey()
        let wrapped = try ReceiptStoreCipher(key: recovery).seal(key, context: scope.prefix + "key")
        let body = try ReceiptStoreCipher(key: key).seal(JSONEncoder().encode(payload),
                                                        context: scope.prefix + "receipt/\(id)")
        return FakeZone(wrappedKey: wrapped, records: [id: body])
    }

    func testFreshDeviceRecoversWithoutFirstDeviceKey() throws {
        let scope = Scope(account: UUID(), library: UUID(), epoch: UUID())
        let recovery = randomKey()
        let receipt = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
        let payload = Payload(fields: receipt.current.fields, original: try SyntheticFixture.imageData())
        let zone = try publish(receipt.id, payload: payload, scope: scope, recovery: recovery)

        let restored = try zone.recover(receipt.id, scope: scope, recovery: recovery)
        let device = try ReceiptStoreCipher(key: randomKey())
        let context = ReceiptStoreCipher.receiptContext(receipt.id)
        let local = try device.seal(restored, context: context)
        let decoded = try JSONDecoder().decode(Payload.self, from: device.open(local, context: context))
        XCTAssertEqual(decoded, payload)
        XCTAssertThrowsError(try ReceiptStoreCipher(key: randomKey()).open(local, context: context))
    }

    func testRejectsLostSecretChangedScopeAndSubstitutedRecords() throws {
        let scope = Scope(account: UUID(), library: UUID(), epoch: UUID())
        let recovery = randomKey()
        let receipt = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
        let payload = Payload(fields: receipt.current.fields, original: try SyntheticFixture.imageData())
        let zone = try publish(receipt.id, payload: payload, scope: scope, recovery: recovery)
        XCTAssertThrowsError(try zone.recover(receipt.id, scope: scope, recovery: randomKey()))
        for changed in [
            Scope(account: UUID(), library: scope.library, epoch: scope.epoch),
            Scope(account: scope.account, library: UUID(), epoch: scope.epoch),
            Scope(account: scope.account, library: scope.library, epoch: UUID())
        ] {
            XCTAssertThrowsError(try zone.recover(receipt.id, scope: changed, recovery: recovery))
        }
        let other = UUID()
        let blob = try XCTUnwrap(zone.records[receipt.id])
        let swapped = FakeZone(wrappedKey: zone.wrappedKey, records: [other: blob])
        XCTAssertThrowsError(try swapped.recover(other, scope: scope, recovery: recovery))
        var damaged = blob
        damaged[damaged.startIndex] ^= 1
        let corrupt = FakeZone(wrappedKey: zone.wrappedKey, records: [receipt.id: damaged])
        XCTAssertThrowsError(try corrupt.recover(receipt.id, scope: scope, recovery: recovery))
    }
}
