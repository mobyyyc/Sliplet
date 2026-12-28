#if DEBUG
import CryptoKit
import Foundation

/// Offline enrollment. The recovery secret is held separately by the caller.
/// Never put a plaintext library key or recovery code in a transfer record.
struct ReplicaEnrollment: Codable, Sendable {
    struct Scope: Codable, Equatable, Sendable {
        let account, library, generation: UUID
        var binding: String { "Sliplet/sync/v1/\(account)/\(library)/\(generation)" }
    }

    let scope: Scope
    private let wrapped: Data

    static func recoveryCode() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    init(scope: Scope, recovery: Data, confirmation: Data) throws {
        guard confirmation == recovery else { throw ReceiptStoreError.authenticationFailed }
        self.scope = scope
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        wrapped = try ReceiptStoreCipher(key: recovery).seal(key, context: scope.binding + "/library-key")
    }

    func unlock(expected: Scope, recovery: Data) throws -> ReceiptStoreCipher {
        guard expected == scope else { throw ReceiptStoreError.authenticationFailed }
        let key = try ReceiptStoreCipher(key: recovery).open(wrapped, context: expected.binding + "/library-key")
        return try ReceiptStoreCipher(key: key)
    }
}
#endif
