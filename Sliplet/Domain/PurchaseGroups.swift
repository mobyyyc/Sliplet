import Foundation

/// Each receipt stores only its own member, including the revision explicitly reviewed.
struct PurchaseMembership: Codable, Equatable, Sendable {
    let id: UUID
    let member: PurchaseEvidence
}

struct PurchaseGroupChoice: Sendable {
    let id: UUID
    let members: [PurchaseEvidence]
    let verdict: PurchaseLinkDecision.Verdict
}

struct PurchaseGroupChange: Sendable {
    let expected: [UUID: ReceiptRecord]
    private let choices: [PurchaseGroupChoice]
    private let restore: [UUID: ReceiptRecord]?

    init(choices: [PurchaseGroupChoice], records: [UUID: ReceiptRecord]) {
        let ids = Set(choices.flatMap { $0.members.map(\.endpoint.receiptID) })
        expected = records.filter { ids.contains($0.key) }
        self.choices = choices
        restore = nil
    }

    private init(after: [UUID: ReceiptRecord], before: [UUID: ReceiptRecord]) {
        expected = after
        restore = before
        choices = []
    }

    func updated(_ current: [UUID: ReceiptRecord]) throws -> [UUID: ReceiptRecord] {
        guard !current.isEmpty, current.keys == expected.keys else { throw ReceiptStoreError.editConflict }
        var result = current
        for (id, record) in current {
            guard let old = expected[id], old.current.id == record.current.id,
                  old.asset == record.asset, old.purchaseLinks == record.purchaseLinks,
                  old.refundLink == record.refundLink, old.positiveRefundConfirmed == record.positiveRefundConfirmed,
                  old.organization == record.organization else { throw ReceiptStoreError.editConflict }
            if let restore {
                var links = restore[id]?.purchaseLinks ?? PurchaseLinks()
                links.advance(from: record.purchaseLinks, undo: true)
                result[id]?.purchaseLinks = links
            }
        }
        if restore != nil { return result }
        var used = Set<PurchaseEndpoint>()
        var ids = Set(current.values.flatMap { ($0.purchaseLinks?.memberships ?? []).map(\.id) })
        for choice in choices {
            try Task.checkCancellation()
            let members = choice.members
            let endpoints = Set(members.map(\.endpoint))
            guard members.count >= 2, ids.insert(choice.id).inserted,
                  Set(members.map(\.assetHash)).count == members.count,
                  used.isDisjoint(with: endpoints),
                  choice.verdict == .sameProduct || members.count == 2 else {
                throw ReceiptValidationError.invalidEvidence
            }
            used.formUnion(endpoints)
            var priorGroups = Set<UUID>()
            for member in members {
                guard let record = current[member.endpoint.receiptID], member.matches(record),
                      record.refundLink == nil, record.positiveRefundConfirmed != true,
                      (record.current.fields.total?.minorUnits ?? 0) > 0,
                      let line = record.current.fields.items.first(where: { $0.id == member.endpoint.lineID }),
                      (line.amount?.minorUnits ?? 0) > 0, !line.sourceLineIDs.isEmpty,
                      Set(line.sourceLineIDs).isSubset(of: Set(record.original.rawOCR.map(\.id))) else {
                    throw ReceiptStoreError.editConflict
                }
                let groups = record.purchaseLinks?.groups(for: member) ?? []
                if choice.verdict == .differentProduct && !groups.isDisjoint(with: priorGroups) {
                    throw ReceiptStoreError.editConflict
                }
                priorGroups.formUnion(groups)
                for decision in record.purchaseLinks?.decisions ?? []
                    where endpoints.contains(decision.first.endpoint) && endpoints.contains(decision.second.endpoint) {
                    guard decision.verdict == .sameProduct && choice.verdict == .sameProduct else {
                        throw ReceiptStoreError.editConflict
                    }
                }
            }
            for member in members {
                let key = member.endpoint.receiptID
                var links = result[key]?.purchaseLinks ?? PurchaseLinks()
                if choice.verdict == .sameProduct {
                    if links.memberships == nil { links.memberships = [] }
                    links.memberships?.append(.init(id: choice.id, member: member))
                } else {
                    links.decisions.append(.init(id: choice.id, first: members[0], second: members[1],
                                                 verdict: .differentProduct, pack: .unknown))
                }
                links.advance(from: current[key]?.purchaseLinks)
                result[key]?.purchaseLinks = links
            }
        }
        return result
    }

    func undo(after: [UUID: ReceiptRecord]) -> Self? {
        restore == nil ? Self(after: after, before: expected) : nil
    }
}

struct PurchaseGroupDraft: Identifiable {
    struct Row: Identifiable {
        let evidence: PurchaseEvidence
        let hint: String?
        var id: PurchaseEndpoint { evidence.endpoint }
    }
    let id = UUID()
    var rows: [Row]
    var removed = Set<PurchaseEndpoint>()
    var verdict: PurchaseLinkDecision.Verdict?
    var included: [Row] { rows.filter { !removed.contains($0.id) } }

    var choice: PurchaseGroupChoice? {
        guard let verdict, included.count >= 2,
              verdict == .sameProduct || included.count == 2 else { return nil }
        return .init(id: id, members: included.map(\.evidence), verdict: verdict)
    }

    mutating func toggle(_ endpoint: PurchaseEndpoint) {
        verdict = nil
        if !removed.insert(endpoint).inserted { removed.remove(endpoint) }
    }

    mutating func split() -> Self? {
        let separate = rows.filter { removed.contains($0.id) }
        guard separate.count >= 2, !included.isEmpty else { return nil }
        let keptAnchor = rows.first?.id == included.first?.id
        rows = keptAnchor ? included : included.map { Row(evidence: $0.evidence, hint: nil) }
        removed.removeAll()
        verdict = nil
        return Self(rows: separate.map { Row(evidence: $0.evidence, hint: "Separated for review") })
    }

    // Only direct comparisons to the anchor. No connected-component inference.
    static func proposals(_ pairs: [PurchaseShortlist.Candidate], records: [UUID: ReceiptRecord],
                          local: PurchaseMatchProgress, cloud: PurchaseMatchProgress) -> [Self] {
        let byAnchor = Dictionary(grouping: pairs, by: { $0.first.endpoint })
        var visited = Set<PurchaseEndpoint>(), output = [Self]()
        var excluded = [PurchaseEndpoint: Set<PurchaseEndpoint>]()
        for record in records.values {
            for decision in record.purchaseLinks?.decisions ?? [] where decision.verdict == .differentProduct {
                excluded[decision.first.endpoint, default: []].insert(decision.second.endpoint)
                excluded[decision.second.endpoint, default: []].insert(decision.first.endpoint)
            }
        }
        for pair in pairs where !visited.contains(pair.first.endpoint) {
            let anchor = pair.first
            visited.insert(anchor.endpoint)
            var rows = [Row(evidence: anchor, hint: nil)]
            var receipts: Set<UUID> = [anchor.endpoint.receiptID]
            var blocked = excluded[anchor.endpoint] ?? []
            for comparison in byAnchor[anchor.endpoint] ?? [] {
                let peer = comparison.second
                guard !visited.contains(peer.endpoint), !blocked.contains(peer.endpoint),
                      receipts.insert(peer.endpoint.receiptID).inserted else { continue }
                var reasons = [comparison.reason.rawValue]
                if local.decisions[comparison.input] == true { reasons.append("Apple Intelligence") }
                if cloud.decisions[comparison.input] == true { reasons.append("Cloud suggestion") }
                rows.append(Row(evidence: peer, hint: reasons.joined(separator: " · ")))
                visited.insert(peer.endpoint)
                blocked.formUnion(excluded[peer.endpoint] ?? [])
            }
            if rows.count > 1 { output.append(Self(rows: rows)) }
        }
        return output
    }
}
