#if DEBUG
import SwiftUI
import UIKit
import CryptoKit

/// Fictional native visual-review scenarios, isolated from both production and private-test stores.
@MainActor enum SyntheticNativePreview {
    static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("--t05-synthetic-preview") }
    static var mode: String {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--t05-synthetic-preview"), i + 1 < args.count else { return "wallet" }
        return args[i + 1]
    }
    static var readyURL: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("t05-synthetic-preview.json") }
    static func fixture(index: Int, forImport: Bool = false) -> (Data, ReceiptReviewDraft) {
        if mode == "split" {
            var d = ReceiptReviewDraft()
            d.merchant = "FICTIONAL SPLIT STORE"; d.date = "2026-10-08"; d.currency = "CAD"
            d.lines = [
                .init(id: UUID(), kind: "purchase", name: "FICTIONAL APPLES", quantity: "", amount: "10.01", sourceLineIDs: [], taxMarker: "H?"),
                .init(id: UUID(), kind: "purchase", name: "FICTIONAL TEA", quantity: "", amount: "4.99", sourceLineIDs: []),
                .init(id: UUID(), kind: "tax", name: "FICTIONAL TAX", quantity: "", amount: "0.63", sourceLineIDs: [])]
            d.subtotal = "15.00"; d.total = "15.63"; d.sourceOpened = true; d.sourceChecked = true
            if ProcessInfo.processInfo.arguments.contains("--long-column-fixture") {
                d.merchant = "FICTIONAL MARKET AND HOUSEHOLD SUPPLIES"
                d.lines[0].name = "FICTIONAL EXTRA LARGE FAMILY PACK OF ORGANIC APPLES"
                d.lines[0].amount = "1240.01"
                d.subtotal = "1245.00"; d.total = "1245.63"
            }
            if ProcessInfo.processInfo.arguments.contains("--split-two-taxes") {
                d.lines.append(.init(id: UUID(), kind: "tax", name: "SECOND FICTIONAL TAX",
                                     quantity: "", amount: "0.40", sourceLineIDs: []))
                d.total = "16.03"
            }
            if ProcessInfo.processInfo.arguments.contains("--p1105-many-items") {
                for index in 1...12 {
                    d.lines.insert(.init(id: UUID(), kind: "purchase", name: "FICTIONAL EXTRA ITEM \(index)", quantity: "", amount: "1.01", sourceLineIDs: []), at: d.lines.count - 1)
                }
                d.subtotal = "27.12"; d.total = "27.75"
            }
            if ProcessInfo.processInfo.arguments.contains("--discount-layout-fixture") {
                d.merchant = "COSTCO"
                d.lines[0].sku = "81234"
                d.lines[0].quantity = "2"
                d.lines[0].unit = "each"
                d.lines[0].unitPriceText = "5.00"
                d.lines[0].taxMarker = "A"
                d.lines[2].name = "A=GST"
                d.lines.append(.init(id: UUID(), kind: "discount", name: "910001 / 81234", quantity: "", amount: "-1.00", sourceLineIDs: []))
                d.lines.append(.init(id: UUID(), kind: "discount", name: "FICTIONAL COUPON", quantity: "", amount: "-0.20", sourceLineIDs: []))
                d.lines.append(.init(id: UUID(), kind: "discount", name: "FICTIONAL LOYALTY SAVINGS", quantity: "", amount: "-0.50", sourceLineIDs: [], discountScope: .subtotal))
                d.total = "13.93"
            }
            let legend = d.merchant == "COSTCO" ? ["A = TAXED"] : []
            let content = [d.merchant, d.date + " CAD"] + legend + d.lines.map { $0.name + " " + $0.amount }
                + ["SUBTOTAL " + d.subtotal, "TOTAL " + d.total, "FICTIONAL TEST — NOT A PURCHASE"]
            let size = CGSize(width: 800, height: CGFloat(max(800, content.count * 75 + 70)))
            let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
            let bytes = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
                UIColor.white.setFill(); UIRectFill(CGRect(origin: .zero, size: size))
                for (index, line) in content.enumerated() {
                    (line as NSString).draw(at: CGPoint(x: 35, y: 35 + index * 75), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 28, weight: .regular), .foregroundColor: UIColor.black])
                }
            }
            return (bytes, d)
        }
        let merchant: String
        if ProcessInfo.processInfo.arguments.contains("--overview-long-merchant") {
            let merchants = [
                "Fictional Northline Musical Instruments and Recording Equipment Cooperative",
                "Shop",
                "Café"
            ]
            merchant = merchants[mode == "purchase-history" ? 0 : index % merchants.count]
        } else if mode == "purchase-history" {
            merchant = "FICTIONAL HISTORY STORE"
        } else {
            merchant = ["SYNTHETIC CORNER", "SYNTHETIC MARKET", "SYNTHETIC STORE"][index % 3]
        }
        let date: String
        if ProcessInfo.processInfo.arguments.contains("--annual-years"), index == 1 {
            date = "2024-02-29"
        } else if ProcessInfo.processInfo.arguments.contains("--p1405-undated") {
            date = ""
        } else if ProcessInfo.processInfo.arguments.contains("--today-wallet"), index < 2 {
            let day = Calendar.current.date(byAdding: .day, value: -index, to: Date())!
            date = ReceiptBrowsingFilter.key(day)
        } else {
            date = String(format: "2026-10-%02d", mode == "refunds" ? 5 + index : 7 - index % 3)
        }
        let historyScrollFixture = mode == "purchase-history" && ProcessInfo.processInfo.arguments.contains("--history-long-receipt")
        let mixedPriceFixture = mode == "purchase-history" && ProcessInfo.processInfo.arguments.contains("--p1801-mixed-prices")
        let historyItem = mixedPriceFixture ? "TEST ITEM ORGANIC WHOLE GRAIN BREAKFAST CEREAL FAMILY PACK" : "TEST ITEM"
        let refund = mode == "refunds" && index > 0
        let names: [String]
        if refund {
            names = ["TEST REFUND"]
        } else if mode == "long-wallet", ProcessInfo.processInfo.arguments.contains("--search-long-paper") {
            names = ["TEST MILK"] + (1...30).map { "TEST GROCERY \($0)" }
        } else if mode == "long", index == 1, ProcessInfo.processInfo.arguments.contains("--long-share-fixture") {
            names = (1...48).map { "TEST GROCERY \($0)" }
        } else if historyScrollFixture && index == 1 {
            names = (1...18).map { "TEST GROCERY \($0)" } + [historyItem]
        } else if index % 3 == 1 && mode != "purchase-history" || mode == "long-wallet" {
            names = ["TEST APPLES", "TEST BREAD", "TEST MILK", "TEST RICE", "TEST EGGS", "TEST COFFEE", "TEST PEARS", "TEST TEA"]
        } else {
            names = [historyItem]
        }
        let positiveRefund = refund && index == 1 && ProcessInfo.processInfo.arguments.contains("--p3103-positive-refund")
        let lineAmount = refund ? (positiveRefund ? 450 : -450) : 1234
        let amount = ExactInput.format(Int64(names.count * lineAmount))
        let linePrice = ExactInput.format(Int64(lineAmount))
        let priceFixture = mode == "purchase-history" && ProcessInfo.processInfo.arguments.contains("--p1004-price-fixture")
        let currency = mixedPriceFixture && index == 2 ? "USD" : "CAD"
        let printedRate = (priceFixture || mixedPriceFixture) && currency == "CAD"
        let unit = mixedPriceFixture && index == 1 ? "kg" : "each"
        let content = [merchant, date + " " + currency] + names.map { $0 + (printedRate ? " 2 \(unit) @6.17 \(linePrice)" : " \(linePrice)") } + ["SUBTOTAL " + amount, "TOTAL " + amount]
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 720, height: CGFloat(content.count * 76 + 100)), format: format).pngData { _ in
            UIColor.white.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: 720, height: 480))
            for (i, line) in content.enumerated() {
                (line as NSString).draw(at: CGPoint(x: forImport ? 46 : 40, y: 50 + i * 76), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 32, weight: .regular), .foregroundColor: UIColor.black])
            }
        }
        var d = ReceiptReviewDraft(); d.merchant = merchant; d.date = date; d.currency = currency
        d.lines = names.map { name in
            var line = EditableReceiptLine(id: UUID(), kind: "purchase", name: name,
                quantity: printedRate ? "2" : "", amount: linePrice, sourceLineIDs: [])
            if (historyScrollFixture || mixedPriceFixture) && name == historyItem { line.sku = "123456" }
            if printedRate { line.unitPriceText = "6.17"; line.unit = unit }
            return line
        }
        d.subtotal = amount; d.total = amount; d.sourceOpened = true; d.sourceChecked = true
        return (image, d)
    }
    static func demoFixture(index: Int) -> (Data, ReceiptReviewDraft) {
        var draft = ReceiptReviewDraft()
        draft.merchant = String(format: "DEMO %02d · %@", index + 1, ["NO FRILLS", "COSTCO", "T&T"][index % 3])
        draft.date = ["2026-10-08", "2026-10-07", "2026-10-06", "2026-10-05", "2026-10-04", "2026-10-03", "2026-10-02", "2026-10-01", "2026-09-30", "2026-09-29"][index]
        draft.currency = "CAD"
        let names = ["DEMO APPLES", "DEMO BREAD", "DEMO MILK", "DEMO RICE", "DEMO EGGS", "DEMO COFFEE", "DEMO PEARS", "DEMO TEA"]
        let amounts = (0..<(index % 4 == 3 ? 8 : index % 4 + 2)).map { Int64(349 + index * 83 + $0 * 137) }
        draft.lines = amounts.enumerated().map { slot, amount in
            .init(id: UUID(), kind: "purchase", name: names[slot], quantity: "1", amount: ExactInput.format(amount), sourceLineIDs: [])
        }
        let subtotal = amounts.reduce(0, +)
        if index % 2 == 1 {
            draft.lines.append(.init(id: UUID(), kind: "discount", name: "DEMO COUPON", quantity: "", amount: "-1.99", sourceLineIDs: []))
        }
        draft.subtotal = ExactInput.format(subtotal); draft.total = ExactInput.format(subtotal - (index % 2 == 1 ? 199 : 0))
        draft.sourceOpened = true; draft.sourceChecked = true
        let content = [draft.merchant, draft.date + " CAD", "FICTIONAL SAMPLE — NOT A REAL PURCHASE"]
            + draft.lines.map { $0.name + " " + $0.amount } + ["SUBTOTAL " + draft.subtotal, "TOTAL " + draft.total]
        let size = CGSize(width: 900, height: CGFloat(content.count * 62 + 100))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let bytes = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            UIColor.white.setFill(); UIRectFill(CGRect(origin: .zero, size: size))
            for (line, text) in content.enumerated() {
                (text as NSString).draw(at: CGPoint(x: 36, y: 40 + line * 62), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 25, weight: .regular), .foregroundColor: UIColor.black])
            }
        }
        return (bytes, draft)
    }
    static func addRequestedDemoReceipts(_ workspace: ReceiptWorkspace) async {
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.arguments.contains("--add-demo-receipts") else { return }
        let ready = readyURL.deletingLastPathComponent().appendingPathComponent("demo-receipts-added.json")
        try? FileManager.default.removeItem(at: ready)
        for _ in 0..<200 {
            if workspace.availability == .ready { break }
            try? await Task.sleep(for: .milliseconds(25))
        }
        let added = await workspace.addFictionalDemoReceipts()
        try? JSONSerialization.data(withJSONObject: ["added": added, "requested": 10, "total": workspace.receipts.count], options: [.sortedKeys]).write(to: ready, options: .atomic)
        #endif
    }
    static func run(_ workspace: ReceiptWorkspace) async {
        guard enabled, !Task.isCancelled else { return }
        try? FileManager.default.removeItem(at: readyURL)
        for _ in 0..<100 {
            if workspace.availability == .ready { break }
            try? await Task.sleep(for: .milliseconds(25))
        }
        guard !Task.isCancelled else { return }
        if mode == "wallet-navigation" {
            await workspace.seedSyntheticPreview(count: 36)
        } else if mode == "wallet-months" {
            let requested = Int(ProcessInfo.processInfo.environment["SLIPLET_PREVIEW_COUNT"] ?? "50") ?? 50
            await workspace.seedSyntheticPreview(count: min(1000, max(1, requested)))
        } else if mode != "resume" { await workspace.seedSyntheticPreview(count: (mode == "library" || mode == "search-large") ? 500 : mode == "many" ? 30 : (mode == "one" || mode == "split") ? 1 : mode == "two" ? 2 : (["empty", "search-import"].contains(mode) ? 0 : 3)) }
        if mode == "empty", ProcessInfo.processInfo.arguments.contains("--camera-full-inbox") {
            for index in 0..<SharedReceiptInbox.maximumCount {
                _ = try? workspace.sharedInbox.add(demoFixture(index: index).0)
            }
            await workspace.refreshSharedReceipts()
        }
        if mode == "elastic" { _ = await workspace.addFictionalDemoReceipts() }
        guard !Task.isCancelled else { return }
        let initialReceipt = switch mode {
        case "long": workspace.orderedReceipts.dropFirst().first
        case "refunds": workspace.orderedReceipts.last(where: ReceiptRefundLink.isPurchase)
        default: workspace.orderedReceipts.first
        }
        if let receipt = initialReceipt,
           ["detail", "review", "source", "long", "split", "refunds"].contains(mode) || mode.hasPrefix("correction-") {
            workspace.open(receipt)
            for _ in 0..<100 {
                if workspace.flow == .detail && workspace.image != nil { break }
                try? await Task.sleep(for: .milliseconds(25))
            }
            if mode == "review" || mode.hasPrefix("correction-") { workspace.edit() }
            if mode == "source" { workspace.showSource(ids: receipt.original.fields.items.first?.sourceLineIDs ?? []) }
        }
        if mode == "library" || ProcessInfo.processInfo.arguments.contains("--start-in-search") { workspace.searching = true }
        try? JSONSerialization.data(withJSONObject: ["mode":mode,"count":workspace.receipts.count,"ready":true], options: [.sortedKeys]).write(to: readyURL, options: .atomic)
        if mode == "motion", workspace.orderedReceipts.count == 3 {
            let records = workspace.orderedReceipts
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            workspace.open(records[1])
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            workspace.backToWallet()
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            // Older top paper travels downward; the middle paper above travels upward.
            workspace.open(records[2])
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            workspace.backToWallet()
        }

    }
}

extension ReceiptWorkspace {
    func seedSyntheticPreview(count: Int) async {
        guard SyntheticNativePreview.enabled else { return }
        await seedFictionalRecordsForPreview(count: count)
    }
}
#endif
