import Foundation

/// Identity is a saved purchase row, not a description or a model-generated SKU.
struct PurchaseEndpoint: Codable, Equatable, Hashable, Sendable, Identifiable {
    let receiptID: UUID
    let lineID: UUID
    var id: Self { self }
}

struct PurchaseEvidence: Codable, Equatable, Sendable {
    let endpoint: PurchaseEndpoint
    let revisionID: UUID
    let assetHash: Data

    init(record: ReceiptRecord, lineID: UUID) {
        endpoint = PurchaseEndpoint(receiptID: record.id, lineID: lineID)
        revisionID = record.current.id
        assetHash = record.asset.sha256
    }

    func matches(_ record: ReceiptRecord) -> Bool {
        record.id == endpoint.receiptID && record.current.id == revisionID &&
            record.asset.sha256 == assetHash && record.current.fields.items.contains { $0.id == endpoint.lineID }
    }
}

struct PurchaseLinkDecision: Codable, Equatable, Sendable, Identifiable {
    enum Verdict: String, Codable, Sendable { case sameProduct, differentProduct }
    enum Pack: String, Codable, Sendable { case same, different, unknown }
    let id: UUID
    let first: PurchaseEvidence
    let second: PurchaseEvidence
    let verdict: Verdict
    let pack: Pack
    var priceEvidence: PurchasePriceEvidence? = nil

    func connects(_ a: PurchaseEndpoint, _ b: PurchaseEndpoint) -> Bool {
        Set([first.endpoint, second.endpoint]) == Set([a, b])
    }

}

/// Mirrored in both encrypted receipt payloads. A link resolves only when both agree.
struct PurchaseLinks: Codable, Equatable, Sendable {
    var version = 1
    var id = UUID()
    var decisions: [PurchaseLinkDecision] = []
    var memberships: [PurchaseMembership]?
    // Version 1 had no retirement information. A removal is local to this receipt,
    // so separating one member never dissolves the group for the remaining members.
    var retired: Set<UUID>?
    var undoOf: UUID?

    var activeIDs: Set<UUID> {
        Set(decisions.map(\.id)).union((memberships ?? []).map(\.id))
    }

    mutating func advance(from old: Self?, undo: Bool = false) {
        version = 2
        id = UUID()
        undoOf = undo ? old?.id : nil
        let removed = (old?.activeIDs ?? []).subtracting(activeIDs)
        let markers = (old?.retired ?? []).union(removed)
        retired = markers.isEmpty ? nil : markers
    }

    func groups(for evidence: PurchaseEvidence) -> Set<UUID> {
        Set((memberships ?? []).compactMap { $0.member == evidence ? $0.id : nil })
    }

    func validate(owner: ReceiptRecord) throws {
        guard version == 2 || (version == 1 && retired == nil && undoOf == nil),
              undoOf != id, (retired ?? []).isDisjoint(with: activeIDs),
              activeIDs.count == decisions.count + (memberships?.count ?? 0),
              decisions.count <= 1_000,
              Set(decisions.map(\.id)).count == decisions.count else {
            throw ReceiptValidationError.invalidEvidence
        }
        if let memberships {
            guard memberships.count <= 1_000, Set(memberships.map(\.id)).count == memberships.count else {
                throw ReceiptValidationError.invalidEvidence
            }
            for entry in memberships {
                let member = entry.member
                guard member.endpoint.receiptID == owner.id, member.assetHash == owner.asset.sha256,
                      owner.revisions.contains(where: {
                          $0.id == member.revisionID && $0.fields.items.contains { $0.id == member.endpoint.lineID }
                      }) else { throw ReceiptValidationError.invalidEvidence }
            }
        }
        var pairs = Set<Set<PurchaseEndpoint>>()
        for decision in decisions {
            let a = decision.first, b = decision.second
            if let price = decision.priceEvidence {
                guard decision.verdict == .sameProduct, decision.pack == .same,
                      price.firstUnit != .unknown, price.secondUnit != .unknown,
                      price.firstUnit.standard == price.secondUnit.standard, price.tax != .unknown else {
                    throw ReceiptValidationError.invalidEvidence
                }
            }
            guard a.endpoint.receiptID != b.endpoint.receiptID,
                  a.assetHash.count == 32, b.assetHash.count == 32,
                  a.assetHash != b.assetHash,
                  pairs.insert(Set([a.endpoint, b.endpoint])).inserted,
                  let local = [a, b].first(where: { $0.endpoint.receiptID == owner.id }),
                  owner.revisions.contains(where: {
                      $0.id == local.revisionID && $0.fields.items.contains { $0.id == local.endpoint.lineID }
                  }), local.assetHash == owner.asset.sha256 else {
                throw ReceiptValidationError.invalidEvidence
            }
        }
    }
}

enum PurchaseLinkEngine {
    enum Reason: Equatable { case sameStoreCode, sameStoreDescription }

    /// Discovery only. Even matching codes do not confirm package or product identity.
    static func candidate(_ first: ReceiptRecord, line firstID: UUID,
                          _ second: ReceiptRecord, line secondID: UUID) -> Reason? {
        guard decision(first, line: firstID, second, line: secondID) == nil,
              let (a, b) = purchases(first, line: firstID, second, line: secondID),
              let merchant = normalized(first.current.fields.merchant),
              merchant == normalized(second.current.fields.merchant) else { return nil }
        let firstCode = normalized(a.sku), secondCode = normalized(b.sku)
        if let firstCode, let secondCode {
            return firstCode == secondCode ? .sameStoreCode : nil
        }
        // A missing code is not evidence that two conflicting codes are equivalent.
        guard let name = normalized(a.description), name == normalized(b.description) else { return nil }
        return .sameStoreDescription
    }

    static func purchases(_ first: ReceiptRecord, line firstID: UUID,
                          _ second: ReceiptRecord, line secondID: UUID) -> (ReceiptLine, ReceiptLine)? {
        guard first.id != second.id, first.asset.sha256 != second.asset.sha256,
              let a = first.current.fields.items.first(where: { $0.id == firstID }),
              let b = second.current.fields.items.first(where: { $0.id == secondID }),
              let amountA = a.amount, let amountB = b.amount,
              amountA.minorUnits > 0, amountB.minorUnits > 0 else { return nil }
        return (a, b)
    }

    /// Direct confirmed pair only. Never infer transitive identity or comparable prices.
    static func decision(_ first: ReceiptRecord, line firstID: UUID,
                         _ second: ReceiptRecord, line secondID: UUID) -> PurchaseLinkDecision? {
        guard purchases(first, line: firstID, second, line: secondID) != nil else { return nil }
        let a = PurchaseEndpoint(receiptID: first.id, lineID: firstID)
        let b = PurchaseEndpoint(receiptID: second.id, lineID: secondID)
        guard let decision = first.purchaseLinks?.decisions.first(where: { $0.connects(a, b) }),
              second.purchaseLinks?.decisions.contains(decision) == true,
              [decision.first, decision.second].allSatisfy({ $0.matches(first) || $0.matches(second) }) else { return nil }
        return decision
    }

    private static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let folded = value.precomposedStringWithCompatibilityMapping.lowercased()
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return folded.isEmpty ? nil : folded
    }
}

struct PurchaseHistoryEntry: Identifiable {
    let record: ReceiptRecord
    let line: ReceiptLine
    var id: PurchaseEndpoint { PurchaseEndpoint(receiptID: record.id, lineID: line.id) }

    var evidence: PurchaseEvidence { PurchaseEvidence(record: record, lineID: line.id) }
    var groupIDs: Set<UUID> { record.purchaseLinks?.groups(for: evidence) ?? [] }
    var isPurchase: Bool {
        record.refundLink == nil && record.positiveRefundConfirmed != true &&
        (record.current.fields.total?.minorUnits ?? 1) > 0 && (line.amount?.minorUnits ?? 0) > 0
    }

    func excluded(with other: Self) -> Bool {
        [record, other.record].contains { receipt in
            receipt.purchaseLinks?.decisions.contains {
                $0.verdict == .differentProduct && $0.connects(id, other.id)
            } == true
        }
    }

    func confirmed(with other: Self) -> Bool {
        guard isPurchase, other.isPurchase, record.id != other.record.id,
              record.asset.sha256 != other.record.asset.sha256, !excluded(with: other) else { return false }
        return !groupIDs.isDisjoint(with: other.groupIDs) ||
            PurchaseLinkEngine.decision(record, line: line.id, other.record, line: other.line.id)?.verdict == .sameProduct
    }

    static func entries(for endpoint: PurchaseEndpoint, in records: [ReceiptRecord]) -> [Self] {
        guard let source = records.first(where: { $0.id == endpoint.receiptID }),
              let item = source.current.fields.items.first(where: { $0.id == endpoint.lineID }) else { return [] }
        let current = Self(record: source, line: item)
        guard current.isPurchase else { return [] }
        let groups = current.groupIDs
        return records.sorted(by: ReceiptHistory.newestFirst).filter {
            $0.id != source.id && $0.asset.sha256 != source.asset.sha256
        }.flatMap { record in
            record.current.fields.items.compactMap { line -> Self? in
                let peer = Self(record: record, line: line)
                guard peer.isPurchase, !current.excluded(with: peer) else { return nil }
                guard !groups.isDisjoint(with: peer.groupIDs) ||
                    PurchaseLinkEngine.decision(source, line: endpoint.lineID, record, line: line.id)?.verdict == .sameProduct ||
                    PurchaseLinkEngine.candidate(source, line: endpoint.lineID, record, line: line.id) != nil else { return nil }
                return peer
            }
        }
    }
}

struct PurchaseHistorySummary {
    struct Comparison: Identifiable {
        let id: UUID
        let newer: PurchaseHistoryEntry
        let older: PurchaseHistoryEntry
        let prices: PurchasePriceComparison.Result
    }

    let confirmed: Set<PurchaseEndpoint>
    let occasions: Int
    let lastDate: ReceiptDate?
    let undated: Int
    let comparisons: [Comparison]

    init(current: PurchaseHistoryEntry, entries: [PurchaseHistoryEntry]) {
        let peers = entries.filter { $0.confirmed(with: current) }
        confirmed = Set(peers.map(\.id))
        let rows = ([current] + peers).sorted { ReceiptHistory.newestFirst($0.record, $1.record) }
        occasions = Set(rows.map(\.record.id)).count
        lastDate = rows.first?.record.current.fields.purchaseDate
        undated = Set(rows.filter { $0.record.current.fields.purchaseDate == nil }.map(\.record.id)).count

        // A saved comparison belongs to exactly two rows. Never pool rates across packs or tax bases.
        let members = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var recent = [Comparison]()
        for row in rows where row.record.current.fields.purchaseDate != nil {
            for link in row.record.purchaseLinks?.decisions ?? [] where link.priceEvidence != nil {
                guard link.first.endpoint == row.id || link.second.endpoint == row.id,
                      let peer = members[link.first.endpoint == row.id ? link.second.endpoint : link.first.endpoint],
                      peer.record.current.fields.purchaseDate != nil,
                      ReceiptHistory.newestFirst(row.record, peer.record),
                      !row.excluded(with: peer),
                      let evidence = PurchasePriceComparison.savedEvidence(row.record, line: row.line.id,
                                                                          peer.record, line: peer.line.id),
                      let result = try? PurchasePriceComparison.compare(row.record, line: row.line.id, peer.record,
                                                                        line: peer.line.id, evidence: evidence) else { continue }
                recent.append(.init(id: link.id, newer: row, older: peer, prices: result))
            }
        }
        comparisons = Array(recent.prefix(3))
    }
}
