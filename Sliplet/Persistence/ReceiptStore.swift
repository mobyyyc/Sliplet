import Foundation
import CryptoKit

/// One actor per application store. Multiple connections are also serialized by SQLite transactions.
/// The app must close this store on backgrounding and open it again after protected data is available.
actor ReceiptStore {
    static let schemaVersion: Int64 = 2
    static let maximumAssetBytes = ReceiptImage.maximumBytes
    static let maximumRecordBytes = 8 * 1024 * 1024
    let directory: URL
    private let database: ReceiptSQLiteDatabase
    private let cipher: ReceiptStoreCipher
    #if DEBUG
    enum FaultPoint: Sendable { case afterReceiptWrite, beforeCommit, afterDelete }
    private let fault: (@Sendable (FaultPoint) throws -> Void)?
    #endif

    static func applicationDirectory() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true).appendingPathComponent("ReceiptStore", isDirectory: true)
    }

    #if DEBUG
    init(directory: URL, keyProvider: any ReceiptStoreKeyProvider = KeychainReceiptStoreKey(),
         fault: (@Sendable (FaultPoint) throws -> Void)? = nil) throws {
        let opened = try Self.open(directory: directory, keyProvider: keyProvider)
        self.directory = directory; self.database = opened.0; self.cipher = opened.1; self.fault = fault
    }
    #else
    init(directory: URL, keyProvider: any ReceiptStoreKeyProvider = KeychainReceiptStoreKey()) throws {
        let opened = try Self.open(directory: directory, keyProvider: keyProvider)
        self.directory = directory; self.database = opened.0; self.cipher = opened.1
    }
    #endif

    private static func open(directory: URL, keyProvider: any ReceiptStoreKeyProvider) throws
        -> (ReceiptSQLiteDatabase, ReceiptStoreCipher) {
        let fm = FileManager.default
        let url = directory.appendingPathComponent("receipts.sqlite")
        let existed = fm.fileExists(atPath: url.path)
        // Key lookup precedes file creation/protection changes. Locked/denied is distinct from absent.
        let existingKey = try keyProvider.loadKey()
        if existed && existingKey == nil { throw ReceiptStoreError.missingKey }
        let key: Data
        if let existingKey { key = existingKey }
        else { key = try keyProvider.createKey() }
        let cipher = try ReceiptStoreCipher(key: key)
        if !existed {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                                   attributes: [.protectionKey: FileProtectionType.complete, .posixPermissions: 0o700])
            try protect(directory, directory: true)
        }
        let db = try ReceiptSQLiteDatabase(url: url, create: !existed)
        do {
            let version = try db.integer("PRAGMA user_version")
            guard (0...schemaVersion).contains(version) else { throw ReceiptStoreError.unsupportedSchema(version) }
            if version == 0 {
                // A crash during first-open may leave an empty SQLite file, but never a committed receipt.
                guard try db.integer("SELECT count(*) FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'") == 0 else {
                    throw ReceiptStoreError.corruptStore
                }
            } else {
                try verifyManifest(db, cipher)
            }
            try protect(directory, directory: true)
            try protect(url, directory: false)
            try configure(db)
            try db.transaction {
                // Recheck under the write lock for overlapping first opens.
                let lockedVersion = try db.integer("PRAGMA user_version")
                if lockedVersion == 0 {
                    guard try db.integer("SELECT count(*) FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'") == 0 else {
                        throw ReceiptStoreError.corruptStore
                    }
                    try createVersionOne(db, cipher)
                } else { try verifyManifest(db, cipher) }
                try migrate(db, cipher)
            }
            let check = try db.run("PRAGMA quick_check")
            guard check.count == 1,
                  case .text("ok") = check[0][0],
                  try db.run("PRAGMA foreign_key_check").isEmpty else { throw ReceiptStoreError.corruptStore }
            // Only this connection needs the view. Existing stores require no migration.
            try db.run("""
                CREATE TEMP VIEW active_receipts AS SELECT * FROM main.receipts r
                WHERE NOT EXISTS (SELECT 1 FROM main.metadata m WHERE m.name = 'trash/' || r.id)
                """)
            return (db, cipher)
        } catch {
            try? db.close()
            throw error
        }
    }

    private static func protect(_ url: URL, directory: Bool) throws {
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete,
                                               .posixPermissions: directory ? 0o700 : 0o600], ofItemAtPath: url.path)
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try mutableURL.setResourceValues(values)
        guard try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
            throw ReceiptStoreError.protectionUnavailable
        }
        #if !targetEnvironment(simulator)
        guard try FileManager.default.attributesOfItem(atPath: url.path)[.protectionKey] as? FileProtectionType == .complete else {
            throw ReceiptStoreError.protectionUnavailable
        }
        #endif
    }

    private static func configure(_ db: ReceiptSQLiteDatabase) throws {
        try db.run("PRAGMA foreign_keys = ON")
        try db.run("PRAGMA journal_mode = DELETE")
        try db.run("PRAGMA synchronous = FULL")
        try db.run("PRAGMA fullfsync = ON")
        try db.run("PRAGMA secure_delete = ON")
        try db.run("PRAGMA temp_store = MEMORY")
        try db.run("PRAGMA cache_size = -2048")
        try db.run("PRAGMA cache_spill = ON")
        guard try db.integer("PRAGMA foreign_keys") == 1,
              try db.integer("PRAGMA synchronous") == 2,
              try db.integer("PRAGMA secure_delete") == 1,
              try db.integer("PRAGMA temp_store") == 2 else { throw ReceiptStoreError.corruptStore }
    }

    /// v1 is retained as a real historical migration contract and used by synthetic migration fixtures.
    static func createVersionOne(_ db: ReceiptSQLiteDatabase, _ cipher: ReceiptStoreCipher) throws {
        try db.run("CREATE TABLE metadata (name TEXT PRIMARY KEY NOT NULL, value BLOB NOT NULL)")
        try db.run("CREATE TABLE receipts (id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL)")
        try db.run("CREATE TABLE assets (id TEXT PRIMARY KEY NOT NULL, receipt_id TEXT NOT NULL UNIQUE REFERENCES receipts(id) ON DELETE CASCADE, payload BLOB NOT NULL)")
        try db.run("INSERT INTO metadata VALUES ('key-check', ?)",
                   [.blob(cipher.seal(ReceiptStoreCipher.manifest, context: ReceiptStoreCipher.manifestContext))])
        try db.run("PRAGMA user_version = 1")
    }

    private static func verifyManifest(_ db: ReceiptSQLiteDatabase, _ cipher: ReceiptStoreCipher) throws {
        let rows = try db.run("SELECT value FROM metadata WHERE name = 'key-check'")
        guard rows.count == 1, case .blob(let sealed) = rows[0][0] else { throw ReceiptStoreError.corruptStore }
        guard try cipher.open(sealed, context: ReceiptStoreCipher.manifestContext) == ReceiptStoreCipher.manifest else {
            throw ReceiptStoreError.authenticationFailed
        }
    }

    private static func migrate(_ db: ReceiptSQLiteDatabase, _ cipher: ReceiptStoreCipher) throws {
        let version = try db.integer("PRAGMA user_version")
        guard (1...schemaVersion).contains(version) else { throw ReceiptStoreError.unsupportedSchema(version) }
        if version == 1 {
            let rows = try db.run("SELECT id, payload FROM receipts")
            // Decode/authenticate/validate all old records and ownership before changing the schema.
            let records = try rows.map { row -> ReceiptRecord in
                guard case .text(let text) = row[0], let id = UUID(uuidString: text),
                      case .blob(let data) = row[1] else { throw ReceiptStoreError.corruptStore }
                let record = try decode(data, id: id, cipher: cipher)
                try verifyAsset(record, db: db, cipher: cipher)
                return record
            }
            guard try db.integer("SELECT count(*) FROM assets") == records.count else { throw ReceiptStoreError.corruptStore }
            try db.run("ALTER TABLE receipts ADD COLUMN updated_at INTEGER NOT NULL DEFAULT 0")
            for record in records {
                try db.run("UPDATE receipts SET updated_at = ? WHERE id = ?",
                           [.integer(try milliseconds(record.updatedAt)), .text(record.id.uuidString)])
            }
            try db.run("CREATE INDEX receipts_updated ON receipts(updated_at DESC, id)")
            try db.run("PRAGMA user_version = 2")
        }
    }

    private static func milliseconds(_ date: Date) throws -> Int64 {
        let seconds = date.timeIntervalSince1970
        guard seconds.isFinite, (-62_135_596_800...253_402_300_799).contains(seconds) else {
            throw ReceiptValidationError.invalidTimestamp
        }
        return Int64((seconds * 1_000).rounded(.towardZero))
    }

    private static func decode(_ sealed: Data, id: UUID, cipher: ReceiptStoreCipher) throws -> ReceiptRecord {
        let bytes = try cipher.open(sealed, context: ReceiptStoreCipher.receiptContext(id))
        guard bytes.count <= maximumRecordBytes else { throw ReceiptStoreError.sizeLimit }
        let record: ReceiptRecord
        do { record = try JSONDecoder().decode(ReceiptRecord.self, from: bytes) }
        catch { throw ReceiptStoreError.corruptStore }
        guard record.id == id else { throw ReceiptStoreError.corruptStore }
        try record.validate()
        return record
    }

    private func encode(_ record: ReceiptRecord) throws -> Data {
        try record.validate()
        let bytes = try JSONEncoder().encode(record)
        guard bytes.count <= Self.maximumRecordBytes else { throw ReceiptStoreError.sizeLimit }
        return try cipher.seal(bytes, context: ReceiptStoreCipher.receiptContext(record.id))
    }

    private static func verifyAsset(_ record: ReceiptRecord, db: ReceiptSQLiteDatabase,
                                    cipher: ReceiptStoreCipher) throws {
        let bytes = try asset(record, db: db, cipher: cipher)
        guard bytes.count == record.asset.byteCount, Data(SHA256.hash(data: bytes)) == record.asset.sha256 else {
            throw ReceiptStoreError.corruptStore
        }
    }

    private static func asset(_ record: ReceiptRecord, db: ReceiptSQLiteDatabase,
                              cipher: ReceiptStoreCipher) throws -> Data {
        let rows = try db.run("SELECT id, payload FROM assets WHERE receipt_id = ?", [.text(record.id.uuidString)])
        guard rows.count == 1, case .text(let id) = rows[0][0], id == record.asset.id.uuidString,
              case .blob(let data) = rows[0][1] else { throw ReceiptStoreError.corruptStore }
        return try cipher.open(data, context: ReceiptStoreCipher.assetContext(record.asset.id, owner: record.id))
    }

    private func load(_ id: UUID, includingDeleted: Bool = false) throws -> ReceiptRecord? {
        let table = includingDeleted ? "receipts" : "active_receipts"
        let rows = try database.run("SELECT payload FROM \(table) WHERE id = ?", [.text(id.uuidString)])
        guard let row = rows.first else { return nil }
        guard case .blob(let data) = row[0] else { throw ReceiptStoreError.corruptStore }
        return try Self.decode(data, id: id, cipher: cipher)
    }

    func receipt(id: UUID) throws -> ReceiptRecord? {
        try database.transaction {
            guard let record = try load(id) else { return nil }
            // Ensure a record never appears valid while its evidence is missing or damaged.
            try Self.verifyAsset(record, db: database, cipher: cipher)
            return record
        }
    }

    /// Decrypted snapshots for later local history/search. No plaintext index is created here.
    func receipts() throws -> [ReceiptRecord] {
        try database.transaction {
            try database.run("SELECT id, payload FROM active_receipts ORDER BY updated_at DESC, id").map { row in
                guard case .text(let text) = row[0], let id = UUID(uuidString: text),
                      case .blob(let data) = row[1] else { throw ReceiptStoreError.corruptStore }
                let record = try Self.decode(data, id: id, cipher: cipher)
                let owners = try database.run("SELECT id FROM assets WHERE receipt_id = ?", [.text(id.uuidString)])
                guard owners.count == 1, case .text(let assetID) = owners[0][0], assetID == record.asset.id.uuidString else {
                    throw ReceiptStoreError.corruptStore
                }
                return record
            }
        }
    }

    func originalImage(receiptID: UUID, expectedRevision: UUID? = nil) throws -> Data {
        try database.transaction {
            guard let record = try load(receiptID) else { throw ReceiptStoreError.notFound }
            if let expectedRevision, record.current.id != expectedRevision { throw ReceiptStoreError.editConflict }
            let bytes = try Self.asset(record, db: database, cipher: cipher)
            guard bytes.count == record.asset.byteCount, Data(SHA256.hash(data: bytes)) == record.asset.sha256 else {
                throw ReceiptStoreError.corruptStore
            }
            return bytes
        }
    }

    @discardableResult
    func create(extraction: ReceiptExtraction, originalImage: Data, mediaType: String,
                now: Date = Date(), correction: ReceiptFields? = nil,
                review: ReceiptRevision.Review = .draft, reviewInput: Data? = nil, permit: ReceiptOperationPermit? = nil, pendingImportID: UUID? = nil,
                walletID: UUID? = nil) throws -> ReceiptRecord {
        try permit?.check()
        guard !originalImage.isEmpty, ["image/png", "image/jpeg", "image/heic", "image/heif", ReceiptPDFSource.mediaType].contains(mediaType) else {
            throw ReceiptStoreError.invalidAsset
        }
        guard originalImage.count <= Self.maximumAssetBytes else { throw ReceiptStoreError.sizeLimit }
        try extraction.validate()
        let id = UUID(), assetID = UUID()
        let record = ReceiptRecord(id: id, createdAt: now, updatedAt: now, original: extraction,
            asset: ReceiptAsset(id: assetID, mediaType: mediaType, byteCount: originalImage.count,
                                sha256: Data(SHA256.hash(data: originalImage))),
            revisions: [ReceiptRevision(id: UUID(), createdAt: now, fields: extraction.fields, review: .draft)]
                + (correction.map { [ReceiptRevision(id: UUID(), createdAt: now, fields: $0, review: review, reviewInput: reviewInput)] } ?? []))
        let payload = try encode(record)
        let image = try cipher.seal(originalImage, context: ReceiptStoreCipher.assetContext(assetID, owner: id))
        try database.transaction(permit: permit) {
            try permit?.check()
            try database.run("INSERT INTO receipts (id, payload, updated_at) VALUES (?, ?, ?)",
                             [.text(id.uuidString), .blob(payload), .integer(try Self.milliseconds(now))])
            #if DEBUG
            try fault?(.afterReceiptWrite)
            #endif
            try database.run("INSERT INTO assets (id, receipt_id, payload) VALUES (?, ?, ?)",
                             [.text(assetID.uuidString), .text(id.uuidString), .blob(image)])
            if let pendingImportID, try pendingImportCheckpoint()?.id == pendingImportID {
                try removePendingImport()
            }
            if let walletID {
                var wallets = try walletCollections()
                try ReceiptWalletCollectionChange.assign(receipts: [id], changes: [walletID: true]).apply(to: &wallets)
                try writeWalletCollections(wallets)
            }
            #if DEBUG
            try fault?(.beforeCommit)
            #endif
            try permit?.check()
        }
        return record
    }

    private static let pendingImportContext = "Sliplet/pending-import/v1"
    private static let pendingImportPhotoContext = "Sliplet/pending-import-photo/v1/"

    func hasPendingImport() throws -> Bool {
        try database.integer("SELECT count(*) FROM metadata WHERE name = 'pending-import'") > 0
    }

    private static let sharedImportContext = "Sliplet/accepted-shared-receipt/v1"

    func acceptedSharedImportIDs() throws -> Set<UUID> {
        guard let row = try database.run("SELECT value FROM metadata WHERE name = 'accepted-shared-receipt'").first,
              case .blob(let payload) = row[0] else { return [] }
        let bytes = try cipher.open(payload, context: Self.sharedImportContext)
        if let text = String(data: bytes, encoding: .utf8), let id = UUID(uuidString: text) {
            return [id]
        }
        return Set(try JSONDecoder().decode([UUID].self, from: bytes))
    }

    private func writeAcceptedSharedImportIDs(_ ids: Set<UUID>) throws {
        if ids.isEmpty {
            try database.run("DELETE FROM metadata WHERE name = 'accepted-shared-receipt'")
        } else {
            let bytes: Data
            if ids.count == 1, let id = ids.first {
                bytes = Data(id.uuidString.utf8)
            } else {
                bytes = try JSONEncoder().encode(ids.sorted { $0.uuidString < $1.uuidString })
            }
            let marker = try cipher.seal(bytes, context: Self.sharedImportContext)
            try database.run("INSERT OR REPLACE INTO metadata VALUES ('accepted-shared-receipt', ?)", [.blob(marker)])
        }
    }

    func forgetAcceptedSharedImports(_ ids: Set<UUID>, permit: ReceiptOperationPermit) throws {
        guard !ids.isEmpty else { return }
        try database.transaction(permit: permit) {
            let accepted = try acceptedSharedImportIDs()
            let remaining = accepted.subtracting(ids)
            if accepted != remaining { try writeAcceptedSharedImportIDs(remaining) }
        }
    }

    func writePendingImport(_ checkpoint: ReceiptImportCheckpoint, original: Data? = nil,
                            sharedHandoff: Bool = false, permit: ReceiptOperationPermit? = nil) throws {
        let encoded = try JSONEncoder().encode(checkpoint)
        guard encoded.count <= Self.maximumRecordBytes else { throw ReceiptStoreError.sizeLimit }
        let sealed = try cipher.seal(encoded, context: Self.pendingImportContext)
        try database.transaction(permit: permit) {
            let pending = try pendingImportCheckpoint()
            if sharedHandoff {
                guard pending == nil else { throw ReceiptStoreError.editConflict }
                var accepted = try acceptedSharedImportIDs()
                guard accepted.insert(checkpoint.id).inserted else { throw ReceiptStoreError.editConflict }
                try writeAcceptedSharedImportIDs(accepted)
            }
            if pending?.id == checkpoint.id {
                try database.run("UPDATE metadata SET value = ? WHERE name = 'pending-import'", [.blob(sealed)])
                return
            }
            guard let original else { throw ReceiptStoreError.editConflict }
            guard !original.isEmpty, original.count <= Self.maximumAssetBytes else { throw ReceiptStoreError.invalidAsset }
            let photo = try cipher.seal(original, context: Self.pendingImportPhotoContext + checkpoint.id.uuidString)
            try database.run("INSERT OR REPLACE INTO metadata VALUES ('pending-import-photo', ?)", [.blob(photo)])
            try database.run("INSERT OR REPLACE INTO metadata VALUES ('pending-import', ?)", [.blob(sealed)])
        }
    }

    private func pendingImportCheckpoint() throws -> ReceiptImportCheckpoint? {
        let rows = try database.run("SELECT value FROM metadata WHERE name = 'pending-import'")
        guard let row = rows.first else { return nil }
        guard case .blob(let payload) = row[0] else { throw ReceiptStoreError.corruptStore }
        let checkpoint = try JSONDecoder().decode(ReceiptImportCheckpoint.self,
            from: cipher.open(payload, context: Self.pendingImportContext))
        try checkpoint.validate()
        return checkpoint
    }

    private func pendingImportPhoto(id: UUID) throws -> Data {
        guard let photo = try database.run("SELECT value FROM metadata WHERE name = 'pending-import-photo'").first,
              case .blob(let payload) = photo[0] else { throw ReceiptStoreError.corruptStore }
        return try cipher.open(payload, context: Self.pendingImportPhotoContext + id.uuidString)
    }

    func saveQuickCapture(_ checkpoint: ReceiptImportCheckpoint, bytes: Data) throws {
        guard checkpoint.quickRead == .queued, try !hasPendingImport() else { throw ReceiptStoreError.editConflict }
        try checkpoint.validate()
        _ = try ReceiptImage.decode(bytes)
        try writePendingImport(checkpoint, original: bytes)
    }

    func quickReadState() throws -> ReceiptImportCheckpoint.QuickRead? {
        try pendingImportCheckpoint()?.quickRead
    }

    // Compare and commit on the store actor. A late read cannot restore a discarded
    // import or overwrite an adjustment, replacement or manual review.
    func finishQuickRead(_ source: ReceiptImportCheckpoint, review: ReceiptImportCheckpoint.Review?,
                         permit: ReceiptOperationPermit) throws {
        guard source.quickRead == .queued, try pendingImportCheckpoint() == source else {
            throw ReceiptStoreError.editConflict
        }
        var result = source
        result.review = review
        result.quickRead = review == nil ? .failed : .ready
        try result.validate()
        try writePendingImport(result, permit: permit)
    }

    func pendingImportPhotoHash() throws -> Data? {
        guard let checkpoint = try pendingImportCheckpoint() else { return nil }
        return Data(SHA256.hash(data: try pendingImportPhoto(id: checkpoint.id)))
    }

    func readPendingImport(takingOver permit: ReceiptOperationPermit? = nil) throws -> (ReceiptImportCheckpoint, ReceiptImage) {
        guard let checkpoint = try pendingImportCheckpoint() else { throw ReceiptStoreError.corruptStore }
        let image = try ReceiptImage.decodeOriginal(pendingImportPhoto(id: checkpoint.id))
        var current = checkpoint
        if let permit, current.quickRead != nil {
            current.quickRead = nil
            try writePendingImport(current, permit: permit)
        }
        return (current, image)
    }

    func discardPendingImport(permit: ReceiptOperationPermit) throws {
        try database.transaction(permit: permit) { try removePendingImport() }
    }

    private func removePendingImport() throws {
        try database.run("DELETE FROM metadata WHERE name IN ('pending-import', 'pending-import-photo')")
    }

    private static let returnReminderPrefix = "receipt-return/"
    private static let returnReminderContext = "Sliplet/receipt-return/v1/"

    func returnReminders() throws -> [UUID: ReceiptReturnReminder] {
        try Self.readReturnReminders(database, cipher: cipher)
    }

    private static func readReturnReminders(_ database: ReceiptSQLiteDatabase, cipher: ReceiptStoreCipher)
        throws -> [UUID: ReceiptReturnReminder] {
        var reminders: [UUID: ReceiptReturnReminder] = [:]
        for row in try database.run("SELECT name, value FROM metadata WHERE name GLOB ?", [.text(Self.returnReminderPrefix + "*")]) {
            guard case .text(let name) = row[0], case .blob(let sealed) = row[1],
                  let id = UUID(uuidString: String(name.dropFirst(Self.returnReminderPrefix.count))) else {
                throw ReceiptStoreError.corruptStore
            }
            let data = try cipher.open(sealed, context: Self.returnReminderContext + id.uuidString)
            reminders[id] = try JSONDecoder().decode(ReceiptReturnReminder.self, from: data)
        }
        return reminders
    }

    func setReturnReminder(_ reminder: ReceiptReturnReminder?, for receiptID: UUID,
                           permit: ReceiptOperationPermit? = nil) throws {
        try database.transaction(permit: permit) {
            guard try load(receiptID) != nil else { throw ReceiptStoreError.notFound }
            try writeReturnReminder(reminder, for: receiptID)
        }
    }

    private func writeReturnReminder(_ reminder: ReceiptReturnReminder?, for receiptID: UUID) throws {
        let key = Self.returnReminderPrefix + receiptID.uuidString
        if let reminder {
            let payload = try cipher.seal(JSONEncoder().encode(reminder),
                                          context: Self.returnReminderContext + receiptID.uuidString)
            try database.run("INSERT INTO metadata(name, value) VALUES (?, ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value",
                             [.text(key), .blob(payload)])
        } else {
            try database.run("DELETE FROM metadata WHERE name = ?", [.text(key)])
        }
    }

    private static let savedEditPrefix = "receipt-edit/"
    private static let savedEditContext = "Sliplet/receipt-edit/v1/"

    func savedEdit(for receiptID: UUID) throws -> ReceiptEditCheckpoint? {
        let name = Self.savedEditPrefix + receiptID.uuidString
        guard let row = try database.run("SELECT value FROM metadata WHERE name = ?", [.text(name)]).first else { return nil }
        guard case .blob(let sealed) = row[0] else { throw ReceiptStoreError.corruptStore }
        let data = try cipher.open(sealed, context: Self.savedEditContext + receiptID.uuidString)
        return try JSONDecoder().decode(ReceiptEditCheckpoint.self, from: data)
    }

    func writeSavedEdit(_ edit: ReceiptEditCheckpoint, for receiptID: UUID) throws {
        let data = try JSONEncoder().encode(edit)
        guard data.count <= Self.maximumRecordBytes else { throw ReceiptStoreError.sizeLimit }
        let sealed = try cipher.seal(data, context: Self.savedEditContext + receiptID.uuidString)
        try database.transaction {
            guard let record = try load(receiptID) else { throw ReceiptStoreError.notFound }
            guard record.current.id == edit.baseRevision, ReceiptCompletion.isComplete(record) else { throw ReceiptStoreError.editConflict }
            if let existing = try savedEdit(for: receiptID), existing.id != edit.id { throw ReceiptStoreError.editConflict }
            try database.run("INSERT INTO metadata(name, value) VALUES (?, ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value",
                [.text(Self.savedEditPrefix + receiptID.uuidString), .blob(sealed)])
        }
    }

    func discardSavedEdit(for receiptID: UUID, matching editID: UUID, permit: ReceiptOperationPermit? = nil) throws {
        try database.transaction(permit: permit) { try removeSavedEdit(for: receiptID, matching: editID) }
    }

    private func removeSavedEdit(for receiptID: UUID, matching editID: UUID) throws {
        guard let existing = try savedEdit(for: receiptID) else { return }
        guard existing.id == editID else { throw ReceiptStoreError.editConflict }
        try database.run("DELETE FROM metadata WHERE name = ?", [.text(Self.savedEditPrefix + receiptID.uuidString)])
    }

    /// Append-only corrections. expectedRevision rejects stale editors instead of overwriting work.
    @discardableResult
    func revise(id: UUID, expectedRevision: UUID, fields: ReceiptFields,
                review: ReceiptRevision.Review = .draft, now: Date = Date(), reviewInput: Data? = nil,
                permit: ReceiptOperationPermit? = nil, resolvingEdit: UUID? = nil) throws -> ReceiptRecord {
        try permit?.check()
        return try database.transaction(permit: permit) {
            try permit?.check()
            guard let old = try load(id) else { throw ReceiptStoreError.notFound }
            guard old.current.id == expectedRevision else { throw ReceiptStoreError.editConflict }
            try Self.verifyAsset(old, db: database, cipher: cipher)
            let next = ReceiptRecord(id: old.id, createdAt: old.createdAt, updatedAt: now,
                original: old.original, asset: old.asset,
                revisions: old.revisions + [ReceiptRevision(id: UUID(), createdAt: now, fields: fields, review: review, reviewInput: reviewInput)],
                organization: old.organization, splitPlan: old.splitPlan?.rebased(to: fields),
                purchaseLinks: old.purchaseLinks, refundLink: old.refundLink,
                positiveRefundConfirmed: old.positiveRefundConfirmed)
            try database.run("UPDATE receipts SET payload = ?, updated_at = ? WHERE id = ?",
                             [.blob(try encode(next)), .integer(try Self.milliseconds(now)), .text(id.uuidString)])
            if let resolvingEdit { try removeSavedEdit(for: id, matching: resolvingEdit) }
            #if DEBUG
            try fault?(.beforeCommit)
            #endif
            try permit?.check()
            return next
        }
    }

    /// Organization does not rewrite purchase evidence or invent a correction revision.
    @discardableResult
    func organize(id: UUID, expectedRevision: UUID, action: ReceiptWalletAction,
                  permit: ReceiptOperationPermit? = nil) throws -> ReceiptRecord {
        try permit?.check()
        guard action == .archive || action == .star else { throw ReceiptStoreError.corruptStore }
        return try database.transaction(permit: permit) {
            guard var record = try load(id) else { throw ReceiptStoreError.notFound }
            guard record.current.id == expectedRevision else { throw ReceiptStoreError.editConflict }
            var organization = record.organization ?? ReceiptOrganization()
            if action == .archive { organization.archived.toggle() } else { organization.starred.toggle() }
            record.organization = organization
            try database.run("UPDATE receipts SET payload = ? WHERE id = ?", [.blob(try encode(record)), .text(id.uuidString)])
            #if DEBUG
            try fault?(.beforeCommit)
            #endif
            try permit?.check()
            return record
        }
    }

    /// Notes change only receipt metadata and never produce a purchase revision.
    func setNote(id: UUID, expectedNote: String?, note: String?,
                 permit: ReceiptOperationPermit? = nil) throws -> ReceiptRecord {
        try permit?.check()
        let nextNote = note.flatMap(ReceiptOrganization.normalizedNote)
        if let nextNote, !ReceiptOrganization.isValidNote(nextNote) { throw ReceiptStoreError.sizeLimit }
        return try updateReceiptMetadata(id: id, permit: permit) { organization in
            guard organization.note == expectedNote else { throw ReceiptStoreError.editConflict }
            organization.note = nextNote
        }
    }

    func setTags(id: UUID, expected: [String], tags: [String],
                 permit: ReceiptOperationPermit? = nil) throws -> ReceiptRecord {
        try permit?.check()
        guard ReceiptTags.validate(tags) else { throw ReceiptStoreError.sizeLimit }
        return try updateReceiptMetadata(id: id, permit: permit) { organization in
            guard (organization.tags ?? []) == expected else { throw ReceiptStoreError.editConflict }
            organization.tags = tags.isEmpty ? nil : tags
        }
    }

    /// Add to the latest tags in one transaction so a failed batch cannot leave a partial update.
    func addTags(_ tags: [String], to ids: Set<UUID>,
                 permit: ReceiptOperationPermit? = nil) throws -> [ReceiptRecord] {
        try permit?.check()
        guard ReceiptTags.validate(tags) else { throw ReceiptStoreError.sizeLimit }
        guard !tags.isEmpty, !ids.isEmpty else { return [] }
        return try database.transaction(permit: permit) {
            var updated: [ReceiptRecord] = []
            for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) {
                try permit?.check()
                guard let record = try load(id) else { throw ReceiptStoreError.notFound }
                let merged = ReceiptTags.uniqueNames(record.tags + tags)
                guard merged.count <= ReceiptTags.maximumPerReceipt else { throw ReceiptBulkTagError.receiptAtLimit }
                guard merged != record.tags else { continue }
                var organization = record.organization ?? ReceiptOrganization()
                organization.tags = merged
                updated.append(try writeReceiptOrganization(organization, for: record))
            }
            return updated
        }
    }

    func setItemCare(receipt: ReceiptRecord, value: ReceiptItemCare, permit: ReceiptOperationPermit? = nil) throws -> ReceiptRecord {
        try database.transaction(permit: permit) {
            guard let record = try load(receipt.id), record.current.id == receipt.current.id,
                  record.current.fields.items.contains(where: { $0.id == value.lineID }),
                  record.care(for: value.lineID) == receipt.care(for: value.lineID) else { throw ReceiptStoreError.editConflict }
            if let id = value.refundID {
                guard let refund = try load(id), value.matches(refund), refund.refundLink?.matches(record) == true
                else { throw ReceiptStoreError.editConflict }
            }
            var organization = record.organization ?? ReceiptOrganization()
            var entries = organization.itemCare ?? []
            entries.removeAll { $0.lineID == value.lineID }
            if value != ReceiptItemCare(lineID: value.lineID) { entries.append(value) }
            organization.itemCare = entries.isEmpty ? nil : entries
            return try writeReceiptOrganization(organization, for: record)
        }
    }

    private func updateReceiptMetadata(id: UUID, permit: ReceiptOperationPermit?,
                                       edit: (inout ReceiptOrganization) throws -> Void) throws -> ReceiptRecord {
        try database.transaction(permit: permit) {
            guard let record = try load(id) else { throw ReceiptStoreError.notFound }
            let previous = record.organization ?? ReceiptOrganization()
            var organization = previous
            try edit(&organization)
            guard organization != previous else { return record }
            return try writeReceiptOrganization(organization, for: record)
        }
    }

    private func writeReceiptOrganization(_ organization: ReceiptOrganization, for record: ReceiptRecord) throws -> ReceiptRecord {
        var updated = record
        updated.organization = organization == ReceiptOrganization() ? nil : organization
        try database.run("UPDATE receipts SET payload = ? WHERE id = ?", [.blob(try encode(updated)), .text(record.id.uuidString)])
        #if DEBUG
        try fault?(.beforeCommit)
        #endif
        return updated
    }

    /// Split choices live in the same authenticated payload as the receipt; no plaintext participant table.
    /// Compare both purchase revision and split token so two editors cannot silently overwrite each other.
    @discardableResult
    func saveSplit(id: UUID, expectedRevision: UUID, expectedPlan: UUID?, plan: ReceiptSplitPlan,
                   finalize: Bool, permit: ReceiptOperationPermit? = nil) throws -> ReceiptRecord {
        try permit?.check()
        try plan.validateStructure()
        return try database.transaction(permit: permit) {
            guard var record = try load(id) else { throw ReceiptStoreError.notFound }
            guard record.current.id == expectedRevision, record.splitPlan?.id == expectedPlan else { throw ReceiptStoreError.editConflict }
            try Self.verifyAsset(record, db: database, cipher: cipher)
            var next = plan
            next.id = UUID(); next.finalizedRevision = nil
            if finalize {
                _ = try ReceiptSplitEngine.compute(record, plan: next)
                next.finalizedRevision = record.current.id
            }
            record.splitPlan = next
            try database.run("UPDATE receipts SET payload = ? WHERE id = ?", [.blob(try encode(record)), .text(id.uuidString)])
            #if DEBUG
            try fault?(.beforeCommit)
            #endif
            try permit?.check()
            return record
        }
    }

    // Keep the manual return facts. Only remove the exact document reference,
    // and only on unlink or final erasure so trash recovery remains reversible.
    private func detachItemRefund(_ refund: ReceiptRecord) throws {
        guard let link = refund.refundLink,
              let purchase = try load(link.purchaseID, includingDeleted: true), link.matches(purchase),
              var organization = purchase.organization, var items = organization.itemCare else { return }
        var changed = false
        for i in items.indices where items[i].matches(refund) {
            items[i].refundID = nil
            items[i].refundAssetID = nil
            changed = true
        }
        guard changed else { return }
        organization.itemCare = items
        _ = try writeReceiptOrganization(organization, for: purchase)
    }

    func saveRefundLink(refund expected: ReceiptRecord, change: ReceiptRefundChange,
                        permit: ReceiptOperationPermit) throws -> ReceiptRecord {
        try database.transaction(permit: permit) {
            try permit.check()
            guard var refund = try load(expected.id) else { throw ReceiptStoreError.notFound }
            guard refund.current.id == expected.current.id, refund.refundLink == expected.refundLink,
                  refund.positiveRefundConfirmed == expected.positiveRefundConfirmed else {
                throw ReceiptStoreError.editConflict
            }
            switch change {
            case .link(let purchase, let confirmPositive):
                guard let current = try load(purchase.id) else { throw ReceiptStoreError.notFound }
                guard current.current.id == purchase.current.id, current.asset.id == purchase.asset.id else {
                    throw ReceiptStoreError.editConflict
                }
                guard refund.refundLink == nil || (confirmPositive && refund.refundLink?.matches(current) == true) else {
                    throw ReceiptRefundLinkError.alreadyLinked
                }
                guard ReceiptRefundLink.canLink(refund, to: current, confirmPositive: confirmPositive) else {
                    throw ReceiptRefundLinkError.incompatible
                }
                if confirmPositive {
                    try checkIsNotOriginalPurchase(refund, permit: permit)
                    refund.positiveRefundConfirmed = true
                }
                refund.refundLink = ReceiptRefundLink(purchase: current)
            case .unlink:
                try detachItemRefund(refund)
                refund.refundLink = nil
            case .treatAsPurchase:
                guard refund.refundLink == nil, refund.positiveRefundConfirmed == true else {
                    throw ReceiptRefundLinkError.alreadyLinked
                }
                refund.positiveRefundConfirmed = nil
            }
            try database.run("UPDATE receipts SET payload = ? WHERE id = ?", [.blob(try encode(refund)), .text(refund.id.uuidString)])
            #if DEBUG
            try fault?(.beforeCommit)
            #endif
            try permit.check()
            return refund
        }
    }

    private func checkIsNotOriginalPurchase(_ record: ReceiptRecord, permit: ReceiptOperationPermit) throws {
        // A recoverable refund must not become a refund of another refund on restore.
        for row in try database.run("SELECT id FROM receipts WHERE id <> ?", [.text(record.id.uuidString)]) {
            try permit.check()
            guard case .text(let text) = row[0], let id = UUID(uuidString: text) else { throw ReceiptStoreError.corruptStore }
            if try load(id, includingDeleted: true)?.refundLink?.matches(record) == true {
                throw ReceiptRefundLinkError.isOriginalPurchase
            }
        }
    }

    /// Pair decisions commit together. nil removes the decision; empty states retain fresh
    /// concurrency tokens and prevent an old peer backup from reactivating an undone link.
    @discardableResult
    func applyPurchaseGroups(_ change: PurchaseGroupChange, permit: ReceiptOperationPermit? = nil) throws -> [UUID: ReceiptRecord] {
        try permit?.check()
        return try database.transaction(permit: permit) {
            var current: [UUID: ReceiptRecord] = [:]
            for id in change.expected.keys {
                try permit?.check()
                guard let record = try load(id) else { throw ReceiptStoreError.notFound }
                try Self.verifyAsset(record, db: database, cipher: cipher)
                current[id] = record
            }
            let updated = try change.updated(current)
            for record in updated.values {
                try permit?.check()
                try database.run("UPDATE receipts SET payload = ? WHERE id = ?",
                                 [.blob(try encode(record)), .text(record.id.uuidString)])
                #if DEBUG
                try fault?(.afterReceiptWrite)
                #endif
            }
            try permit?.check()
            return updated
        }
    }

    func savePurchaseLink(first: PurchaseEvidence, second: PurchaseEvidence,
                          expectedFirstLinks: UUID?, expectedSecondLinks: UUID?,
                          verdict: PurchaseLinkDecision.Verdict?, pack: PurchaseLinkDecision.Pack = .unknown,
                          priceEvidence: PurchasePriceEvidence? = nil,
                          separateSecond: Bool = false,
                          permit: ReceiptOperationPermit? = nil) throws -> [ReceiptRecord] {
        try permit?.check()
        return try database.transaction(permit: permit) {
            guard var a = try load(first.endpoint.receiptID),
                  var b = try load(second.endpoint.receiptID) else { throw ReceiptStoreError.notFound }
            guard first.revisionID == a.current.id, second.revisionID == b.current.id,
                  first.assetHash == a.asset.sha256, second.assetHash == b.asset.sha256,
                  a.purchaseLinks?.id == expectedFirstLinks,
                  b.purchaseLinks?.id == expectedSecondLinks else { throw ReceiptStoreError.editConflict }
            guard a.id != b.id else { throw ReceiptValidationError.invalidEvidence }
            if verdict != nil && PurchaseLinkEngine.purchases(a, line: first.endpoint.lineID,
                                                             b, line: second.endpoint.lineID) == nil {
                throw ReceiptValidationError.invalidEvidence
            }
            try Self.verifyAsset(a, db: database, cipher: cipher)
            try Self.verifyAsset(b, db: database, cipher: cipher)
            var left = a.purchaseLinks ?? PurchaseLinks()
            var right = b.purchaseLinks ?? PurchaseLinks()
            let shared = left.groups(for: first).intersection(right.groups(for: second))
            if verdict == .differentProduct && !shared.isEmpty {
                guard separateSecond else { throw ReceiptStoreError.editConflict }
                right.memberships?.removeAll { $0.member == second && shared.contains($0.id) }
            }
            left.decisions.removeAll { $0.connects(first.endpoint, second.endpoint) }
            right.decisions.removeAll { $0.connects(first.endpoint, second.endpoint) }
            if let verdict {
                let decision = PurchaseLinkDecision(id: UUID(), first: first, second: second,
                                                    verdict: verdict, pack: pack, priceEvidence: priceEvidence)
                left.decisions.append(decision)
                right.decisions.append(decision)
            }
            left.advance(from: a.purchaseLinks)
            right.advance(from: b.purchaseLinks)
            a.purchaseLinks = left; b.purchaseLinks = right
            if let priceEvidence {
                _ = try PurchasePriceComparison.compare(a, line: first.endpoint.lineID,
                                                       b, line: second.endpoint.lineID, evidence: priceEvidence)
            }
            for record in [a, b] {
                try database.run("UPDATE receipts SET payload = ? WHERE id = ?",
                                 [.blob(try encode(record)), .text(record.id.uuidString)])
                #if DEBUG
                try fault?(.afterReceiptWrite)
                #endif
            }
            #if DEBUG
            try fault?(.beforeCommit)
            #endif
            try permit?.check()
            return [a, b]
        }
    }

    private static let shoppingListContext = "Sliplet/shopping-list/v1"

    func shoppingList() throws -> ShoppingList {
        try Self.readShoppingList(database, cipher: cipher)
    }

    private static func readShoppingList(_ database: ReceiptSQLiteDatabase, cipher: ReceiptStoreCipher) throws -> ShoppingList {
        guard let row = try database.run("SELECT value FROM metadata WHERE name = 'shopping-list'").first else {
            return ShoppingList()
        }
        guard case .blob(let sealed) = row[0] else { throw ReceiptStoreError.corruptStore }
        let bytes = try cipher.open(sealed, context: Self.shoppingListContext)
        guard let list = try? JSONDecoder().decode(ShoppingList.self, from: bytes), list.isValid else {
            throw ReceiptStoreError.corruptStore
        }
        return list
    }

    func changeShoppingList(_ change: ShoppingList.Change, permit: ReceiptOperationPermit? = nil) throws -> ShoppingList {
        try database.transaction(permit: permit) {
            let previous = try shoppingList()
            var list = previous
            list.apply(change)
            if list != previous {
                try writeShoppingList(list)
                #if DEBUG
                try fault?(.beforeCommit)
                #endif
            }
            return list
        }
    }

    func addShoppingPurchase(_ purchase: PurchaseEndpoint, permit: ReceiptOperationPermit? = nil) throws -> ShoppingList.Selection {
        try database.transaction(permit: permit) {
            var list = try shoppingList()
            if let item = list.items.first(where: { $0.purchase == purchase }) {
                return ShoppingList.Selection(list: list, itemID: item.id)
            }
            guard let record = try load(purchase.receiptID),
                  let line = record.current.fields.items.first(where: { $0.id == purchase.lineID }) else {
                throw ReceiptStoreError.notFound
            }
            let item = ShoppingList.Item(name: line.paperName, purchase: purchase)
            list.apply(.insert(item, at: 0))
            try writeShoppingList(list)
            #if DEBUG
            try fault?(.beforeCommit)
            #endif
            return ShoppingList.Selection(list: list, itemID: item.id)
        }
    }

    private func writeShoppingList(_ list: ShoppingList) throws {
        guard list.isValid else { throw ReceiptStoreError.corruptStore }
        let bytes = try JSONEncoder().encode(list)
        guard bytes.count <= Self.maximumRecordBytes else { throw ReceiptStoreError.sizeLimit }
        let payload = try cipher.seal(bytes, context: Self.shoppingListContext)
        try database.run("INSERT INTO metadata(name, value) VALUES ('shopping-list', ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value",
                         [.blob(payload)])
    }

    func walletSettings() throws -> ReceiptWalletSettings {
        let rows = try database.run("SELECT value FROM metadata WHERE name = 'wallet-settings'")
        guard let row = rows.first else { return ReceiptWalletSettings() }
        guard case .blob(let sealed) = row[0] else { throw ReceiptStoreError.corruptStore }
        let bytes = try cipher.open(sealed, context: "RcpLens/wallet-settings/v1")
        do { return try JSONDecoder().decode(ReceiptWalletSettings.self, from: bytes) }
        catch { throw ReceiptStoreError.corruptStore }
    }

    func saveWalletSettings(_ settings: ReceiptWalletSettings, permit: ReceiptOperationPermit? = nil) throws {
        try permit?.check()
        let payload = try cipher.seal(JSONEncoder().encode(settings), context: "RcpLens/wallet-settings/v1")
        try database.transaction(permit: permit) {
            try database.run("INSERT INTO metadata(name, value) VALUES ('wallet-settings', ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value", [.blob(payload)])
            #if DEBUG
            try fault?(.beforeCommit)
            #endif
            try permit?.check()
        }
    }

    func walletCollections() throws -> [ReceiptWalletCollection] {
        try Self.readWalletCollections(database, cipher: cipher)
    }

    private static func readWalletCollections(_ database: ReceiptSQLiteDatabase, cipher: ReceiptStoreCipher) throws -> [ReceiptWalletCollection] {
        let rows = try database.run("SELECT value FROM metadata WHERE name = 'wallet-collections'")
        guard let row = rows.first else { return [] }
        guard case .blob(let sealed) = row[0] else { throw ReceiptStoreError.corruptStore }
        let bytes = try cipher.open(sealed, context: "RcpLens/wallet-collections/v1")
        guard let wallets = try? JSONDecoder().decode([ReceiptWalletCollection].self, from: bytes),
              Set(wallets.map(\.id)).count == wallets.count else { throw ReceiptStoreError.corruptStore }
        return wallets
    }

    func changeWalletCollections(_ change: ReceiptWalletCollectionChange, permit: ReceiptOperationPermit? = nil) throws -> [ReceiptWalletCollection] {
        try database.transaction(permit: permit) {
            for id in change.referencedReceipts {
                try permit?.check()
                let rows = try database.run("SELECT 1 FROM active_receipts WHERE id = ?", [.text(id.uuidString)])
                guard !rows.isEmpty else { throw ReceiptStoreError.notFound }
            }
            var wallets = try walletCollections()
            let previous = wallets
            try change.apply(to: &wallets)
            if wallets != previous { try writeWalletCollections(wallets) }
            #if DEBUG
            try fault?(.beforeCommit)
            #endif
            try permit?.check()
            return wallets
        }
    }

    private func writeWalletCollections(_ wallets: [ReceiptWalletCollection]) throws {
        let bytes = try JSONEncoder().encode(wallets)
        guard bytes.count <= Self.maximumRecordBytes else { throw ReceiptStoreError.sizeLimit }
        let sealed = try cipher.seal(bytes, context: "RcpLens/wallet-collections/v1")
        try database.run("INSERT INTO metadata(name, value) VALUES ('wallet-collections', ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value",
                         [.blob(sealed)])
    }

    /// Hard local user deletion, never a sync tombstone. Cascade removes the owned original asset.
    /// Idempotent so retrying after interrupted UI feedback is safe.
    func storageUsage() throws -> ReceiptStorageUsage.Database {
        try database.transaction {
            // length(BLOB) uses SQLite's stored length without reading the image into Swift.
            let rows = try database.run("""
                SELECT m.name IS NOT NULL, sum(length(a.payload)), sum(length(r.payload))
                FROM receipts r JOIN assets a ON a.receipt_id = r.id
                LEFT JOIN metadata m ON m.name = 'trash/' || r.id GROUP BY m.name IS NOT NULL
                """)
            var originals: Int64 = 0, records: Int64 = 0, deleted: Int64 = 0
            for row in rows {
                guard case .integer(let trashed) = row[0], case .integer(let images) = row[1],
                      case .integer(let history) = row[2] else { throw ReceiptStoreError.corruptStore }
                if trashed == 1 { deleted += images + history }
                else { originals += images; records += history }
            }
            let pending = try database.integer("""
                SELECT coalesce(sum(length(value)),0) FROM metadata
                WHERE name IN ('pending-import','pending-import-photo')
                """)
            let url = directory.appendingPathComponent("receipts.sqlite")
            guard let bytes = try url.resourceValues(forKeys: [.fileAllocatedSizeKey]).fileAllocatedSize
            else { throw CocoaError(.fileReadUnknown) }
            return .init(allocated: Int64(bytes), originals: originals, records: records,
                         pending: pending, deleted: deleted)
        }
    }

    struct DeletedReceipt: Identifiable, Codable, Equatable, Sendable {
        let id: UUID
        let token: UUID
        let expires: Date
        let merchant: String?
        let purchaseDate: ReceiptDate?
        let total: ReceiptMoney?
        let assignments: [UUID: Bool]
        let reminder: ReceiptReturnReminder?
    }

    private func trashEntries() throws -> [DeletedReceipt] {
        try database.run("SELECT name, value FROM metadata WHERE name GLOB 'trash/*'").map { row in
            guard case .text(let name) = row[0], case .blob(let sealed) = row[1] else { throw ReceiptStoreError.corruptStore }
            let bytes = try cipher.open(sealed, context: "Sliplet/v1/" + name)
            let entry = try JSONDecoder().decode(DeletedReceipt.self, from: bytes)
            guard name == "trash/" + entry.id.uuidString else { throw ReceiptStoreError.corruptStore }
            return entry
        }
    }

    @discardableResult
    func moveToTrash(_ expected: ReceiptRecord, now: Date = .now, permit: ReceiptOperationPermit) throws -> DeletedReceipt {
        try moveToTrash([expected], now: now, permit: permit)[0]
    }

    func moveToTrash(_ records: [ReceiptRecord], now: Date = .now, permit: ReceiptOperationPermit) throws -> [DeletedReceipt] {
        try database.transaction(permit: permit) {
            try trashInsideTransaction(records, now: now, permit: permit)
        }
    }

    private func trashInsideTransaction(_ records: [ReceiptRecord], now: Date,
                                        permit: ReceiptOperationPermit) throws -> [DeletedReceipt] {
        var wallets = try walletCollections()
        let previous = wallets
        let reminders = try returnReminders()
        var entries = [DeletedReceipt]()
        for expected in records {
            try permit.check()
            let id = expected.id
            guard let record = try load(id), record == expected else { throw ReceiptStoreError.editConflict }
            var assignments = [UUID: Bool]()
            for i in wallets.indices {
                if wallets[i].receipts.contains(id) { assignments[wallets[i].id] = true }
                if wallets[i].excludedReceipts?.contains(id) == true { assignments[wallets[i].id] = false }
                wallets[i].forgetReceipt(id)
            }
            let reminder = reminders[id]
            if reminder != nil { try writeReturnReminder(nil, for: id) }
            let fields = record.current.fields
            let entry = DeletedReceipt(id: id, token: UUID(), expires: now.addingTimeInterval(30 * 86400),
                                       merchant: fields.merchant, purchaseDate: fields.purchaseDate, total: fields.total,
                                       assignments: assignments, reminder: reminder)
            let name = "trash/" + id.uuidString
            let sealed = try cipher.seal(JSONEncoder().encode(entry), context: "Sliplet/v1/" + name)
            try database.run("INSERT INTO metadata(name,value) VALUES (?,?)", [.text(name), .blob(sealed)])
            #if DEBUG
            try fault?(.afterDelete)
            #endif
            entries.append(entry)
        }
        if wallets != previous { try writeWalletCollections(wallets) }
        return entries
    }

    private func eraseTrashed(_ id: UUID) throws {
        if let record = try load(id, includingDeleted: true) { try detachItemRefund(record) }
        #if DEBUG
        try markReplicaDeletion(id)
        #endif
        try database.run("DELETE FROM receipts WHERE id = ?", [.text(id.uuidString)])
        try database.run("DELETE FROM metadata WHERE name IN (?,?)",
                         [.text("trash/" + id.uuidString), .text(Self.savedEditPrefix + id.uuidString)])
    }

    func recentlyDeleted(now: Date = .now, permit: ReceiptOperationPermit) throws -> [DeletedReceipt] {
        try database.transaction(permit: permit) {
            let entries = try trashEntries()
            for entry in entries where entry.expires <= now {
                try permit.check()
                try eraseTrashed(entry.id)
            }
            return entries.filter { $0.expires > now }.sorted { $0.expires > $1.expires }
        }
    }

    enum TrashAction: Sendable { case restore, erase }
    func changeTrash(_ expected: DeletedReceipt, action: TrashAction, now: Date = .now,
                     permit: ReceiptOperationPermit) throws {
        try database.transaction(permit: permit) {
            guard let entry = try trashEntries().first(where: { $0.token == expected.token && $0.id == expected.id })
            else { throw ReceiptStoreError.editConflict }
            let id = entry.id
            switch action {
            case .erase:
                try eraseTrashed(id)
            case .restore:
                #if DEBUG
                if try hasReplica(), try deletion(id) != nil { throw ReceiptStoreError.editConflict }
                #endif
                guard entry.expires > now, let record = try load(id, includingDeleted: true) else { throw ReceiptStoreError.notFound }
                try Self.verifyAsset(record, db: database, cipher: cipher)
                var wallets = try walletCollections()
                let old = wallets
                for i in wallets.indices {
                    if let include = entry.assignments[wallets[i].id] { wallets[i].assign([id], include: include) }
                }
                if wallets != old { try writeWalletCollections(wallets) }
                if record.organization?.itemCare != nil, let restored = record.withoutItemNotifications.organization {
                    _ = try writeReceiptOrganization(restored, for: record)
                }
                if let reminder = entry.reminder {
                    try writeReturnReminder(.init(token: UUID(), returnBy: reminder.returnBy,
                                                  notifyAt: nil, handledAt: reminder.handledAt), for: id)
                }
                try database.run("DELETE FROM metadata WHERE name = ?", [.text("trash/" + id.uuidString)])
            }
            #if DEBUG
            try fault?(.beforeCommit)
            #endif
        }
    }

    func delete(id: UUID, permit: ReceiptOperationPermit? = nil) throws {
        try permit?.check()
        try database.transaction(permit: permit) {
            try permit?.check()
            try database.run("DELETE FROM metadata WHERE name = ?", [.text("trash/" + id.uuidString)])
            #if DEBUG
            try markReplicaDeletion(id)
            #endif
            if let record = try load(id, includingDeleted: true) { try detachItemRefund(record) }
            _ = try database.run("DELETE FROM receipts WHERE id = ?", [.text(id.uuidString)])
            try database.run("DELETE FROM metadata WHERE name = ?", [.text(Self.savedEditPrefix + id.uuidString)])
            try database.run("DELETE FROM metadata WHERE name = ?", [.text(Self.returnReminderPrefix + id.uuidString)])
            var wallets = try walletCollections()
            let affected = wallets.indices.filter {
                wallets[$0].receipts.contains(id) || wallets[$0].excludedReceipts?.contains(id) == true
            }
            for index in affected { wallets[index].forgetReceipt(id) }
            if !affected.isEmpty { try writeWalletCollections(wallets) }
            #if DEBUG
            try fault?(.afterDelete)
            try fault?(.beforeCommit)
            #endif
            try permit?.check()
        }
    }

    /// Explicit in-store local purge. Key is retained; no implicit recovery/reset is performed.
    func purgeAllReceipts() throws {
        try database.transaction {
            #if DEBUG
            if try hasReplica() { throw ReceiptStoreError.editConflict }
            #endif
            try database.run("DELETE FROM receipts")
            try database.run("DELETE FROM metadata WHERE name GLOB ?", [.text(Self.savedEditPrefix + "*")])
            try database.run("DELETE FROM metadata WHERE name GLOB ?", [.text(Self.returnReminderPrefix + "*")])
            try database.run("DELETE FROM metadata WHERE name = 'wallet-collections' OR name GLOB 'trash/*'")
        }
    }


    /// Snapshot records and encoded originals under one database lock; only encrypted frames touch disk.
    #if DEBUG || SLIPLET_EVALUATION
    struct EvaluationLabel: Codable {
        let fields: ReceiptFields
        let review: ReceiptRevision.Review
        let checked: Bool
        let sha256: Data

        init(_ record: ReceiptRecord) {
            fields = record.current.fields
            review = record.current.review
            checked = review == .sourceReviewed || record.current.reviewInput.flatMap {
                try? JSONDecoder().decode(ReceiptReviewDraft.self, from: $0)
            }?.sourceChecked == true
            sha256 = record.asset.sha256
        }
    }

    struct EvaluationManifest: Codable {
        let format: String
        let count: Int
    }

    /// Uses the backup frame encryption, with a distinct manifest that cannot be restored as a wallet.
    func exportEvaluation(to url: URL, password: String, permit: ReceiptOperationPermit) throws {
        try permit.check()
        guard !FileManager.default.fileExists(atPath: url.path) else { throw ReceiptBackupError.unavailable }
        do {
            try database.transaction(permit: permit) {
                let rows = try database.run("SELECT id FROM active_receipts ORDER BY updated_at DESC, id")
                let writer = try ReceiptBackupArchive.Writer(url: url, password: password)
                let manifest = EvaluationManifest(format: "sliplet-evaluation-v1", count: rows.count)
                try writer.write(JSONEncoder().encode(manifest), maximum: 1024, permit: permit)
                for row in rows {
                    try autoreleasepool {
                        try permit.check()
                        guard case .text(let key) = row[0], let id = UUID(uuidString: key),
                              let record = try load(id) else { throw ReceiptStoreError.corruptStore }
                        let bytes = try Self.asset(record, db: database, cipher: cipher)
                        guard bytes.count == record.asset.byteCount, Data(SHA256.hash(data: bytes)) == record.asset.sha256
                        else { throw ReceiptStoreError.corruptStore }
                        try writer.write(JSONEncoder().encode(EvaluationLabel(record)), maximum: Self.maximumRecordBytes, permit: permit)
                        try writer.write(bytes, maximum: Self.maximumAssetBytes, permit: permit)
                    }
                }
                try writer.finish()
            }
        } catch { try? FileManager.default.removeItem(at: url); throw error }
    }
    #endif

    // Each encrypted row starts with a fresh nonce on every write. Read only those
    // prefixes, in stable order. Original assets are immutable and owned by the record.
    private func backupRevision() throws -> Data {
        let rows = try database.run("""
            SELECT id, substr(payload,1,12) FROM active_receipts
            UNION ALL
            SELECT name, substr(value,1,12) FROM metadata
            WHERE name IN ('wallet-settings','shopping-list','wallet-collections')
               OR name GLOB 'receipt-return/*'
            ORDER BY 1
            """)
        var hash = SHA256()
        for row in rows {
            guard case .text(let id) = row[0], case .blob(let nonce) = row[1] else { throw ReceiptStoreError.corruptStore }
            hash.update(data: Data(id.utf8))
            hash.update(data: nonce)
        }
        return Data(hash.finalize())
    }

    private func backupHistory() throws -> BackupHistory? {
        guard let row = try database.run("SELECT value FROM metadata WHERE name = 'backup-history'").first else { return nil }
        guard case .blob(let bytes) = row[0] else { throw ReceiptStoreError.corruptStore }
        return try JSONDecoder().decode(BackupHistory.self, from: cipher.open(bytes, context: "Sliplet/backup-history/v1"))
    }

    func backupStatus() throws -> BackupStatus {
        try database.transaction {
            let history = try backupHistory()
            let changed = try history.map { $0.snapshot.revision != (try backupRevision()) } ?? false
            let edits = try database.integer("SELECT count(*) FROM active_receipts WHERE 'receipt-edit/' || id IN (SELECT name FROM metadata)")
            return BackupStatus(history: history, changed: changed, unfinishedEdits: Int(edits))
        }
    }

    private func writeBackupHistory(_ history: BackupHistory) throws {
        let data = try cipher.seal(JSONEncoder().encode(history), context: "Sliplet/backup-history/v1")
        try database.run("INSERT OR REPLACE INTO metadata(name,value) VALUES ('backup-history',?)", [.blob(data)])
    }

    func recordBackupExport(_ snapshot: BackupSnapshot, at date: Date) throws {
        try writeBackupHistory(BackupHistory(snapshot: snapshot, exportedAt: date))
    }

    func recordVerification(_ prepared: ReceiptPreparedBackup, permit: ReceiptOperationPermit) throws -> String {
        try database.transaction(permit: permit) {
            try permit.check()
            guard var history = try backupHistory() else { return "No export recorded on this device." }
            guard history.snapshot.archiveID == prepared.archiveID else {
                return prepared.manifest.createdAt < history.snapshot.createdAt
                    ? "Older than the latest export." : "Different from the latest export."
            }
            history.verifiedAt = Date()
            try writeBackupHistory(history)
            return "Matches the latest export."
        }
    }

    @discardableResult
    func exportBackup(to url: URL, password: String, permit: ReceiptOperationPermit, progress: ReceiptBackupProgress? = nil) throws -> BackupSnapshot {
        try permit.check()
        guard !FileManager.default.fileExists(atPath: url.path) else { throw ReceiptBackupError.unavailable }
        do {
            return try database.transaction(permit: permit) {
                let count = try database.integer("SELECT count(*) FROM active_receipts")
                guard count <= ReceiptBackupArchive.maximumReceipts else { throw ReceiptBackupError.limit }
                let list = try shoppingList()
                let wallets = try walletCollections()
                let writer = try ReceiptBackupArchive.Writer(url: url, password: password)
                let returns = try returnReminders().map { id, reminder in
                    ReceiptBackupReturn(receiptID: id, returnBy: reminder.returnBy, handledAt: reminder.handledAt)
                }
                let version = if !returns.isEmpty { 4 } else if !wallets.isEmpty { 3 } else { list.items.isEmpty ? 1 : 2 }
                let manifest = ReceiptBackupManifest(version: version,
                    storeSchema: Self.schemaVersion, createdAt: Date(), receiptCount: Int(count),
                    walletSettings: try walletSettings(), shoppingItemCount: list.items.isEmpty ? nil : list.items.count,
                    customWalletCount: wallets.isEmpty ? nil : wallets.count,
                    returnCount: returns.isEmpty ? nil : returns.count)
                try writer.write(JSONEncoder().encode(manifest), maximum: 16_384, permit: permit)
                // Query identities only. Never load every encrypted image into memory at once.
                progress?.update(.encrypting, 0, of: Int(count))
                for (index, row) in try database.run("SELECT id FROM active_receipts ORDER BY id").enumerated() {
                    try autoreleasepool {
                        try permit.check()
                        guard case .text(let text) = row[0], let id = UUID(uuidString: text), let record = try load(id) else {
                            throw ReceiptStoreError.corruptStore
                        }
                        let bytes = try Self.asset(record, db: database, cipher: cipher)
                        try Self.validateBackupEntry(record, bytes: bytes)
                        try writer.write(JSONEncoder().encode(record), maximum: Self.maximumRecordBytes, permit: permit)
                        try writer.write(bytes, maximum: Self.maximumAssetBytes, permit: permit)
                    }
                    progress?.update(.encrypting, index + 1, of: Int(count))
                }
                progress?.update(.finishing)
                if !list.items.isEmpty {
                    try writer.write(JSONEncoder().encode(list), maximum: Self.maximumRecordBytes, permit: permit)
                }
                if !wallets.isEmpty {
                    try writer.write(JSONEncoder().encode(wallets), maximum: Self.maximumRecordBytes, permit: permit)
                }
                if !returns.isEmpty {
                    try writer.write(JSONEncoder().encode(returns), maximum: Self.maximumRecordBytes, permit: permit)
                }
                try writer.finish()
                return BackupSnapshot(archiveID: writer.archiveID, revision: try backupRevision(), createdAt: manifest.createdAt)
            }
        } catch { try? FileManager.default.removeItem(at: url); throw error }
    }

    private static func validateBackupEntry(_ record: ReceiptRecord, bytes: Data) throws {
        try record.validate()
        guard bytes.count <= maximumAssetBytes, bytes.count == record.asset.byteCount,
              Data(SHA256.hash(data: bytes)) == record.asset.sha256,
              ["image/png", "image/jpeg", "image/heic", "image/heif", ReceiptPDFSource.mediaType].contains(record.asset.mediaType) else {
            throw ReceiptBackupError.invalidArchive
        }
        // Validate encoded originals, retaining the exact bytes/metadata; never re-encode or OCR them.
        let decoded = try ReceiptImage.decodeOriginal(bytes)
        guard decoded.mediaType == record.asset.mediaType else { throw ReceiptBackupError.invalidArchive }
        guard record.original.rawOCR.count <= 10_000, record.original.issues.count <= 10_000,
              record.original.rawParserOutput.count <= 2 * 1024 * 1024, record.revisions.count <= 1_000 else {
            throw ReceiptBackupError.limit
        }
        _ = try milliseconds(record.createdAt); _ = try milliseconds(record.updatedAt)
        _ = try milliseconds(record.original.capturedAt)
        for revision in record.revisions {
            _ = try milliseconds(revision.createdAt)
            guard revision.fields.items.count + revision.fields.adjustments.count <= 10_000 else { throw ReceiptBackupError.limit }
            if let input = revision.reviewInput {
                guard input.count <= 2 * 1024 * 1024 else { throw ReceiptBackupError.limit }
                let draft: ReceiptReviewDraft
                do { draft = try JSONDecoder().decode(ReceiptReviewDraft.self, from: input) }
                catch { throw ReceiptBackupError.invalidArchive }
                guard draft.lines.count <= 10_000, (draft.guidanceChecks?.count ?? 0) <= 10_000,
                      // A source check signs every line. Its value is already bounded by the review input.
                      draft.guidanceChecks?.allSatisfy({ $0.key.utf8.count <= 1_024 }) ?? true else {
                    throw ReceiptBackupError.limit
                }
                guard draft.fields == revision.fields, draft.canSaveDraft,
                      revision.review != .sourceReviewed || (draft.canFinalize && draft.sourceOpened && draft.sourceChecked) else { throw ReceiptBackupError.invalidArchive }
            }
        }
        if let plan = record.splitPlan, let finalized = plan.finalizedRevision {
            guard finalized == record.current.id else { throw ReceiptBackupError.invalidArchive }
            _ = try ReceiptSplitEngine.compute(record, plan: plan)
        }
    }

    /// Import into a task-owned empty encrypted store. The caller closes it before preview/merge.
    func stageBackup(from url: URL, password: String, permit: ReceiptOperationPermit, progress: ReceiptBackupProgress? = nil) throws -> (ReceiptBackupManifest, Data) {
        try permit.check()
        guard try database.integer("SELECT count(*) FROM receipts") == 0 else { throw ReceiptBackupError.invalidArchive }
        let reader = try ReceiptBackupArchive.Reader(url: url, password: password)
        let archiveID = reader.archiveID
        let manifest: ReceiptBackupManifest
        do { manifest = try JSONDecoder().decode(ReceiptBackupManifest.self, from: reader.read(maximum: 16_384, permit: permit)) }
        catch let error as ReceiptBackupError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch { throw ReceiptBackupError.invalidArchive }
        guard (1...4).contains(manifest.version), manifest.storeSchema == Self.schemaVersion else { throw ReceiptBackupError.unsupported }
        let shoppingCount = manifest.shoppingItemCount
        let walletCount = manifest.customWalletCount
        guard shoppingCount.map({ $0 > 0 }) ?? true, walletCount.map({ $0 > 0 }) ?? true,
              (manifest.version >= 2 || shoppingCount == nil),
              (manifest.version != 2 || shoppingCount != nil),
              (manifest.version >= 3 || walletCount == nil),
              (manifest.version != 3 || walletCount != nil),
              (manifest.version == 4) == (manifest.returnCount != nil),
              manifest.returnCount.map({ $0 > 0 && $0 <= manifest.receiptCount }) ?? true else { throw ReceiptBackupError.invalidArchive }
        guard (0...ReceiptBackupArchive.maximumReceipts).contains(manifest.receiptCount),
              manifest.createdAt.timeIntervalSince1970.isFinite else { throw ReceiptBackupError.limit }
        try database.transaction(permit: permit) {
            var ids = Set<UUID>(), assets = Set<UUID>()
            progress?.update(.checking, 0, of: manifest.receiptCount)
            for index in 0..<manifest.receiptCount {
                try autoreleasepool {
                    try permit.check()
                    let record: ReceiptRecord
                    do { record = try JSONDecoder().decode(ReceiptRecord.self, from: reader.read(maximum: Self.maximumRecordBytes, permit: permit)) }
                    catch let error as ReceiptBackupError { throw error }
                    catch is CancellationError { throw CancellationError() }
                    catch { throw ReceiptBackupError.invalidArchive }
                    let bytes = try reader.read(maximum: Self.maximumAssetBytes, permit: permit)
                    guard ids.insert(record.id).inserted, assets.insert(record.asset.id).inserted else { throw ReceiptBackupError.invalidArchive }
                    try Self.validateBackupEntry(record, bytes: bytes)
                    try insertBackupEntry(record, bytes: bytes)
                }
                progress?.update(.checking, index + 1, of: manifest.receiptCount)
            }
            if let shoppingCount {
                let bytes = try reader.read(maximum: Self.maximumRecordBytes, permit: permit)
                guard let list = try? JSONDecoder().decode(ShoppingList.self, from: bytes),
                      list.items.count == shoppingCount, list.isValid else { throw ReceiptBackupError.invalidArchive }
                try writeShoppingList(list)
            }
            if let walletCount {
                let bytes = try reader.read(maximum: Self.maximumRecordBytes, permit: permit)
                guard let wallets = try? JSONDecoder().decode([ReceiptWalletCollection].self, from: bytes),
                      wallets.count == walletCount else { throw ReceiptBackupError.invalidArchive }
                var walletIDs = Set<UUID>()
                var titleKeys = ReceiptWalletCollection.reservedTitleKeys
                for wallet in wallets {
                    try permit.check()
                    let exclusions = wallet.excludedReceipts ?? []
                    let title = ReceiptWalletCollection.title(wallet.title)
                    guard !title.isEmpty, title == wallet.title, wallet.rule?.isValid != false,
                          walletIDs.insert(wallet.id).inserted, titleKeys.insert(ReceiptWalletCollection.key(title)).inserted,
                          wallet.receipts.isSubset(of: ids), exclusions.isSubset(of: ids),
                          wallet.receipts.isDisjoint(with: exclusions) else { throw ReceiptBackupError.invalidArchive }
                }
                try writeWalletCollections(wallets)
            }
            if let count = manifest.returnCount {
                let bytes = try reader.read(maximum: Self.maximumRecordBytes, permit: permit)
                guard let entries = try? JSONDecoder().decode([ReceiptBackupReturn].self, from: bytes),
                      entries.count == count else { throw ReceiptBackupError.invalidArchive }
                var seen = Set<UUID>()
                for entry in entries {
                    try permit.check()
                    guard ids.contains(entry.receiptID), seen.insert(entry.receiptID).inserted else {
                        throw ReceiptBackupError.invalidArchive
                    }
                    let reminder = ReceiptReturnReminder(token: UUID(), returnBy: entry.returnBy,
                                                         notifyAt: nil, handledAt: entry.handledAt)
                    try writeReturnReminder(reminder, for: entry.receiptID)
                }
            }
            try reader.finish()
            let payload = try cipher.seal(JSONEncoder().encode(manifest.walletSettings), context: "RcpLens/wallet-settings/v1")
            try database.run("INSERT INTO metadata(name, value) VALUES ('wallet-settings', ?)", [.blob(payload)])
            try permit.check()
        }
        return (manifest, archiveID)
    }
    private func insertBackupEntry(_ source: ReceiptRecord, bytes: Data) throws {
        let record = source.withoutItemNotifications
        try database.run("INSERT INTO receipts (id, payload, updated_at) VALUES (?, ?, ?)",
            [.text(record.id.uuidString), .blob(try encode(record)), .integer(try Self.milliseconds(record.updatedAt))])
        #if DEBUG
        try fault?(.afterReceiptWrite)
        #endif
        let image = try cipher.seal(bytes, context: ReceiptStoreCipher.assetContext(record.asset.id, owner: record.id))
        try database.run("INSERT INTO assets (id, receipt_id, payload) VALUES (?, ?, ?)",
            [.text(record.asset.id.uuidString), .text(record.id.uuidString), .blob(image)])
    }
    private func withPrepared<T>(_ prepared: ReceiptPreparedBackup, _ body: (ReceiptSQLiteDatabase, ReceiptStoreCipher) throws -> T) throws -> T {
        let staged = try ReceiptSQLiteDatabase(url: prepared.directory.appendingPathComponent("receipts.sqlite"), create: false)
        defer { try? staged.close() }
        let stagingCipher = try ReceiptStoreCipher(key: prepared.key)
        try Self.verifyManifest(staged, stagingCipher)
        return try staged.transaction { try body(staged, stagingCipher) }
    }
    private func backupMergePlan(_ prepared: ReceiptPreparedBackup, staged: ReceiptSQLiteDatabase,
                                 stagingCipher: ReceiptStoreCipher, permit: ReceiptOperationPermit)
        throws -> (preview: ReceiptBackupPreview, shoppingList: ShoppingList?, wallets: [ReceiptWalletCollection]?) {
        let deletedIDs = Set(try trashEntries().map(\.id))
        let rows = try staged.run("SELECT id FROM receipts ORDER BY id")
        guard rows.count == prepared.manifest.receiptCount else { throw ReceiptBackupError.invalidArchive }
        var added = 0, skipped = 0, conflicts = 0
        var unrelatedReceiptIDs = Set<UUID>()
        var returns = try Self.readReturnReminders(staged, cipher: stagingCipher)
        guard returns.count == (prepared.manifest.returnCount ?? 0) else { throw ReceiptBackupError.invalidArchive }
        for row in rows {
            try permit.check()
            guard case .text(let text) = row[0], let id = UUID(uuidString: text),
                  let payloadRow = try staged.run("SELECT payload FROM receipts WHERE id = ?", [.text(text)]).first,
                  case .blob(let payload) = payloadRow[0] else { throw ReceiptBackupError.invalidArchive }
            let incoming = try Self.decode(payload, id: id, cipher: stagingCipher)
            #if DEBUG
            if try hasReplica(), try deletion(id) != nil {
                skipped += 1
                conflicts += 1
                returns.removeValue(forKey: id)
                unrelatedReceiptIDs.insert(id)
                continue
            }
            #endif
            if let existing = try load(id, includingDeleted: true) {
                // Respect local edits, including a reminder explicitly removed after export.
                returns.removeValue(forKey: id)
                skipped += 1
                if incoming != existing { conflicts += 1 }
                if incoming.asset != existing.asset || deletedIDs.contains(id) { unrelatedReceiptIDs.insert(id) }
            } else {
                guard try database.run("SELECT id FROM assets WHERE id = ?", [.text(incoming.asset.id.uuidString)]).isEmpty else {
                    throw ReceiptBackupError.assetCollision
                }
                added += 1
            }
        }
        var preview = ReceiptBackupPreview(total: rows.count, added: added, skipped: skipped, conflicts: conflicts)
        preview.returns = returns
        var shoppingToSave: ShoppingList?
        if let count = prepared.manifest.shoppingItemCount {
            let incoming = try Self.readShoppingList(staged, cipher: stagingCipher)
            guard incoming.items.count == count else { throw ReceiptBackupError.invalidArchive }
            let existing = try shoppingList()
            let merged = existing.addingMissingItems(from: incoming)
            let missingIDs = merged.items.dropFirst(existing.items.count).map(\.id)
            preview.shopping = .init(total: count, missingIDs: missingIDs)
            if !missingIDs.isEmpty { shoppingToSave = merged }
        }
        var walletsToSave: [ReceiptWalletCollection]?
        if let count = prepared.manifest.customWalletCount {
            let incoming = try Self.readWalletCollections(staged, cipher: stagingCipher)
            guard incoming.count == count else { throw ReceiptBackupError.invalidArchive }
            let existing = try walletCollections()
            let existingIDs = Set(existing.map(\.id))
            let existingTitles = Set(existing.map { ReceiptWalletCollection.key($0.title) })
            var additions: [ReceiptWalletCollection] = []
            var skippedAssignments = 0
            for var wallet in incoming {
                try permit.check()
                guard !existingIDs.contains(wallet.id),
                      !existingTitles.contains(ReceiptWalletCollection.key(wallet.title)) else { continue }
                let exclusions = wallet.excludedReceipts ?? []
                let unrelated = unrelatedReceiptIDs.intersection(wallet.receipts.union(exclusions))
                // The same receipt can have newer local edits, but a different original must not inherit an override.
                skippedAssignments += unrelated.count
                for id in unrelated { wallet.forgetReceipt(id) }
                additions.append(wallet)
            }
            preview.wallets = .init(total: count, additions: additions, skippedAssignments: skippedAssignments)
            if !additions.isEmpty { walletsToSave = existing + additions }
        }
        return (preview, shoppingToSave, walletsToSave)
    }
    func previewBackup(_ prepared: ReceiptPreparedBackup, permit: ReceiptOperationPermit) throws -> ReceiptBackupPreview {
        try withPrepared(prepared) { staged, stagingCipher in
            try database.transaction(permit: permit) {
                try backupMergePlan(prepared, staged: staged, stagingCipher: stagingCipher, permit: permit).preview
            }
        }
    }
    /// Restore re-encrypts additions with this device's key and commits them together.
    func mergeBackup(_ prepared: ReceiptPreparedBackup, expected: ReceiptBackupPreview,
                     permit: ReceiptOperationPermit, progress: ReceiptBackupProgress? = nil) throws -> ReceiptBackupPreview {
        try permit.check()
        return try withPrepared(prepared) { staged, stagingCipher in
            try database.transaction(permit: permit) {
                let (preview, mergedList, mergedWallets) = try backupMergePlan(prepared, staged: staged, stagingCipher: stagingCipher, permit: permit)
                guard preview == expected else { throw ReceiptBackupError.changedPreview }
                var restored = 0
                progress?.update(.restoring, restored, of: preview.added)
                for row in try staged.run("SELECT id FROM receipts ORDER BY id") {
                    try autoreleasepool {
                        try permit.check()
                        guard case .text(let text) = row[0], let id = UUID(uuidString: text) else { throw ReceiptBackupError.invalidArchive }
                        #if DEBUG
                        if try hasReplica(), try deletion(id) != nil { return }
                        #endif
                        if try load(id, includingDeleted: true) != nil { return }
                        guard let payloadRow = try staged.run("SELECT payload FROM receipts WHERE id = ?", [.text(text)]).first,
                              case .blob(let payload) = payloadRow[0] else { throw ReceiptBackupError.invalidArchive }
                        let record = try Self.decode(payload, id: id, cipher: stagingCipher)
                        let bytes = try Self.asset(record, db: staged, cipher: stagingCipher)
                        try Self.validateBackupEntry(record, bytes: bytes)
                        try insertBackupEntry(record, bytes: bytes)
                        restored += 1
                        progress?.update(.restoring, restored, of: preview.added)
                        if let reminder = preview.returns[id] {
                            try writeReturnReminder(reminder, for: id)
                        }
                    }
                }
                progress?.update(.saving)
                do {
                    if let mergedList { try writeShoppingList(mergedList) }
                    if let mergedWallets { try writeWalletCollections(mergedWallets) }
                } catch ReceiptStoreError.sizeLimit {
                    throw ReceiptBackupError.limit
                }
                #if DEBUG
                try fault?(.beforeCommit)
                #endif
                try permit.check()
                return preview
            }
        }
    }

    func close() throws { try database.close() }
}

#if DEBUG
// Only explicitly enrolled, disposable test databases get these triggers. Never start
// a transport from the store. An unacknowledged row represents the full revision chain.
extension ReceiptStore {
    func startOfflineReplica(scope: String) throws -> Int64 {
        do { return try enrollOrContinue(scope: scope) }
        catch ReceiptStoreError.authenticationFailed {
            try pauseReplica()
            throw ReceiptStoreError.authenticationFailed
        }
    }

    private func enrollOrContinue(scope: String) throws -> Int64 {
        try database.transaction {
            try database.run("CREATE TABLE IF NOT EXISTS replica_state (slot INTEGER PRIMARY KEY CHECK(slot=1), binding BLOB, position INTEGER NOT NULL, enabled INTEGER DEFAULT 1)")
            if try database.integer("SELECT count(*) FROM replica_state") == 0 {
                let binding = try cipher.seal(Data(scope.utf8), context: "replica/binding/v1")
                try database.run("INSERT INTO replica_state VALUES(1,?,0,1)", [.blob(binding)])
                try database.run("CREATE TABLE replica_pending (id TEXT PRIMARY KEY REFERENCES receipts(id) ON DELETE CASCADE)")
                try database.run("CREATE TABLE replica_removed (id TEXT PRIMARY KEY, marker BLOB NOT NULL, pending INTEGER NOT NULL)")
                try database.run("CREATE TABLE replica_review (id TEXT, position INTEGER, payload BLOB NOT NULL, PRIMARY KEY(id,position))")
                try database.run("""
                    CREATE TRIGGER replica_no_resurrection BEFORE INSERT ON receipts
                    WHEN EXISTS(SELECT 1 FROM replica_removed WHERE id=NEW.id)
                    BEGIN SELECT RAISE(ABORT,'retired identity'); END
                    """)
                for event in ["INSERT", "UPDATE"] {
                    try database.run("""
                        CREATE TRIGGER replica_\(event) AFTER \(event) ON receipts
                        BEGIN INSERT OR IGNORE INTO replica_pending VALUES(NEW.id); END
                        """)
                }
                try database.run("INSERT INTO replica_pending SELECT id FROM active_receipts")
            }
            return try replicaPosition(scope)
        }
    }

    private func replicaPosition(_ scope: String) throws -> Int64 {
        guard let row = try database.run("SELECT binding,position FROM replica_state WHERE slot=1 AND enabled=1").first,
              case .blob(let binding) = row[0], case .integer(let position) = row[1],
              try cipher.open(binding, context: "replica/binding/v1") == Data(scope.utf8)
        else { throw ReceiptStoreError.authenticationFailed }
        return position
    }

    // Cloud recognition response bodies stay on the originating device.
    private func replicaOriginal(_ original: ReceiptExtraction) -> ReceiptExtraction {
        guard [ReceiptModelPayload.jsonParser, ReceiptModelPayload.geminiParser].contains(original.parser) else {
            return original
        }
        return ReceiptExtraction(capturedAt: original.capturedAt, recognizer: original.recognizer,
            recognizerVersion: original.recognizerVersion, parser: original.parser, parserVersion: original.parserVersion,
            rawOCR: original.rawOCR, rawParserOutput: Data(), fields: original.fields, issues: original.issues,
            readingEvidence: original.readingEvidence)
    }

    func nextReplicaChange(scope: String) throws -> ReceiptRecord? {
        try database.transaction {
            _ = try replicaPosition(scope)
            guard let row = try database.run("""
                SELECT p.id FROM replica_pending p JOIN active_receipts r ON r.id=p.id
                WHERE p.id NOT IN (SELECT id FROM replica_removed) AND p.id NOT IN (SELECT id FROM replica_review)
                ORDER BY p.rowid LIMIT 1
                """).first else { return nil }
            guard case .text(let raw) = row[0], let id = UUID(uuidString: raw),
                  let record = try load(id) else { throw ReceiptStoreError.corruptStore }
            return ReceiptRecord(id: id, createdAt: record.createdAt, updatedAt: record.updatedAt,
                                 original: replicaOriginal(record.original), asset: record.asset, revisions: record.revisions)
        }
    }

    func acknowledgeReplicaChange(scope: String, id: UUID, revision: UUID) throws {
        try database.transaction {
            _ = try replicaPosition(scope)
            if try load(id)?.current.id == revision {
                try database.run("DELETE FROM replica_pending WHERE id=?", [.text(id.uuidString)])
            }
        }
    }

    func receiveReplicaChange(scope: String, position: Int64, record: ReceiptRecord, bytes: Data) throws {
        try database.transaction {
            let previous = try replicaPosition(scope)
            guard position > previous else { return }
            guard position == previous + 1, replicaOriginal(record.original) == record.original,
                  record.organization == nil, record.splitPlan == nil,
                  record.purchaseLinks == nil, record.refundLink == nil, record.positiveRefundConfirmed == nil
            else { throw ReceiptStoreError.editConflict }
            try Self.validateBackupEntry(record, bytes: bytes)
            let local = try load(record.id, includingDeleted: true)
            if let removed = try deletion(record.id) {
                if !removed.covers(record) {
                    try saveReview(.init(local: local, incoming: record, removed: removed), position: position)
                }
            } else if let local {
                try Self.verifyAsset(local, db: database, cipher: cipher)
                guard local.asset == record.asset, replicaOriginal(local.original) == record.original, local.createdAt == record.createdAt
                else { throw ReceiptStoreError.editConflict }
                if !local.revisions.starts(with: record.revisions) {
                    if try load(record.id) != nil, record.revisions.starts(with: local.revisions),
                       local.splitPlan == nil, local.purchaseLinks?.activeIDs.isEmpty != false, local.refundLink == nil,
                       local.positiveRefundConfirmed == nil, try savedEdit(for: record.id) == nil,
                       try !needsReview(record.id) {
                        let merged = ReceiptRecord(id: record.id, createdAt: record.createdAt, updatedAt: record.updatedAt,
                            original: local.original, asset: record.asset, revisions: record.revisions, organization: local.organization, purchaseLinks: local.purchaseLinks)
                        try database.run("UPDATE receipts SET payload=?, updated_at=? WHERE id=?",
                            [.blob(try encode(merged)), .integer(try Self.milliseconds(merged.updatedAt)), .text(merged.id.uuidString)])
                    } else {
                        try saveReview(.init(local: local, incoming: record, removed: nil), position: position)
                    }
                }
            } else {
                try insertBackupEntry(record, bytes: bytes)
            }
            if try load(record.id)?.current.id == record.current.id {
                try database.run("DELETE FROM replica_pending WHERE id=?", [.text(record.id.uuidString)])
            }
            try fault?(.beforeCommit)
            try database.run("UPDATE replica_state SET position=? WHERE slot=1", [.integer(position)])
        }
    }

    struct ReplicaRemoval: Codable, Sendable, Equatable {
        let id, asset: UUID
        let history: [UUID]
        var purchaseVersion: UUID?
        var groups: Set<UUID>?

        func covers(_ record: ReceiptRecord) -> Bool {
            id == record.id && asset == record.asset.id && history.starts(with: record.revisions.map(\.id))
        }
    }

    struct ReplicaReview: Codable, Sendable {
        let local, incoming: ReceiptRecord?
        let removed: ReplicaRemoval?
    }

    private func hasReplica() throws -> Bool {
        try database.integer("SELECT count(*) FROM sqlite_master WHERE type='table' AND name='replica_removed'") == 1
    }

    func pauseReplica() throws {
        try database.run("UPDATE replica_state SET enabled=0")
    }

    func resumeReplica(scope: String) throws {
        try database.transaction {
            try database.run("UPDATE replica_state SET enabled=1")
            _ = try replicaPosition(scope)
        }
    }

    private func needsReview(_ id: UUID) throws -> Bool {
        try !database.run("SELECT 1 FROM replica_review WHERE id=? LIMIT 1", [.text(id.uuidString)]).isEmpty
    }

    private func saveReview(_ review: ReplicaReview, position: Int64) throws {
        guard let id = review.incoming?.id ?? review.removed?.id else { throw ReceiptStoreError.corruptStore }
        let payload = try cipher.seal(JSONEncoder().encode(review), context: "review/v1/\(id)/\(position)")
        try database.run("INSERT OR IGNORE INTO replica_review VALUES(?,?,?)",
                         [.text(id.uuidString), .integer(position), .blob(payload)])
    }

    func replicaReviews(scope: String, id: UUID) throws -> [ReplicaReview] {
        _ = try replicaPosition(scope)
        return try database.run("SELECT position,payload FROM replica_review WHERE id=? ORDER BY position",
                                [.text(id.uuidString)]).map { row in
            guard case .integer(let position) = row[0], case .blob(let data) = row[1] else { throw ReceiptStoreError.corruptStore }
            return try JSONDecoder().decode(ReplicaReview.self, from: cipher.open(data, context: "review/v1/\(id)/\(position)"))
        }
    }

    private func deletion(_ id: UUID) throws -> ReplicaRemoval? {
        guard let row = try database.run("SELECT marker FROM replica_removed WHERE id=?", [.text(id.uuidString)]).first else { return nil }
        guard case .blob(let data) = row[0] else { throw ReceiptStoreError.corruptStore }
        return try JSONDecoder().decode(ReplicaRemoval.self, from: cipher.open(data, context: "removed/v1/\(id)"))
    }

    private func retire(_ marker: ReplicaRemoval, pending: Bool) throws {
        let data = try cipher.seal(JSONEncoder().encode(marker), context: "removed/v1/\(marker.id)")
        try database.run("INSERT INTO replica_removed VALUES(?,?,?)",
                         [.text(marker.id.uuidString), .blob(data), .integer(pending ? 1 : 0)])
    }

    private func markReplicaDeletion(_ id: UUID) throws {
        guard try hasReplica(), try deletion(id) == nil, let record = try load(id, includingDeleted: true) else { return }
        try retire(.init(id: id, asset: record.asset.id, history: record.revisions.map(\.id),
                         purchaseVersion: record.purchaseLinks?.id,
                         groups: record.purchaseLinks?.memberships.map { Set($0.map(\.id)) }), pending: true)
    }

    func pendingRemovals(scope: String) throws -> [ReplicaRemoval] {
        _ = try replicaPosition(scope)
        return try database.run("SELECT id FROM replica_removed WHERE pending=1").map { row in
            guard case .text(let text) = row[0], let id = UUID(uuidString: text),
                  let marker = try deletion(id) else { throw ReceiptStoreError.corruptStore }
            return marker
        }
    }

    // Fetch the permanent retirement set before any record replay, even for a fresh replica.
    func applyRemoval(scope: String, marker: ReplicaRemoval) throws {
        try database.transaction {
            _ = try replicaPosition(scope)
            let id = marker.id
            if try deletion(id) != nil {
                try database.run("UPDATE replica_removed SET pending=0 WHERE id=?", [.text(id.uuidString)])
                return
            }
            try retire(marker, pending: false)
            guard let local = try load(id, includingDeleted: true) else { return }
            let agreed = try linkCheckpoint(scope: scope).snapshot.details[id]
            let active = try load(id) != nil
            let localDetail = try replicaDetail(local, reminder: returnReminders()[id])
            if try !marker.covers(local) || local.purchaseLinks?.id != marker.purchaseVersion ||
                (active && localDetail != (agreed ?? .init())) || savedEdit(for: id) != nil || needsReview(id) {
                try saveReview(.init(local: local, incoming: nil, removed: marker), position: 0)
            } else if active {
                _ = try trashInsideTransaction([local], now: .now, permit: ReceiptOperationPermit())
            }
        }
    }

    // Compare the last agreed snapshot before replacing any linked state. Device notification
    // tokens and schedules never enter this representation.
    struct ReplicaLinks: Codable, Equatable, Sendable {
        struct Anchor: Codable, Equatable, Sendable {
            let asset, revision: UUID
            let digest: Data
        }
        struct Care: Codable, Equatable, Sendable {
            let lineID: UUID
            let status: ReceiptItemCare.Status
            let warranty, returns: ReceiptDate?
            let note: String?
            let refundID, refundAssetID: UUID?

            init(_ item: ReceiptItemCare) {
                lineID = item.lineID
                status = item.status
                warranty = item.warranty?.returnBy
                returns = item.returns?.returnBy
                note = item.note
                refundID = item.refundID
                refundAssetID = item.refundAssetID
            }

            func restored(over prior: ReceiptItemCare?) -> ReceiptItemCare {
                func reminder(_ day: ReceiptDate?, _ old: ReceiptReturnReminder?, warranty: Bool) -> ReceiptReturnReminder? {
                    guard let day else { return nil }
                    if let old, old.returnBy == day, status != .returned { return old }
                    return .init(token: UUID(), returnBy: day, notifyAt: nil, isWarranty: warranty)
                }
                return ReceiptItemCare(lineID: lineID, status: status,
                    warranty: reminder(warranty, prior?.warranty, warranty: true),
                    returns: reminder(returns, prior?.returns, warranty: false),
                    note: note, refundID: refundID, refundAssetID: refundAssetID)
            }
        }

        struct Details: Codable, Equatable, Sendable {
            var care: [Care]?
            var note: String?
            var tags: [String]?
            var starred: Bool?
            var archived: Bool?
            var split: ReceiptSplitPlan?
            var refund: ReceiptRefundLink?
            var confirmed: Bool?
            var deadline: ReceiptDate?
            var handled: Date?
            var purchases: PurchaseLinks?
        }
        var scope: String?
        var anchors: [UUID: Anchor] = [:]
        var details: [UUID: Details] = [:]
        var wallets: [ReceiptWalletCollection] = []
        var shopping = ShoppingList()
    }

    private func replicaDetail(_ record: ReceiptRecord, reminder: ReceiptReturnReminder?) -> ReplicaLinks.Details {
        return ReplicaLinks.Details(care: record.organization?.itemCare?.map(ReplicaLinks.Care.init),
                note: record.note, tags: record.organization?.tags, starred: record.isStarred ? true : nil,
                archived: record.isArchived ? true : nil, split: record.splitPlan, refund: record.refundLink,
                confirmed: record.positiveRefundConfirmed, deadline: reminder?.returnBy, handled: reminder?.handledAt, purchases: record.purchaseLinks)
    }

    private func linkedSnapshot(scope: String) throws -> ReplicaLinks {
        var result = ReplicaLinks(scope: scope)
        result.wallets = try walletCollections()
        result.shopping = try shoppingList()
        let reminders = try returnReminders()
        for row in try database.run("SELECT id FROM active_receipts") {
            guard case .text(let raw) = row[0], let id = UUID(uuidString: raw),
                  let record = try load(id), try !needsReview(id), try deletion(id) == nil
            else { throw ReceiptStoreError.editConflict }
            result.anchors[id] = .init(asset: record.asset.id, revision: record.current.id, digest: record.asset.sha256)
            let detail = replicaDetail(record, reminder: reminders[id])
            if detail != .init() { result.details[id] = detail }
        }
        return result
    }

    func replicaLinks(scope: String) throws -> ReplicaLinks {
        try database.transaction {
            _ = try replicaPosition(scope)
            return try linkedSnapshot(scope: scope)
        }
    }

    // Validate the whole graph before replacing even one encrypted receipt.
    private func validatePurchaseReplica(_ incoming: ReplicaLinks, replacing local: ReplicaLinks) throws {
        var groups: [UUID: Set<Data>] = [:]
        var pairIDs: [UUID: PurchaseLinkDecision] = [:]
        var retired = Set<UUID>()
        for id in Set(local.details.keys).union(incoming.details.keys) {
            let previous = local.details[id]?.purchases
            let next = incoming.details[id]?.purchases
            if let previous, previous != next {
                guard let next, next.version == 2, next.id != previous.id else { throw ReceiptStoreError.editConflict }
                let active = next.activeIDs
                let decisions = Dictionary(next.decisions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let members = Dictionary((next.memberships ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                guard (previous.retired ?? []).isSubset(of: next.retired ?? []),
                      previous.activeIDs.subtracting(active).isSubset(of: next.retired ?? []),
                      previous.decisions.allSatisfy({ !active.contains($0.id) || decisions[$0.id] == $0 }),
                      (previous.memberships ?? []).allSatisfy({ !active.contains($0.id) || members[$0.id] == $0 })
                else { throw ReceiptStoreError.editConflict }
            }
            guard let links = next else { continue }
            guard let owner = try load(id) else { throw ReceiptStoreError.editConflict }
            try links.validate(owner: owner)
            retired.formUnion(links.retired ?? [])
            for membership in links.memberships ?? [] {
                let member = membership.member
                guard member.matches(owner),
                      incoming.details[id]?.refund == nil, incoming.details[id]?.confirmed != true,
                      let item = owner.current.fields.items.first(where: { $0.id == member.endpoint.lineID }),
                      (item.amount?.minorUnits ?? 0) > 0, !item.sourceLineIDs.isEmpty,
                      Set(item.sourceLineIDs).isSubset(of: Set(owner.original.rawOCR.map(\.id))),
                      groups[membership.id, default: []].insert(member.assetHash).inserted else {
                    throw ReceiptStoreError.editConflict
                }
            }
            for decision in links.decisions {
                let peer = decision.first.endpoint.receiptID == id ? decision.second : decision.first
                let otherID = peer.endpoint.receiptID
                if let marker = try deletion(otherID), marker.history.contains(peer.revisionID) { continue }
                guard let mirror = incoming.details[otherID]?.purchases, mirror.decisions.contains(decision),
                      let peerAnchor = incoming.anchors[otherID], peerAnchor.digest == peer.assetHash,
                      pairIDs[decision.id] == nil || pairIDs[decision.id] == decision else {
                    throw ReceiptStoreError.editConflict
                }
                pairIDs[decision.id] = decision
                if decision.verdict == .differentProduct {
                    let source = decision.first.endpoint.receiptID == id ? decision.first : decision.second
                    // Exclusions survive revisions. Check endpoint identity, even on old evidence.
                    let ownGroups = (links.memberships ?? []).filter { $0.member.endpoint == source.endpoint }
                    let peerGroups = (mirror.memberships ?? []).filter { $0.member.endpoint == peer.endpoint }
                    guard Set(ownGroups.map(\.id)).isDisjoint(with: peerGroups.map(\.id)) else {
                        throw ReceiptStoreError.editConflict
                    }
                }
            }
        }
        guard Set(groups.keys).isDisjoint(with: pairIDs.keys) else { throw ReceiptStoreError.editConflict }
        let singletons = Set(groups.compactMap { $0.value.count == 1 ? $0.key : nil })
        if !singletons.isSubset(of: retired) {
            for row in try database.run("SELECT id FROM replica_removed") {
                guard case .text(let raw) = row[0], let id = UUID(uuidString: raw) else { throw ReceiptStoreError.corruptStore }
                retired.formUnion(try deletion(id)?.groups ?? [])
            }
            guard singletons.isSubset(of: retired) else { throw ReceiptStoreError.editConflict }
        }
    }

    struct LinkCheckpoint: Codable, Sendable {
        let sequence: Int64
        let snapshot: ReplicaLinks
    }

    func linkCheckpoint(scope: String) throws -> LinkCheckpoint {
        _ = try replicaPosition(scope)
        guard let row = try database.run("SELECT value FROM metadata WHERE name='replica-links-v1'").first else {
            return .init(sequence: 0, snapshot: .init())
        }
        guard case .blob(let data) = row[0] else { throw ReceiptStoreError.corruptStore }
        let bytes = try cipher.open(data, context: "\(scope)/links/checkpoint/v1")
        let saved = try JSONDecoder().decode(LinkCheckpoint.self, from: bytes)
        guard saved.sequence > 0, saved.snapshot.scope == scope else { throw ReceiptStoreError.authenticationFailed }
        return saved
    }

    // Only advance after an acknowledged write or a successful atomic import.
    func acceptLinks(scope: String, incoming: ReplicaLinks, sequence: Int64) throws {
        try database.transaction {
            let previous = try linkCheckpoint(scope: scope)
            guard sequence > 0, sequence >= previous.sequence else { throw ReceiptStoreError.editConflict }
            if sequence == previous.sequence {
                guard incoming == previous.snapshot else { throw ReceiptStoreError.editConflict }
                return
            }
            try mergeLinks(scope: scope, incoming: incoming, base: previous.snapshot)
            guard try linkedSnapshot(scope: scope) == incoming else { throw ReceiptStoreError.editConflict }
            let checkpoint = LinkCheckpoint(sequence: sequence, snapshot: incoming)
            let sealed = try cipher.seal(JSONEncoder().encode(checkpoint), context: "\(scope)/links/checkpoint/v1")
            try database.run("INSERT OR REPLACE INTO metadata(name,value) VALUES('replica-links-v1',?)", [.blob(sealed)])
            try fault?(.beforeCommit)
        }
    }

    private func mergeLinks(scope: String, incoming: ReplicaLinks, base: ReplicaLinks) throws {
        let local = try linkedSnapshot(scope: scope)
        guard incoming.scope == scope, base == ReplicaLinks() || base.scope == scope else {
            throw ReceiptStoreError.authenticationFailed
        }
        if local == incoming { return }
        var agreed = base.details
        for id in base.details.keys where local.anchors[id] == nil {
            if try deletion(id) != nil { agreed.removeValue(forKey: id) }
        }
        guard local.anchors == incoming.anchors, local.details == agreed,
              local.wallets == base.wallets, local.shopping == base.shopping,
              incoming.shopping.isValid, Set(incoming.details.keys).isSubset(of: local.anchors.keys)
        else { throw ReceiptStoreError.editConflict }
        try validatePurchaseReplica(incoming, replacing: local)
        var checked = [ReceiptWalletCollection]()
        for wallet in incoming.wallets {
            let exclusions = wallet.excludedReceipts ?? []
            guard wallet.receipts.isDisjoint(with: exclusions),
                  wallet.receipts.union(exclusions).isSubset(of: local.anchors.keys)
            else { throw ReceiptStoreError.editConflict }
            try ReceiptWalletCollectionChange.create(id: wallet.id, title: wallet.title, color: wallet.color,
                receipts: wallet.receipts, rule: wallet.rule).apply(to: &checked)
        }
        for item in incoming.shopping.items {
            if let purchase = item.purchase {
                guard let owner = try load(purchase.receiptID),
                      owner.current.fields.items.contains(where: { $0.id == purchase.lineID })
                else { throw ReceiptStoreError.editConflict }
            }
        }
        let reminders = try returnReminders()
        for id in Set(local.details.keys).union(incoming.details.keys) {
            guard var record = try load(id) else { throw ReceiptStoreError.editConflict }
            let detail = incoming.details[id] ?? .init()
            let care = try detail.care?.map { row in
                if let refundID = row.refundID {
                    guard let refund = try load(refundID), refund.asset.id == row.refundAssetID,
                          incoming.details[refundID]?.refund?.matches(record) == true
                    else { throw ReceiptStoreError.editConflict }
                }
                return row.restored(over: record.care(for: row.lineID))
            }
            let organization = ReceiptOrganization(archived: detail.archived == true, starred: detail.starred == true,
                                                   note: detail.note, tags: detail.tags, itemCare: care)
            record.organization = organization == ReceiptOrganization() ? nil : organization
            record.purchaseLinks = detail.purchases
            record.splitPlan = detail.split
            record.refundLink = detail.refund
            record.positiveRefundConfirmed = detail.confirmed
            if let plan = detail.split {
                let items = Set(record.current.fields.items.map(\.id))
                guard Set(plan.assignments.keys).isSubset(of: items),
                      Set(plan.policies.map(\.id)).isSubset(of: record.current.fields.adjustments.map(\.id)),
                      plan.policies.allSatisfy({ $0.target != .selectedPurchases || Set($0.selectedIDs).isSubset(of: items) })
                else { throw ReceiptStoreError.editConflict }
                if let finalized = plan.finalizedRevision {
                    guard finalized == record.current.id else { throw ReceiptStoreError.editConflict }
                    _ = try ReceiptSplitEngine.compute(record, plan: plan)
                }
            }
            if let link = detail.refund {
                guard var purchase = try load(link.purchaseID), link.matches(purchase) else { throw ReceiptStoreError.editConflict }
                purchase.refundLink = incoming.details[purchase.id]?.refund
                purchase.positiveRefundConfirmed = incoming.details[purchase.id]?.confirmed
                guard ReceiptRefundLink.canLink(record, to: purchase) else { throw ReceiptStoreError.editConflict }
            }
            if detail != local.details[id] {
                try database.run("UPDATE receipts SET payload=? WHERE id=?", [.blob(try encode(record)), .text(id.uuidString)])
                if let date = detail.deadline {
                    let old = reminders[id]
                    let retain = old?.returnBy == date && old?.handledAt == detail.handled
                    try writeReturnReminder(.init(token: retain ? (old?.token ?? UUID()) : UUID(), returnBy: date,
                        notifyAt: retain ? old?.notifyAt : nil, handledAt: detail.handled), for: id)
                } else {
                    guard detail.handled == nil else { throw ReceiptStoreError.editConflict }
                    try writeReturnReminder(nil, for: id)
                }
            }
        }
        try writeWalletCollections(incoming.wallets)
        try writeShoppingList(incoming.shopping)
    }
}
#endif
