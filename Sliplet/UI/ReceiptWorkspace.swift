import CryptoKit
import Foundation
import Observation
import UIKit

/// Main-actor presentation state. Only explicit user actions persist receipts or wallet preferences.
@MainActor @Observable
final class ReceiptWorkspace {
    enum Availability: Equatable { case closed, opening, ready, failed(String) }
    enum Flow: Equatable { case wallet, loading, preparingUpload, reading, review, detail, failed }
    // Per process, deliberately survives lock/suspend and scene recreation.
    @ObservationIgnored var firstWalletPresentation = true
    var availability: Availability = .closed
    var flow: Flow = .wallet {
        didSet {
            if flow != .detail { saveConfirmationID = nil }
            if flow != .wallet { walletFeedback = nil }
        }
    }
    var saveConfirmationID: UUID?
    var saveConfirmationTitle: String? {
        guard flow == .detail, !privacyCovered, let revision = selected?.current,
              revision.id == saveConfirmationID else { return nil }
        return revision.review == .draft ? String(localized: "Draft saved") : String(localized: "Receipt saved")
    }
    private(set) var purchaseSnapshotVersion = 0
    var receipts: [ReceiptRecord] = [] { didSet {
        purchaseSnapshotVersion += 1
        if let preparedSearchIndex { searchIndex = preparedSearchIndex; self.preparedSearchIndex = nil }
        else { searchIndex.update(receipts) }
        orderedReceipts = searchIndex.orderedRecords
        refreshWalletSummaries()
        refreshWalletPreviews()
        activeSavedDrafts = orderedReceipts.filter { !$0.isArchived && walletPreviews[$0.id]?.isComplete == false }
        let previousWallet = walletLayout
        browseMerchants = Array(Set(receipts.compactMap { $0.current.fields.merchant })).sorted()
        browseTags = ReceiptTags.uniqueNames(orderedReceipts.lazy.flatMap(\.tags)).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
        browseMonths = Array(Set(receipts.compactMap(ReceiptHistory.monthKey))).sorted(by: >)
        var titles = Dictionary(uniqueKeysWithValues: walletLayout.sections.map { ($0.id, $0.title) })
        for month in browseMonths where titles[month] == nil { titles[month] = ReceiptHistory.monthTitle(month) }
        browseMonthTitles = titles
        refreshBrowsing()
        if walletReceipts.isEmpty {
            walletFocus = nil; walletAnchorID = nil; walletAnchorY = nil; walletScrollOffset = nil
        }
        if let anchor = walletAnchorID, let previousIndex = previousWallet.indexByID[anchor], !walletReceipts.isEmpty {
            let nextID = walletLayout.indexByID[anchor] == nil
                ? walletLayout.receiptIDs[min(previousIndex, walletReceipts.count - 1)] : anchor
            let nextIndex = walletLayout.indexByID[nextID]!
            if nextID != anchor || previousWallet.offsets[previousIndex] != walletLayout.offsets[nextIndex] {
                walletFocus = ReceiptWalletFocus(receiptID: nextID, y: walletAnchorY)
            }
        }
    } }
    private(set) var searchIndex = ReceiptSearchIndex()
    @ObservationIgnored private var preparedSearchIndex: ReceiptSearchIndex?
    private(set) var orderedReceipts: [ReceiptRecord] = []
    private(set) var activeSavedDrafts: [ReceiptRecord] = []
    // The review inbox spans all wallets, independently of browsing filters.
    var reviewInboxCount: Int {
        (hasPendingImport ? 1 : 0) + sharedReceiptIDs.count + activeSavedDrafts.count
    }
    private struct SavedDraftNavigation {
        let walletFocus: ReceiptWalletFocus?
        var remaining: [UUID]
        var returnsFromReviewToWallet = true
    }
    private var savedDraftNavigation: SavedDraftNavigation?
    var openedFromSavedDraftShortcut: Bool { savedDraftNavigation != nil }
    var nextDraftIDs: [UUID] {
        guard let navigation = savedDraftNavigation, !navigation.returnsFromReviewToWallet,
              flow == .detail, !searching, !privacyCovered, active else { return [] }
        let eligible = Set(activeSavedDrafts.map(\.id))
        return navigation.remaining.filter { eligible.contains($0) && $0 != selected?.id }
    }

    func reviewNextDraft() {
        let remaining = nextDraftIDs
        guard !saving, let id = remaining.first,
              let record = activeSavedDrafts.first(where: { $0.id == id }) else { return }
        let focus = savedDraftNavigation?.walletFocus
        open(record, match: nil, resumeReview: true)
        savedDraftNavigation = SavedDraftNavigation(walletFocus: focus, remaining: Array(remaining.dropFirst()))
    }

    var savedDraftOpenError: String?
    nonisolated private static func isActiveSavedDraft(_ record: ReceiptRecord) -> Bool {
        !record.isArchived && !ReceiptCompletion.isComplete(record)
    }
    private(set) var purchaseOverviewRevision = 0
    private(set) var walletScope: ReceiptWalletScope = .all
    private(set) var customWallets: [ReceiptWalletCollection] = []
    private var walletMemberIDs: [UUID: Set<UUID>] = [:]
    private(set) var walletSummaries: [ReceiptWalletSummary] = []
    @ObservationIgnored private var walletPositions: [ReceiptWalletScope: CGFloat] = [:]
    private(set) var walletReceipts: [ReceiptRecord] = [] {
        didSet { purchaseOverviewRevision += 1 }
    }
    var overviewScopeTitle: String {
        hasBrowseFilters ? "\(walletSummary.title) · Filtered" : walletSummary.title
    }
    private(set) var walletLayout = ReceiptWalletLayout()
    private(set) var walletPreviews: [UUID: ReceiptWalletPreview] = [:]
    @ObservationIgnored private var walletPreviewLocale = Locale.current
    @ObservationIgnored private var preparedWalletPreviews: (locale: Locale, previews: [UUID: ReceiptWalletPreview])?
    struct WalletPapers {
        let records: [ReceiptRecord]
        let layout: ReceiptWalletLayout
    }
    private(set) var adjacentPapers: [ReceiptWalletScope: WalletPapers] = [:]
    var walletPages: [ReceiptWalletSummary] {
        guard let i = walletSummaries.firstIndex(where: { $0.scope == walletScope }) else { return [walletSummary] }
        return Array(walletSummaries[max(0, i - 1)..<min(walletSummaries.count, i + 2)])
    }
    private var walletGroupingDay = ReceiptBrowsingPeriod.today()
    @ObservationIgnored var walletScrollOffset: CGFloat?
    @ObservationIgnored var walletAnchorID: UUID?
    @ObservationIgnored var walletAnchorY: CGFloat?
    var walletFocus: ReceiptWalletFocus?
    var walletJumpID: String?
    var searching = false
    var browsingFilter = ReceiptBrowsingFilter() { didSet { if browsingFilter != oldValue { refreshBrowsing(resetAnchor: true) } } }
    private var hasPurchaseFilters: Bool { merchantFilter != .all || monthFilter != .all || browsingFilter.active }
    var hasBrowseFilters: Bool { hasPurchaseFilters || includeArchived || collection != "All receipts" }
    private var queryText = ""
    private(set) var displayedQuery = ""
    private(set) var updatingSearch = false
    @ObservationIgnored private var searchTask: Task<Void, Never>?

    // Programmatic changes (including dismissal) must update the snapshot synchronously.
    var searchQuery: String {
        get { queryText }
        set {
            guard newValue != queryText || updatingSearch else { return }
            queryText = newValue
            refreshBrowsing(resetAnchor: true, queryChanged: true)
        }
    }

    func editSearchQuery(_ text: String) {
        guard searching, active, !privacyCovered, text != queryText else { return }
        queryText = text
        refreshBrowsing(resetAnchor: true, queryChanged: true, typing: true)
    }

    var searchFiltersExpanded = false
    var searchReturnID: String?
    var browseAnchor: ReceiptBrowsingAnchor?
    private(set) var browsing = ReceiptBrowsingSnapshot()
    private(set) var hasArchivedSearchMatch = false
    private(set) var hasMatchOutsidePurchaseFilters = false
    private(set) var browseMerchants: [String] = []
    private(set) var browseTags: [String] = []
    private(set) var browseMonths: [String] = []
    private(set) var browseMonthTitles: [String: String] = [:]
    private(set) var browseDateTitle: String?
    private(set) var browseAmountTitle: String?
    private(set) var browseVersion = 0
    @ObservationIgnored private var updatingBrowseFilters = false
    var includeArchived = false { didSet { if includeArchived != oldValue { refreshBrowsing(resetAnchor: true) } } }
    var searchMatch: ReceiptSearchIndex.Match?
    var selected: ReceiptRecord?
    private(set) var returnReminders: [UUID: ReceiptReturnReminder]?
    private(set) var scheduledReturnReminders: Set<UUID> = []
    @ObservationIgnored private let returnNotifications: any ReceiptReturnNotificationScheduling
    @ObservationIgnored private var returnNotificationQueue: Task<Set<UUID>, Never>?

    var draft = ReceiptReviewDraft() {
        didSet {
            guard flow == .review, draft != oldValue else { return }
            if selected == nil, pendingImportID != nil { scheduleCheckpoint() }
            if active, !privacyCovered, !saving, savedEditID != nil { scheduleSavedEditCheckpoint() }
        }
    }
    @ObservationIgnored private var reviewBaseline: ReceiptReviewDraft?
    private var savedEdit: ReceiptEditCheckpoint?
    private(set) var savedEditReadFailed = false
    var hasSavedEdit: Bool { savedEdit != nil }
    var savedEditIsStale: Bool {
        guard let savedEdit else { return false }
        return savedEdit.baseRevision != selected?.current.id
    }
    @ObservationIgnored private var savedEditID: UUID?
    @ObservationIgnored private var savedEditTarget: ReceiptReviewSection?
    @ObservationIgnored private var savedEditDelay: Task<Void, Never>?
    @ObservationIgnored private var savedEditWrite: Task<Void, Never>?
    private var resumedEditTarget: ReceiptReviewSection?

    var hasUnsavedReviewChanges: Bool {
        guard selected != nil, var baseline = reviewBaseline else { return true }
        var current = draft
        baseline.sourceOpened = false; current.sourceOpened = false
        return current != baseline
    }
    struct UploadCovers {
        var drawn: [CGRect] = []
        var top = false
        var bottom = false

        var regions: [CGRect] {
            var regions = drawn
            if top { regions.append(CGRect(x: 0, y: 0, width: 1, height: 0.15)) }
            if bottom { regions.append(CGRect(x: 0, y: 0.85, width: 1, height: 0.15)) }
            return regions
        }
    }
    private(set) var retryCovers: UploadCovers?
    var importCropping = false
    var importFromCamera = false
    var importForward = true
    var importStep: ReceiptImportStep = .photo
    var importAdjustment = ReceiptPhotoAdjustment()
    var aiUploadStarted = false
    private(set) var lastAIReadFailure: ReceiptAIError?
    var importCovers: [CGRect] = [] {
        didSet {
            if flow == .preparingUpload, importCovers != oldValue { scheduleCheckpoint() }
        }
    }
    private(set) var hasPendingImport = false
    private(set) var sharedReceiptIDs: [UUID] = []
    @ObservationIgnored let sharedInbox: SharedReceiptInbox
    @ObservationIgnored private var sharedReceiptRefreshID = UUID()
    private var newlyImportedReceiptID: UUID?

    var postSaveQueueCount: Int {
        guard flow == .detail, !searching, !privacyCovered, !hasPendingImport,
              let newlyImportedReceiptID, selected?.id == newlyImportedReceiptID else { return 0 }
        return sharedReceiptIDs.count
    }
    var sharedReceiptError: String?
    struct PhotoQueueProgress {
        let total: Int
        var prepared = 0
    }
    private(set) var photoQueueProgress: PhotoQueueProgress?
    private(set) var importCheckpointError: String?
    private struct ImportReplacement {
        let image: ReceiptImage
        let hash: Data
        let preview: UIImage?
        let fromCamera: Bool
    }
    private var importReplacement: ImportReplacement?
    var importReplacementReady: Bool { importReplacement != nil }
    @ObservationIgnored private var pendingImportID: UUID?
    @ObservationIgnored private var importPhotoHash: Data?
    private var acceptedDuplicatePhoto = false
    private var savedPhotoMatch: ReceiptRecord? {
        guard !acceptedDuplicatePhoto, let importPhotoHash else { return nil }
        return ReceiptImportMatch.samePhoto(importPhotoHash, in: orderedReceipts)
    }
    var photoDuplicatePrompt: ReceiptRecord? { flow == .preparingUpload ? savedPhotoMatch : nil }

    var duplicateBeforeImportSave: ReceiptImportMatch? {
        guard flow == .review, selected == nil, !acceptedDuplicatePhoto else { return nil }
        if let record = savedPhotoMatch { return ReceiptImportMatch(kind: .samePhoto, record: record) }
        return ReceiptImportMatch.similarReceipt(draft.fields, in: orderedReceipts)
            .map { ReceiptImportMatch(kind: .similarReceipt, record: $0) }
    }

    func continueDuplicatePhoto() {
        guard active, !privacyCovered, !saving, photoDuplicatePrompt != nil else { return }
        acceptedDuplicatePhoto = true
        checkpointImport()
    }

    func openSavedDuplicate(_ record: ReceiptRecord) {
        guard selected == nil, flow == .preparingUpload || flow == .review,
              record.asset.sha256 == importPhotoHash else { return }
        discardPendingImport(opening: record)
    }
    @ObservationIgnored private var checkpointWrite: Task<Void, Never>?
    @ObservationIgnored private var checkpointDelay: Task<Void, Never>?
    var image: ReceiptImage? { didSet { cameraImportPreview = nil } }
    @ObservationIgnored private var cameraImportPreview: UIImage?
    private(set) var readerInput: ReceiptReviewDraft?
    private(set) var readerRevisionID: UUID?
    var extraction: ReceiptExtraction?
    struct DetailLine: Identifiable {
        let id: UUID
        let revision: UUID
        let input: ReceiptReviewDraft
        let check: ReceiptReviewGuidance
    }
    var detailLine: DetailLine?
    func openDetailLine(_ id: UUID) {
        guard flow == .detail, active, !privacyCovered, !saving, image != nil, let selected,
              let input = savedReviewDraft, let line = input.lines.first(where: { $0.id == id }) else { return }
        errorMessage = nil
        detailLine = DetailLine(id: id, revision: selected.current.id, input: input, check: .forLine(line))
    }
    var splitVisible = false
    var sourceVisible = false
    var sourceLineIDs: [UUID] = []
    var errorMessage: String?
    struct WalletFeedback: Identifiable {
        enum Action {
            case restore(ReceiptStore.DeletedReceipt)
            case archive(UUID, UUID, Bool)
            case show(UUID)
        }
        let id = UUID()
        let message: String
        let action: Action?
        init(_ message: String, _ action: Action? = nil) {
            self.message = message
            self.action = action
        }
    }

    var walletFeedback: WalletFeedback?
    func respondToWalletFeedback(_ feedback: WalletFeedback) async {
        guard active, !privacyCovered, !saving, walletFeedback?.id == feedback.id else { return }
        walletFeedback = nil
        switch feedback.action {
        case .restore(let entry):
            guard recentlyDeleted.contains(where: { $0.token == entry.token }) else { return }
            let session = sessionID
            await changeTrash(entry, action: .restore)
            guard isCurrent(session), !privacyCovered else { return }
            walletFeedback = WalletFeedback(trashError ?? String(localized: "Receipt restored"))
        case .archive(let id, let revision, let archived):
            guard let record = receipts.first(where: { $0.id == id }),
                  record.current.id == revision, record.isArchived == archived else { return }
            organize(record, action: .archive, undoing: true)
        case .show(let id):
            guard flow == .wallet, !searching else { return }
            selectWallet(.collection(id))
        case nil: break
        }
    }

    var notice: String?
    private(set) var completionFeedback = 0
    var saving = false
    private(set) var backupProgress: ReceiptBackupProgress?
    var backupBusy = false { didSet { if !backupBusy { backupProgress = nil } } }
    var backupPreview: ReceiptBackupPreview?
    var backupExportURL: URL?
    var backupMessage: String?
    private(set) var recentlyDeleted: [ReceiptStore.DeletedReceipt] = []
    private(set) var trashError: String?
    private(set) var backupStatus: BackupStatus?
    private(set) var backupStatusFailed = false
    @ObservationIgnored private var pendingBackupSnapshot: BackupSnapshot?

    func refreshBackupStatus() async {
        guard let store, active else { return }
        let session = sessionID
        let status = try? await store.backupStatus()
        guard isCurrent(session) else { return }
        backupStatus = status
        backupStatusFailed = status == nil
    }
    @ObservationIgnored private var preparedBackup: ReceiptPreparedBackup?
    @ObservationIgnored private var backupTask: Task<Void, Never>?
    @ObservationIgnored private var backupPermit: ReceiptOperationPermit?
    @ObservationIgnored private var backupExportDirectory: URL?
    var sessionID = UUID()
    var privacyCovered = false {
        didSet { if privacyCovered { saveConfirmationID = nil; walletFeedback = nil } }
    }
    var collection = "All receipts" { didSet { if collection != oldValue { refreshBrowsing(resetAnchor: true) } } }
    var walletSettings = ReceiptWalletSettings()
    var merchantFilter: ReceiptHistoryChoice = .all { didSet { if merchantFilter != oldValue { refreshBrowsing(resetAnchor: true) } } }
    var monthFilter: ReceiptHistoryChoice = .all { didSet { if monthFilter != oldValue { refreshBrowsing(resetAnchor: true) } } }
    var active = false
    @ObservationIgnored private var store: ReceiptStore?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var worker: Task<ReceiptImportCheckpoint.Review, Error>?
    @ObservationIgnored private var recognition: ReceiptRecognitionJob?
    /// Internal evaluation opt-in; no product setting until the no-regression/latency gate passes.
    var adaptiveReading = false
    let aiConnection: ReceiptAIConnection
    @ObservationIgnored private let aiTransport: ReceiptCloudTransport
    @ObservationIgnored private var permit = ReceiptOperationPermit()
    @ObservationIgnored private var shutdown: Task<Void, Never>?
    #if DEBUG
    @ObservationIgnored var resetFictionalImportOnNextOpen = false
    @ObservationIgnored var failNextListRefresh = false // XCTest-only failure boundary; no UI or launch switch.
    #endif
    @ObservationIgnored private let directory: URL?
    @ObservationIgnored private let keyProvider: (any ReceiptStoreKeyProvider)?

    init(directory: URL? = nil, keyProvider: (any ReceiptStoreKeyProvider)? = nil,
         aiConnection: ReceiptAIConnection? = nil, aiTransport: ReceiptCloudTransport = .init(),
         returnNotifications: (any ReceiptReturnNotificationScheduling)? = nil,
         sharedInbox: SharedReceiptInbox = .init()) {
        self.directory = directory; self.keyProvider = keyProvider
        self.sharedInbox = sharedInbox
        #if DEBUG
        self.returnNotifications = returnNotifications ?? (directory == nil ? ReceiptReturnNotifications() : FictionalReceiptReturnNotifications())
        #else
        self.returnNotifications = returnNotifications ?? ReceiptReturnNotifications()
        #endif
        #if DEBUG
        self.aiTransport = ReceiptUploadFixture.enabled ? ReceiptUploadFixture.transport : aiTransport
        #else
        self.aiTransport = aiTransport
        #endif
        #if DEBUG
        self.aiConnection = aiConnection ?? ReceiptAISettingsFixture.requested() ?? ReceiptAIConnection()
        #else
        self.aiConnection = aiConnection ?? ReceiptAIConnection()
        #endif
    }
    func activate(protectedDataAvailable: Bool) {
        guard protectedDataAvailable else { suspend(); return }
        privacyCovered = false
        guard !active else { return }
        active = true; availability = .opening
        sessionID = UUID(); let session = sessionID
        permit = ReceiptOperationPermit(); let lease = permit
        let previousClose = shutdown
        task = Task { [weak self] in
            await previousClose?.value
            guard let self, self.isCurrent(session) else { return }
            do {
                try lease.check()
                let directory = try self.directory ?? ReceiptStore.applicationDirectory()
                let opened = try ReceiptStore(directory: directory, keyProvider: self.keyProvider ?? KeychainReceiptStoreKey())
                guard self.isCurrent(session) else { try? await opened.close(); return }
                self.store = opened
                let trash = try? await opened.recentlyDeleted(permit: lease)
                guard self.isCurrent(session) else { return }
                self.recentlyDeleted = trash ?? []
                self.trashError = trash == nil ? String(localized: "Couldn’t load Recently Deleted.") : nil
                let records = try await opened.receipts()
                let settings = try await opened.walletSettings()
                let wallets = try await opened.walletCollections()
                #if DEBUG
                if self.resetFictionalImportOnNextOpen {
                    try await opened.discardPendingImport(permit: lease)
                    guard self.isCurrent(session) else { return }
                    let inbox = self.sharedInbox
                    try await Task.detached {
                        for id in try inbox.pendingIDs() { try inbox.remove(id) }
                    }.value
                    guard self.isCurrent(session) else { return }
                    self.resetFictionalImportOnNextOpen = false
                }
                #endif
                let pending = try await opened.hasPendingImport()
                let quick = pending ? try? await opened.quickReadState() : nil
                let reminders = try? await opened.returnReminders()
                let locale = Locale.current
                let preparation = Task.detached(priority: .userInitiated) {
                    let index = ReceiptSearchIndex(records)
                    let previews = Self.makeWalletPreviews(for: records, locale: locale)
                    return (index, previews)
                }
                let (index, previews) = await withTaskCancellationHandler {
                    await preparation.value
                } onCancel: { preparation.cancel() }
                try lease.check()
                guard self.isCurrent(session) else { return }
                self.preparedSearchIndex = index
                self.preparedWalletPreviews = (locale, previews)
                self.hasPendingImport = pending
                self.quickRead = quick
                if quick == .queued { self.startQuickRead(store: opened) }
                self.returnReminders = reminders
                self.customWallets = wallets; self.walletSettings = settings
                self.receipts = records; self.availability = .ready
                self.reconcileReturnNotifications()
            } catch is CancellationError { }
            catch { if self.isCurrent(session) { self.availability = .failed(Self.storageMessage(error)) } }
        }
    }
    /// Synchronous revocation precedes any actor hop. Queued writes fail or roll back before commit.
    func suspend() {
        recentlyDeleted = []; trashError = nil
        backupStatus = nil; backupStatusFailed = false
        stopQuickRead()
        flushImportCheckpoint()
        flushSavedEditCheckpoint()
        checkpointDelay?.cancel(); checkpointDelay = nil
        let lastCheckpoint = checkpointWrite; checkpointWrite = nil
        let lastSavedEdit = savedEditWrite; savedEditWrite = nil
        resetSavedEdit()
        pendingImportID = nil; hasPendingImport = false; importCheckpointError = nil
        importReplacement = nil
        sharedReceiptIDs = []; sharedReceiptError = nil; photoQueueProgress = nil; newlyImportedReceiptID = nil
        importPhotoHash = nil; acceptedDuplicatePhoto = false
        importCovers = []; importStep = .photo; importAdjustment = ReceiptPhotoAdjustment()
        active = false; privacyCovered = true; sessionID = UUID(); aiUploadStarted = false; lastAIReadFailure = nil; retryCovers = nil
        aiConnection.cancel()
        permit.revoke(); cancelBackup(); task?.cancel(); worker?.cancel(); recognition?.cancel()
        task = nil; worker = nil; recognition = nil
        let closing = store; store = nil
        let previous = shutdown
        shutdown = Task {
            await previous?.value
            await lastCheckpoint?.value
            await lastSavedEdit?.value
            try? await closing?.close()
        }
        walletScope = .all; customWallets = []; walletPositions = [:]
        preparedSearchIndex = nil; preparedWalletPreviews = nil; receipts = []; selected = nil; image = nil; extraction = nil
        returnReminders = nil; scheduledReturnReminders = []
        readerInput = nil; readerRevisionID = nil
        draft = ReceiptReviewDraft(); reviewBaseline = nil; sourceVisible = false; detailLine = nil; splitVisible = false; sourceLineIDs = []
        savedDraftNavigation = nil; savedDraftOpenError = nil
        errorMessage = nil; notice = nil; saving = false; flow = .wallet; availability = .closed
        merchantFilter = .all; monthFilter = .all
        walletScrollOffset = nil; walletAnchorID = nil; walletAnchorY = nil; walletFocus = nil; walletJumpID = nil
        searching = false; browsingFilter = ReceiptBrowsingFilter()
        searchQuery = ""; searchMatch = nil; includeArchived = false
        searchFiltersExpanded = false; searchReturnID = nil; browseAnchor = nil
        collection = "All receipts"; walletSettings = ReceiptWalletSettings()
    }
    private func refreshBrowsing(resetAnchor: Bool = false, queryChanged: Bool = false, typing: Bool = false) {
        guard !updatingBrowseFilters else { return }
        searchTask?.cancel()
        searchTask = nil
        let filter = browsingFilter
        if !queryChanged {
            if filter.usesRange {
                let prefix = filter.dateMode == .captured ? "Captured · " : ""
                browseDateTitle = prefix + filter.start.formatted(date: .abbreviated, time: .omitted) + " – " + filter.end.formatted(date: .abbreviated, time: .omitted)
            } else {
                browseDateTitle = filter.dateMode == .day ? filter.start.formatted(date: .abbreviated, time: .omitted) : nil
            }
            browseAmountTitle = filter.hasAmount ? filter.currency.code + " " + (filter.minimum.isEmpty ? "≤ " + filter.maximum : filter.maximum.isEmpty ? "≥ " + filter.minimum : filter.minimum + " – " + filter.maximum) : nil
        }
        let request = ReceiptBrowseRequest(index: searchIndex, query: searchQuery, collection: collection,
                                           includeArchived: includeArchived, merchant: merchantFilter,
                                           month: monthFilter, filter: filter, monthTitles: browseMonthTitles,
                                           today: ReceiptBrowsingPeriod.today())
        if typing {
            updatingSearch = true
            // Main-actor cancellation and publication are serialized, even for A → B → A.
            searchTask = Task { [weak self] in
                guard let output = await request.typedResults(), !Task.isCancelled, let self else { return }
                self.searchTask = nil
                self.applyBrowsing(output, today: request.today, resetAnchor: true, queryChanged: true)
            }
        } else {
            applyBrowsing(request.results(), today: request.today, resetAnchor: resetAnchor, queryChanged: queryChanged)
        }
    }

    private func applyBrowsing(_ output: ReceiptBrowseRequest.Output, today: ReceiptDate,
                               resetAnchor: Bool, queryChanged: Bool) {
        let previous = browsing
        updatingSearch = false
        displayedQuery = searchQuery
        hasArchivedSearchMatch = output.archived
        hasMatchOutsidePurchaseFilters = output.outsideFilters
        browsing = output.snapshot
        // Typing, clearing and dismissing search never change the papers underneath.
        if !queryChanged || walletGroupingDay != today {
            refreshWalletPapers(today: today, resetAnchor: resetAnchor && !queryChanged)
        }
        browseAnchor = resetAnchor ? nil : browsing.restored(browseAnchor, from: previous)
        if searching, let selected, let match = searchMatch {
            let hits = browsing.rows.filter { $0.record.id == selected.id }
            searchMatch = hits.first(where: { $0.match?.itemID == match.itemID })?.match ?? hits.first?.match
        }
        searchReturnID = browseAnchor?.rowID
        browseVersion += 1
    }

    private func walletContent(for scope: ReceiptWalletScope, today: ReceiptDate) -> ([ReceiptRecord], ReceiptBrowsingPeriod.Recent) {
        let includeArchivedPapers = includeArchived || scope == .favorites
        let candidates: [ReceiptRecord]
        if searchQuery.isEmpty && includeArchivedPapers == includeArchived {
            // An empty search has one row per receipt, already filtered and sorted.
            candidates = browsing.rows.map(\.record)
        } else {
            candidates = searchIndex.results(query: "", collection: collection, includeArchived: includeArchivedPapers,
                                             merchant: merchantFilter, month: monthFilter,
                                             accepting: browsingFilter.predicate()).map(\.record)
        }
        let newestFirst: [ReceiptRecord]
        switch scope {
        case .all:
            newestFirst = candidates
        case .favorites:
            newestFirst = candidates.filter(\.isStarred)
        case .collection(let id):
            let membership = walletMemberIDs[id] ?? []
            newestFirst = candidates.filter { membership.contains($0.id) }
        }
        let recent = ReceiptBrowsingPeriod.Recent(newestFirst: newestFirst, today: today)
        // Keep the recent period at the pocket even when some purchases are future-dated.
        let chronological = newestFirst.reversed()
        let papers = chronological.filter { !recent.contains($0) } + chronological.filter { recent.contains($0) }
        return (papers, recent)
    }

    // Prepare only the two reachable pages, never filter or group receipts during a pan.
    private func prepareAdjacentPapers(today: ReceiptDate, reusing cached: [ReceiptWalletScope: WalletPapers] = [:]) {
        var pages: [ReceiptWalletScope: WalletPapers] = [:]
        for page in walletPages where page.scope != walletScope {
            if let existing = cached[page.scope] {
                pages[page.scope] = existing
            } else {
                let (records, recent) = walletContent(for: page.scope, today: today)
                pages[page.scope] = WalletPapers(records: records, layout: ReceiptWalletLayout(records: records, recent: recent))
            }
        }
        adjacentPapers = pages
    }

    private func refreshWalletPapers(today: ReceiptDate = ReceiptBrowsingPeriod.today(), resetAnchor: Bool = false) {
        let (papers, recent) = walletContent(for: walletScope, today: today)
        if walletReceipts != papers || walletGroupingDay != today {
            walletReceipts = papers
            walletGroupingDay = today
            walletLayout = ReceiptWalletLayout(records: papers, recent: recent)
        }
        prepareAdjacentPapers(today: today)
        guard resetAnchor else { return }
        if let target = walletAnchorID.flatMap({ walletLayout.indexByID[$0] == nil ? nil : $0 }) ?? papers.last?.id {
            walletFocus = ReceiptWalletFocus(receiptID: target, y: walletAnchorY)
        } else {
            walletFocus = nil
            walletScrollOffset = nil
            walletAnchorID = nil
            walletAnchorY = nil
        }
    }

    func applyBrowseFilters(merchant: ReceiptHistoryChoice, month: ReceiptHistoryChoice, archived: Bool, scope: String? = nil, extra: ReceiptBrowsingFilter? = nil) {
        updatingBrowseFilters = true
        merchantFilter = merchant; monthFilter = month; includeArchived = archived
        if let scope { collection = scope }; if let extra { browsingFilter = extra }
        updatingBrowseFilters = false
        refreshBrowsing(resetAnchor: true)
    }
    var activeWallet: ReceiptWalletCollection? {
        guard case .collection(let id) = walletScope else { return nil }
        return customWallets.first { $0.id == id }
    }

    var walletSummary: ReceiptWalletSummary {
        walletSummaries.first { $0.scope == walletScope } ??
            ReceiptWalletSummary(scope: .all, title: String(localized: "All Receipts"), color: walletSettings.walletColor, receiptCount: 0)
    }

    private func refreshWalletSummaries() {
        let live = Set(orderedReceipts.lazy.filter { !$0.isArchived }.map(\.id))
        walletMemberIDs = Dictionary(uniqueKeysWithValues: customWallets.map { wallet in
            guard wallet.rule != nil else { return (wallet.id, wallet.receipts.subtracting(wallet.excludedReceipts ?? [])) }
            let includes = wallet.membership()
            return (wallet.id, Set(orderedReceipts.lazy.filter(includes).map(\.id)))
        })
        walletSummaries = [
            ReceiptWalletSummary(scope: .all, title: String(localized: "All Receipts"), color: walletSettings.walletColor, receiptCount: live.count,
                                 paperAppearance: walletSettings.allPaper ?? walletSettings.paperAppearance),
            ReceiptWalletSummary(scope: .favorites, title: String(localized: "Favorites"), color: walletSettings.favoritesColor ?? .black,
                                 receiptCount: orderedReceipts.count(where: { $0.isStarred }),
                                 paperAppearance: walletSettings.favoritesPaper ?? walletSettings.paperAppearance)
        ] + customWallets.map { wallet in
            ReceiptWalletSummary(scope: .collection(wallet.id), title: wallet.title, color: wallet.color,
                                 receiptCount: members(of: wallet).intersection(live).count,
                                 paperAppearance: wallet.paperAppearance ?? walletSettings.paperAppearance)
        }
    }

    func members(of wallet: ReceiptWalletCollection) -> Set<UUID> { walletMemberIDs[wallet.id] ?? [] }

    func saveWalletOffset(_ offset: CGFloat, for scope: ReceiptWalletScope) {
        guard walletScope == scope else { return }
        walletPositions[scope] = max(0, offset)
    }

    func walletOffset(for scope: ReceiptWalletScope) -> CGFloat? { walletPositions[scope] }

    func focusWalletMonth(_ key: String) {
        guard active, !privacyCovered,
              let first = walletReceipts.first(where: { ReceiptHistory.monthKey($0) == key }) else { return }
        walletFocus = ReceiptWalletFocus(receiptID: first.id, y: nil)
    }

    func selectWallet(_ scope: ReceiptWalletScope) {
        guard active, !privacyCovered, scope != walletScope, walletSummaries.contains(where: { $0.scope == scope }) else { return }
        let previous = walletScope
        let outgoing = WalletPapers(records: walletReceipts, layout: walletLayout)
        walletScope = scope
        walletAnchorID = nil; walletAnchorY = nil; walletFocus = nil; walletJumpID = nil
        let today = ReceiptBrowsingPeriod.today()
        if let incoming = adjacentPapers[scope], today == walletGroupingDay {
            walletReceipts = incoming.records
            walletLayout = incoming.layout
            prepareAdjacentPapers(today: today, reusing: [previous: outgoing])
        } else {
            refreshWalletPapers(today: today)
        }
        walletScrollOffset = walletPositions[scope]
    }

    func changeCustomWallets(_ change: ReceiptWalletCollectionChange) async throws {
        guard active, !privacyCovered, !saving, let store else { throw CancellationError() }
        let session = sessionID, lease = permit
        saving = true
        defer { if sessionID == session { saving = false } }
        let wallets = try await store.changeWalletCollections(change, permit: lease)
        try lease.check()
        guard isCurrent(session) else { throw CancellationError() }
        let previousMembership = activeWallet.map { members(of: $0) }
        customWallets = wallets
        if case .assign(let ids, let changes) = change, !ids.isEmpty,
           changes.values.filter({ $0 }).count == 1,
           let target = changes.first(where: { $0.value })?.key, flow == .wallet, !searching {
            walletFeedback = WalletFeedback(String(localized: "Wallet updated"), .show(target))
        }
        refreshWalletSummaries()
        if case .collection(let id) = walletScope, activeWallet == nil {
            walletPositions.removeValue(forKey: .collection(id))
            adjacentPapers = [:]
            selectWallet(.all)
        } else if activeWallet.map({ members(of: $0) }) != previousMembership {
            refreshWalletPapers(resetAnchor: true)
        } else {
            prepareAdjacentPapers(today: walletGroupingDay)
        }
    }

    func resetBrowseFilters() { applyBrowseFilters(merchant: .all, month: .all, archived: false, scope: "All receipts", extra: ReceiptBrowsingFilter()) }
    func clearPurchaseFiltersForSearch() {
        guard active, !privacyCovered, !saving, flow == .wallet, searching, hasMatchOutsidePurchaseFilters else { return }
        var filters = ReceiptBrowsingFilter()
        filters.currency = browsingFilter.currency
        applyBrowseFilters(merchant: .all, month: .all, archived: includeArchived, extra: filters)
    }
    func endSearch() {
        searching = false
        searchQuery = ""
        browseAnchor = nil
        searchReturnID = nil
    }
    func refreshCalendarGrouping() { refreshBrowsing() }

    func refreshWalletPreviews() {
        let locale = Locale.current
        let prepared = preparedWalletPreviews
        preparedWalletPreviews = nil
        let previous = locale == walletPreviewLocale ? walletPreviews : [:]
        let previews: [UUID: ReceiptWalletPreview]
        if let prepared, prepared.locale == locale {
            previews = prepared.previews
        } else {
            previews = Self.makeWalletPreviews(for: receipts, locale: locale, reusing: previous)
        }
        walletPreviewLocale = locale
        if previews != walletPreviews { walletPreviews = previews }
    }

    nonisolated private static func makeWalletPreviews(
        for records: [ReceiptRecord], locale: Locale, reusing previous: [UUID: ReceiptWalletPreview] = [:]
    ) -> [UUID: ReceiptWalletPreview] {
        Dictionary(uniqueKeysWithValues: records.map { record in
            if let preview = previous[record.id], preview.matches(record) { return (record.id, preview) }
            return (record.id, ReceiptWalletPreview(record: record, locale: locale))
        })
    }
    func retryOpen() { suspend(); activate(protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable) }
    private func isCurrent(_ session: UUID) -> Bool { active && sessionID == session && !Task.isCancelled }
    func refreshSharedReceipts() async {
        guard active, !privacyCovered, flow == .wallet, !saving, let store else { return }
        let session = sessionID, lease = permit, refresh = UUID()
        sharedReceiptRefreshID = refresh
        do {
            let accepted = try await store.acceptedSharedImportIDs()
            let (waiting, cleared) = try await Task.detached { [sharedInbox] in
                let ids = try sharedInbox.pendingIDs()
                var cleared = accepted.subtracting(ids)
                // A previous process may have stopped between committing a checkpoint and deleting its image.
                for id in ids where accepted.contains(id) {
                    do {
                        try sharedInbox.remove(id)
                        cleared.insert(id)
                    } catch { /* Keep the marker and retry cleanup on the next refresh. */ }
                }
                return (ids.filter { !accepted.contains($0) }, cleared)
            }.value
            guard isCurrent(session), !privacyCovered, flow == .wallet, !saving,
                  sharedReceiptRefreshID == refresh else { return }
            sharedReceiptIDs = waiting
            try? await store.forgetAcceptedSharedImports(cleared, permit: lease)
        } catch {
            if isCurrent(session), !privacyCovered, flow == .wallet, !saving, sharedReceiptRefreshID == refresh {
                sharedReceiptIDs = []
            }
        }
    }

    func queuePhotos(count: Int, load: @escaping @Sendable (Int) async throws -> Data,
                     onQueued: @escaping @MainActor (SharedReceiptInbox.Addition) -> Void) {
        guard active, !privacyCovered, availability == .ready, !saving, count > 0, let store,
              flow == .wallet || (flow == .failed && image == nil) else { return }
        if flow == .failed { resetImport() }
        let session = sessionID, lease = permit, inbox = sharedInbox
        let savedHashes = Set(orderedReceipts.map(\.asset.sha256))
        let checkPendingImport = hasPendingImport
        sharedReceiptRefreshID = UUID()
        sharedReceiptError = nil
        photoQueueProgress = PhotoQueueProgress(total: count)
        saving = true

        task = Task { [weak self] in
            do {
                var knownPhotos = savedHashes
                if checkPendingImport, let hash = try? await store.pendingImportPhotoHash() {
                    knownPhotos.insert(hash)
                }
                try Task.checkCancellation()
                let addition = try await inbox.addSelection(
                    count: count,
                    excluding: knownPhotos,
                    didStage: { [weak self] prepared in self?.photoQueueProgress?.prepared = prepared },
                    commit: { try lease.committing($0) },
                    load: load
                )
                guard let self, self.isCurrent(session) else { return }
                self.sharedReceiptIDs.append(contentsOf: addition.ids)
                self.photoQueueProgress = nil
                self.saving = false
                if !self.privacyCovered { onQueued(addition) }
            } catch {
                guard let self, self.isCurrent(session) else { return }
                self.photoQueueProgress = nil
                self.saving = false
                if error is CancellationError { return }
                self.sharedReceiptError = (error as? ImportFailure)?.message
                    ?? (error as? SharedReceiptInbox.Failure)?.errorDescription
                    ?? "Couldn’t add these receipts. Try again."
            }
        }
    }

    func cancelAddingPhotos() {
        guard let progress = photoQueueProgress, progress.prepared < progress.total else { return }
        task?.cancel()
        photoQueueProgress = nil
        saving = false
    }

    func reviewNextAfterSaving() {
        guard postSaveQueueCount > 0, let id = sharedReceiptIDs.first else { return }
        reviewSharedReceipt(id)
    }

    func reviewSharedReceipt(_ id: UUID) {
        guard !hasPendingImport, sharedReceiptIDs.contains(id),
              flow == .wallet || (postSaveQueueCount > 0 && id == sharedReceiptIDs.first) else { return }
        sharedReceiptRefreshID = UUID()
        startImport(chooseRecognition: true, sharedReceiptID: id, allowPDF: true) { [sharedInbox] in
            try await Task.detached(priority: .userInitiated) { try sharedInbox.read(id) }.value
        }
    }

    func discardSharedReceipt(_ id: UUID) async {
        guard active, !privacyCovered, flow == .wallet, !saving, sharedReceiptIDs.contains(id) else { return }
        let session = sessionID
        sharedReceiptRefreshID = UUID()
        saving = true
        do {
            try await Task.detached { [sharedInbox] in try sharedInbox.remove(id) }.value
            guard isCurrent(session) else { return }
            sharedReceiptIDs.removeAll { $0 == id }
        } catch {
            guard isCurrent(session) else { return }
            sharedReceiptError = String(localized: "Couldn’t discard this waiting receipt. Try again.")
        }
        if isCurrent(session) { saving = false }
    }

    private func newImportCheckpoint(id: UUID, fromCamera: Bool) -> ReceiptImportCheckpoint {
        ReceiptImportCheckpoint(id: id, fromCamera: fromCamera, adjustment: ReceiptPhotoAdjustment(),
                                step: 0, useAI: false, covers: [], review: nil)
    }

    var canTrySampleReceipt: Bool {
        active && availability == .ready && !privacyCovered && !saving && flow == .wallet &&
            walletScope == .all && receipts.isEmpty && !hasBrowseFilters && !hasPendingImport && sharedReceiptIDs.isEmpty
    }

    private(set) var quickRead: ReceiptImportCheckpoint.QuickRead?
    @ObservationIgnored private var quickTask: Task<Void, Never>?

    var pendingImportTitle: String {
        switch quickRead {
        case .queued: "Reading on device"
        case .ready: "Review receipt"
        case .failed: "Check photo"
        case nil: "Continue import"
        }
    }

    func quickCapture(_ bytes: Data, onKept: @escaping @MainActor () -> Void = {}) {
        guard active, !privacyCovered, availability == .ready, flow == .wallet,
              !saving, !hasPendingImport, let store else { return }
        var source = newImportCheckpoint(id: UUID(), fromCamera: true)
        source.quickRead = .queued
        let session = sessionID, previous = checkpointWrite
        saving = true
        notice = nil
        importCheckpointError = nil
        // Drain this authorized save before closing the encrypted store on lock.
        checkpointWrite = Task { [weak self] in
            await previous?.value
            do {
                try await store.saveQuickCapture(source, bytes: bytes)
                guard let self, self.isCurrent(session) else { return }
                self.saving = false
                self.hasPendingImport = true
                self.quickRead = .queued
                self.startQuickRead(store: store)
                if !self.privacyCovered { onKept() }
            } catch {
                guard let self, self.isCurrent(session) else { return }
                self.saving = false
                self.sharedReceiptError = String(localized: "Couldn’t save this photo. Please take it again.")
            }
        }
    }

    private func stopQuickRead() {
        quickTask?.cancel()
        quickTask = nil
        quickRead = nil
    }

    private func startQuickRead(store: ReceiptStore) {
        let session = sessionID, lease = permit, adaptive = adaptiveReading
        quickTask = Task { [weak self] in
            do {
                let (source, photo) = try await store.readPendingImport()
                try Task.checkCancellation()
                guard source.quickRead == .queued else { return }
                let job = ReceiptRecognitionJob()
                let work = Self.localRead(photo, adjustment: source.adjustment, adaptive: adaptive,
                                          job: job, priority: .utility)
                let result = try? await withTaskCancellationHandler { try await work.value } onCancel: {
                    job.cancel()
                    work.cancel()
                }
                let review = result.flatMap { $0.extraction.rawOCR.isEmpty ? nil : $0 }
                try Task.checkCancellation()
                try await store.finishQuickRead(source, review: review, permit: lease)
                guard let self, self.isCurrent(session) else { return }
                self.quickRead = review == nil ? .failed : .ready
            } catch {
                guard let self, self.isCurrent(session) else { return }
                self.quickRead = .failed
            }
        }
    }

    func trySampleReceipt() {
        guard canTrySampleReceipt else { return }
        startImport {
            guard let url = Bundle.main.url(forResource: "sample-receipt", withExtension: "png") else {
                throw ImportFailure.unavailableFile
            }
            return try await Self.readImportFile(url)
        }
    }

    func startImport(modelReader: (any ReceiptModelReader)? = nil, chooseRecognition: Bool = false,
                     fromCamera: Bool = false, replacingPendingImport: Bool = false,
                     sharedReceiptID: UUID? = nil, allowPDF: Bool = false, _ load: @escaping @Sendable () async throws -> Data) {
        guard active, !privacyCovered, availability == .ready, !saving, let store else { return }
        if replacingPendingImport {
            guard flow == .wallet, hasPendingImport, !importReplacementReady else { return }
        } else {
            guard flow != .wallet || !hasPendingImport else { return }
        }
        resetImport(to: .loading)
        importCheckpointError = nil; notice = nil
        let session = sessionID, lease = permit, inbox = sharedInbox
        let importStarted = ReceiptImportTiming.begin()
        task = Task { [weak self] in
            do {
                let data = try await load()
                try Task.checkCancellation()
                guard let self, self.isCurrent(session), self.flow == .loading else { return }
                ReceiptImportTiming.end(.importInput, since: importStarted)
                // Image validation is performed off the UI thread, preserving encoded bytes.
                let validationStarted = ReceiptImportTiming.begin()
                let decode = Task.detached(priority: .userInitiated) { () throws -> (ReceiptImage, Data, UIImage?) in
                    let image = try allowPDF ? ReceiptImage.decodeOriginal(data) : ReceiptImage.decode(data)
                    let hash = Data(SHA256.hash(data: data))
                    ReceiptImportTiming.end(.importValidate, since: validationStarted)
                    try Task.checkCancellation()
                    guard fromCamera && chooseRecognition else { return (image, hash, nil) }
                    let previewStarted = ReceiptImportTiming.begin()
                    let preview = try ReceiptPhotoAdjustment.displayImage(image)
                    ReceiptImportTiming.end(.cameraPhotoPrepare, since: previewStarted)
                    return (image, hash, preview)
                }
                let (image, hash, preview) = try await withTaskCancellationHandler { try await decode.value } onCancel: { decode.cancel() }
                guard self.isCurrent(session), self.flow == .loading else { return }
                if replacingPendingImport {
                    self.importReplacement = ImportReplacement(image: image, hash: hash, preview: preview, fromCamera: fromCamera)
                    self.flow = .wallet
                    return
                }
                let id = sharedReceiptID ?? UUID()
                if sharedReceiptID != nil {
                    let shareStarted = ReceiptImportTiming.begin()
                    try await store.writePendingImport(self.newImportCheckpoint(id: id, fromCamera: fromCamera),
                                                       original: image.originalBytes, sharedHandoff: true, permit: lease)
                    if self.isCurrent(session) {
                        self.sharedReceiptIDs.removeAll { $0 == id }
                        self.hasPendingImport = true
                    }
                    // If deletion fails, the durable marker keeps the committed photo out of the inbox.
                    do {
                        try await Task.detached { try inbox.remove(id) }.value
                        try? await store.forgetAcceptedSharedImports([id], permit: lease)
                    } catch { /* Retry cleanup when the wallet refreshes. */ }
                    guard self.isCurrent(session), self.flow == .loading else { return }
                    ReceiptImportTiming.end(.shareAccept, since: shareStarted)
                }
                self.prepareImportPhoto(image, hash: hash, preview: preview, id: id, fromCamera: fromCamera)
                if sharedReceiptID == nil {
                    self.enqueueImportCheckpoint(store: store, checkpoint: self.importCheckpoint(id: id), original: image.originalBytes)
                }
                if image.pdfBytes != nil { self.readImage() }
                else if let modelReader { self.readModelImage(using: modelReader) }
                else if chooseRecognition {
                    self.flow = .preparingUpload
                    ReceiptImportTiming.end(.importToPhoto, since: importStarted)
                }
                else { self.readImage() }
            } catch is CancellationError {
                guard let self, self.isCurrent(session), self.flow == .loading else { return }
                self.flow = .wallet
            } catch {
                guard let self, self.isCurrent(session), self.flow == .loading else { return }
                if sharedReceiptID != nil {
                    self.flow = .wallet
                    self.sharedReceiptError = (error as? ImportFailure)?.message
                        ?? (error as? SharedReceiptInbox.Failure)?.errorDescription
                        ?? "Couldn’t open this waiting photo. You can try again or discard it."
                } else if replacingPendingImport {
                    self.flow = .wallet
                    self.reportImportPickerFailure(replacingPendingImport: true)
                } else {
                    self.errorMessage = (error as? ImportFailure ?? .unavailableFile).message
                    self.flow = .failed
                }
            }
        }
    }

    private func prepareImportPhoto(_ image: ReceiptImage, hash: Data, preview: UIImage?, id: UUID, fromCamera: Bool) {
        self.image = image
        cameraImportPreview = preview
        importPhotoHash = hash
        pendingImportID = id
        importFromCamera = fromCamera
        importStep = .photo
        importCropping = false
        importAdjustment = ReceiptPhotoAdjustment()
    }

    func takeCameraImportPreview() -> UIImage? {
        defer { cameraImportPreview = nil }
        guard importAdjustment.isIdentity, !privacyCovered else { return nil }
        return cameraImportPreview
    }

    func cancelImportReplacement() { importReplacement = nil }

    func confirmImportReplacement() {
        guard active, !privacyCovered, flow == .wallet, !saving, hasPendingImport,
              let replacement = importReplacement, let store else { return }
        importReplacement = nil
        flow = .loading
        saving = true
        let id = UUID()
        let session = sessionID, lease = permit, previous = checkpointWrite
        let checkpoint = newImportCheckpoint(id: id, fromCamera: replacement.fromCamera)
        task = Task { [weak self] in
            await previous?.value
            do {
                // Commit the new photo and checkpoint together so any write failure leaves the old pair intact.
                try await store.writePendingImport(checkpoint, original: replacement.image.originalBytes, permit: lease)
                guard let self, self.isCurrent(session) else { return }
                self.stopQuickRead()
                self.prepareImportPhoto(replacement.image, hash: replacement.hash, preview: replacement.preview,
                                        id: id, fromCamera: replacement.fromCamera)
                self.importCheckpointError = nil
                self.saving = false
                if replacement.image.pdfBytes != nil { self.readImage() }
                else { self.flow = .preparingUpload }
            } catch {
                guard let self, self.isCurrent(session) else { return }
                self.saving = false
                self.flow = .wallet
                self.importCheckpointError = String(localized: "Couldn’t save the new photo. Your unfinished import is still here.")
            }
        }
    }

    func reportImportPickerFailure(replacingPendingImport: Bool) {
        guard active, !privacyCovered else { return }
        if replacingPendingImport {
            guard flow == .wallet, hasPendingImport else { return }
            importCheckpointError = String(localized: "Couldn’t open the new photo. Your unfinished import is still here.")
        } else {
            errorMessage = ImportFailure.unavailableFile.message
            flow = .failed
        }
    }
    private func importCheckpoint(id: UUID) -> ReceiptImportCheckpoint {
        let review = flow == .review ? extraction.map { ReceiptImportCheckpoint.Review(extraction: $0, draft: draft) } : nil
        let bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        let covers = importCovers.map { $0.intersection(bounds) }.filter { !$0.isEmpty }
        return ReceiptImportCheckpoint(id: id, fromCamera: importFromCamera, adjustment: importAdjustment,
            step: importStep.checkpointStep.rawValue, useAI: importStep != .photo, covers: covers, review: review,
            acceptedDuplicatePhoto: acceptedDuplicatePhoto ? true : nil)
    }

    private func scheduleCheckpoint() {
        checkpointDelay?.cancel()
        checkpointDelay = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            self?.checkpointImport()
        }
    }

    func dismissCheckpointError() { importCheckpointError = nil }

    func flushImportCheckpoint() {
        guard !saving else { return }
        if checkpointDelay != nil || (pendingImportID != nil && !hasPendingImport) {
            checkpointImport()
        }
    }

    func checkpointImport() {
        checkpointDelay?.cancel(); checkpointDelay = nil
        guard active, !saving, selected == nil, let id = pendingImportID, let store else { return }
        // Until the first write commits, subsequent snapshots can recreate it with the same original.
        let original = hasPendingImport ? nil : image?.bytes
        enqueueImportCheckpoint(store: store, checkpoint: importCheckpoint(id: id), original: original)
    }

    private func enqueueImportCheckpoint(store: ReceiptStore, checkpoint: ReceiptImportCheckpoint, original: Data? = nil) {
        let previous = checkpointWrite, session = sessionID
        checkpointWrite = Task { [weak self] in
            await previous?.value
            // These snapshots were captured while authorized. Drain them before closing the
            // encrypted store, even when backgrounding has revoked the interactive session.
            do {
                try await store.writePendingImport(checkpoint, original: original)
                guard let self, self.isCurrent(session), self.pendingImportID == checkpoint.id else { return }
                self.hasPendingImport = true; self.importCheckpointError = nil
            } catch {
                guard let self, self.isCurrent(session), self.pendingImportID == checkpoint.id else { return }
                self.importCheckpointError = String(localized: "Couldn’t save import progress. You can keep working while Sliplet is open.")
            }
        }
    }

    var canPauseImport: Bool {
        selected == nil && pendingImportID != nil && image != nil &&
        (flow == .preparingUpload || flow == .review || flow == .failed)
    }

    func pauseImport() {
        guard canPauseImport, active, !privacyCovered, !saving, store != nil else { return }
        let session = sessionID
        checkpointImport()
        let write = checkpointWrite
        saving = true
        task = Task { [weak self] in
            await write?.value
            guard let self, self.isCurrent(session) else { return }
            self.saving = false
            guard self.hasPendingImport, self.importCheckpointError == nil else { return }
            self.resetImport()
        }
    }

    func resumePendingImport() {
        guard active, !privacyCovered, flow == .wallet, !saving, hasPendingImport, let store else { return }
        let session = sessionID, lease = permit
        importReplacement = nil
        importCheckpointError = nil
        flow = .loading; notice = nil
        task = Task { [weak self] in
            do {
                let (checkpoint, image) = try await store.readPendingImport(takingOver: lease)
                let hash = await Task.detached(priority: .userInitiated) { Data(SHA256.hash(data: image.originalBytes)) }.value
                guard let self, self.isCurrent(session), self.flow == .loading else { return }
                self.stopQuickRead()
                self.pendingImportID = checkpoint.id; self.image = image
                self.importPhotoHash = hash; self.acceptedDuplicatePhoto = checkpoint.acceptedDuplicatePhoto == true
                self.importAdjustment = checkpoint.adjustment; self.importFromCamera = checkpoint.fromCamera
                self.importStep = ReceiptImportStep(restoring: checkpoint); self.importForward = true; self.importCropping = false
                self.importCovers = checkpoint.covers
                if let review = checkpoint.review {
                    self.draft = review.draft; self.extraction = review.extraction; self.flow = .review
                } else if image.pdfBytes != nil { self.readImage() }
                else { self.flow = .preparingUpload }
            } catch {
                guard let self, self.isCurrent(session), self.flow == .loading else { return }
                self.flow = .wallet
                self.importCheckpointError = String(localized: "Couldn’t resume this import. Try again or discard it.")
            }
        }
    }

    func discardPendingImport() { discardPendingImport(opening: nil) }

    private func discardPendingImport(opening duplicate: ReceiptRecord?) {
        guard active, !privacyCovered, !saving, let store else { return }
        task?.cancel(); worker?.cancel(); recognition?.cancel()
        checkpointDelay?.cancel(); checkpointDelay = nil
        let session = sessionID, lease = permit, previous = checkpointWrite
        saving = true
        task = Task { [weak self] in
            await previous?.value
            do {
                if let duplicate {
                    guard let saved = try await store.receipt(id: duplicate.id), saved.asset.sha256 == duplicate.asset.sha256 else {
                        throw ReceiptStoreError.notFound
                    }
                }
                try await store.discardPendingImport(permit: lease)
                guard let self, self.isCurrent(session) else { return }
                self.stopQuickRead()
                self.hasPendingImport = false; self.pendingImportID = nil; self.importCheckpointError = nil
                self.saving = false; self.resetImport()
                if let duplicate { self.open(duplicate) }
                else { self.notice = String(localized: "Unsaved receipt discarded.") }
            } catch {
                guard let self, self.isCurrent(session) else { return }
                self.saving = false
                let message = duplicate == nil ? "Couldn’t discard the import. Try again." : "Couldn’t open the saved receipt. Your import is still here."
                if self.flow == .wallet { self.importCheckpointError = message } else { self.errorMessage = message }
            }
        }
    }

    func queueFiles(_ urls: [URL], onQueued: @escaping @MainActor (SharedReceiptInbox.Addition) -> Void) {
        queuePhotos(count: urls.count, load: { try await Self.readImportFile(urls[$0]) }, onQueued: onQueued)
    }

    func importFile(_ url: URL, chooseRecognition: Bool = false, replacingPendingImport: Bool = false) {
        startImport(chooseRecognition: chooseRecognition, replacingPendingImport: replacingPendingImport, allowPDF: true) {
            try await Self.readImportFile(url)
        }
    }

    private nonisolated static func readImportFile(_ url: URL) async throws -> Data {
        let reading = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            guard url.startAccessingSecurityScopedResource() else {
                return try SharedReceiptInbox.readFile(at: url)
            }
            defer { url.stopAccessingSecurityScopedResource() }

            var coordinationError: NSError?
            var read: Result<Data, Error>?
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { selected in
                read = Result {
                    try Task.checkCancellation()
                    return try SharedReceiptInbox.readFile(at: selected)
                }
            }
            guard coordinationError == nil, let read else { throw ImportFailure.unavailableFile }
            return try read.get()
        }
        return try await withTaskCancellationHandler {
            try await reading.value
        } onCancel: { reading.cancel() }
    }

    func navigateImport(to target: ReceiptImportStep) {
        importForward = target.rawValue > importStep.rawValue
        importStep = target
        checkpointImport()
    }

    func chooseRecognition() {
        guard active, let image, image.pdfBytes == nil, selected == nil, !saving else { return }
        task?.cancel(); worker?.cancel(); recognition?.cancel()
        importStep = retryCovers == nil ? .photo : .privacy
        if let retryCovers { importCovers = retryCovers.regions }
        aiUploadStarted = false; lastAIReadFailure = nil; errorMessage = nil; flow = .preparingUpload
        checkpointImport()
    }
    /// Called only by the exact-payload preview's explicit send button.
    func sendToAI(_ upload: ReceiptUploadImage, covers: UploadCovers = UploadCovers()) {
        guard active, !privacyCovered, flow == .preparingUpload, let image, image.pdfBytes == nil, !saving else { return }
        do {
            let credential = try aiConnection.uploadCredential(), model = aiConnection.activeModel
            let transport = aiTransport
            let reader = ReceiptCloudReader(service: model.provider, customHost: credential.endpoint?.url.host,
                                            model: model.identifier(at: credential.endpoint)) { _ in
                // Intentionally ignore the local original. Only reviewed flattened bytes are sent.
                try await transport.read(upload: upload, key: credential.key, model: model, endpoint: credential.endpoint)
            }
            retryCovers = covers
            importCovers = covers.regions
            importStep = .privacy
            checkpointImport()
            aiUploadStarted = true
            readModelImage(using: reader, credentialID: credential.id, model: model)
        } catch { errorMessage = String(localized: "AI is not ready. Check your connection in Settings or use on-device reading.") }
    }
    func stopReading() {
        guard active, flow == .reading else { return }
        task?.cancel(); worker?.cancel(); recognition?.cancel()
        task = nil; worker = nil; recognition = nil; flow = .failed
        errorMessage = aiUploadStarted ? "Reading stopped. Sliplet cannot recall an image already sent to \(aiConnection.provider.name)." : "On-device reading stopped."
    }
    /// Opt-in integration boundary. Existing imports continue to use local Vision.
    /// No in-flight response may overwrite edits, a new import, or a locked session.
    private func readModelImage(using reader: any ReceiptModelReader, credentialID: UUID? = nil, model: ReceiptAIModel? = nil) {
        guard let image, image.pdfBytes == nil, active, !saving, selected == nil else { return }
        let readStarted = ReceiptImportTiming.begin()
        task?.cancel(); worker?.cancel(); recognition?.cancel(); recognition = nil
        draft = ReceiptReviewDraft(); extraction = nil; sourceVisible = false
        flow = .reading; errorMessage = nil; lastAIReadFailure = nil
        let session = sessionID
        let work = Task.detached(priority: .userInitiated) { try await ReceiptRecognitionEngine.read(image, using: reader) }
        task = Task { [weak self] in
            do {
                let reading = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                try Task.checkCancellation()
                guard let self, self.isCurrent(session), self.flow == .reading else { return }
                if let credentialID, self.aiConnection.activeModel != model ||
                    (try? self.aiConnection.uploadCredential().id) != credentialID {
                    self.errorMessage = String(localized: "The AI connection changed while reading. This result was not applied. Your original is preserved.")
                    self.flow = .failed; return
                }
                self.retryCovers = nil; self.extraction = reading.extraction; self.draft = reading.draft; self.flow = .review; self.checkpointImport()
                ReceiptImportTiming.end(.aiReview, since: readStarted)
            } catch is CancellationError {
                // A transport can cancel independently of the user/task. Never leave
                // the active import spinning, and never touch a newer/locked session.
                guard !Task.isCancelled, let self, self.isCurrent(session), self.flow == .reading else { return }
                self.errorMessage = String(localized: "Reading was interrupted. The image may already have been received. Your original is preserved; no retry was sent.")
                self.flow = .failed
            }
            catch {
                guard !Task.isCancelled, let self, self.isCurrent(session), self.flow == .reading else { return }
                if let error = error as? ReceiptAIError, let credentialID {
                    self.lastAIReadFailure = error
                    if self.aiConnection.activeModel == model {
                        self.aiConnection.recordUploadFailure(error, credentialID: credentialID)
                    }
                }
                let message: String
                switch error as? ReceiptAIError {
                case .timedOut: message = "\(self.aiConnection.modelTitle) didn’t respond in time."
                case .serviceUnavailable: message = "\(model?.provider.name ?? "The provider") couldn’t complete the request. Try again later."
                case .invalidResponse: message = "\(model?.provider.name ?? "The provider") returned an incomplete or unreadable result."
                case .some(let safe): message = safe.message
                case .none: message = "The model returned an incomplete or unsupported receipt."
                }
                self.errorMessage = message
                self.flow = .failed
            }
        }
    }
    private nonisolated static func localRead(_ image: ReceiptImage, adjustment: ReceiptPhotoAdjustment,
                                              adaptive: Bool, job: ReceiptRecognitionJob,
                                              priority: TaskPriority) -> Task<ReceiptImportCheckpoint.Review, Error> {
        Task.detached(priority: priority) {
            let reader = VisionReceiptReader(adjustment: adjustment, adaptive: adaptive, job: job)
            return try await ReceiptRecognitionEngine.read(image, using: reader)
        }
    }

    func readImage() {
        guard let image, active, !saving else { return }
        let readStarted = ReceiptImportTiming.begin()
        aiUploadStarted = false; lastAIReadFailure = nil; retryCovers = nil
        importCovers = []; importStep = .photo
        checkpointImport()
        task?.cancel(); worker?.cancel(); recognition?.cancel()
        draft = ReceiptReviewDraft(); extraction = nil; selected = nil; sourceVisible = false
        flow = .reading; errorMessage = nil
        let job = ReceiptRecognitionJob(); recognition = job
        let session = sessionID
        let adaptive = adaptiveReading
        let adjustment = importAdjustment
        let work = Self.localRead(image, adjustment: adjustment, adaptive: adaptive, job: job, priority: .userInitiated)
        worker = work
        task = Task { [weak self] in
            do {
                let review = try await withTaskCancellationHandler { try await work.value } onCancel: { job.cancel(); work.cancel() }
                guard let self, self.isCurrent(session), self.recognition === job else { return }
                self.extraction = review.extraction
                self.draft = review.draft
                self.worker = nil; self.recognition = nil
                if review.extraction.rawOCR.isEmpty { self.flow = .failed; self.errorMessage = ImportFailure.noText.message }
                else {
                    self.flow = .review; self.checkpointImport()
                    ReceiptImportTiming.end(.localReview, since: readStarted)
                }
            } catch is CancellationError { }
            catch {
                guard let self, self.isCurrent(session), self.recognition === job else { return }
                self.worker = nil; self.recognition = nil
                #if DEBUG
                if WorkflowTestInput.enabled {
                    let e = error as NSError
                    if let bytes = try? JSONSerialization.data(withJSONObject: ["domain":e.domain,"code":e.code]) {
                        try? bytes.write(to: WorkflowTestInput.directory.appendingPathComponent("recognition-error.json"), options: .atomic)
                    }
                }
                #endif
                self.errorMessage = ImportFailure.recognitionFailed.message; self.flow = .failed
            }
        }
    }
    func manualReview() {
        guard image != nil, active, !saving else { return }
        task?.cancel(); worker?.cancel(); recognition?.cancel(); worker = nil; recognition = nil
        if extraction == nil {
            let result = OCRResult(lines: [], revision: 0)
            extraction = try? ReceiptParser.extraction(result)
        }
        retryCovers = nil; draft = ReceiptReviewDraft(); draft.applyDefaultCurrency(); flow = .review; sourceVisible = false
        checkpointImport()
    }
    func cancelImport() {
        guard !saving else { return }
        if pendingImportID != nil { discardPendingImport() }
        else { resetImport(); notice = String(localized: "Import canceled.") }
    }

    private func resetImport(to nextFlow: Flow = .wallet) {
        aiConnection.endPhoto()
        flow = nextFlow
        newlyImportedReceiptID = nil
        resetSavedEdit()
        checkpointDelay?.cancel(); checkpointDelay = nil
        pendingImportID = nil
        importReplacement = nil
        importPhotoHash = nil; acceptedDuplicatePhoto = false
        importCovers = []; importStep = .photo
        task?.cancel(); worker?.cancel(); recognition?.cancel(); worker = nil; recognition = nil
        aiUploadStarted = false; lastAIReadFailure = nil; retryCovers = nil
        image = nil; extraction = nil; selected = nil; draft = ReceiptReviewDraft()
        readerInput = nil; readerRevisionID = nil
        reviewBaseline = nil
        savedDraftNavigation = nil; savedDraftOpenError = nil
        sourceVisible = false; sourceLineIDs = []; searchMatch = nil; errorMessage = nil
    }
    // Search previews must not replace a paused import or enter detail navigation.
    func searchOriginal(for record: ReceiptRecord) async throws -> ReceiptImage {
        let session = sessionID
        guard let store, active, searching, flow == .wallet, !privacyCovered else { throw CancellationError() }
        let bytes = try await store.originalImage(receiptID: record.id, expectedRevision: record.current.id)
        guard isCurrent(session), !privacyCovered else { throw CancellationError() }
        let decode = Task.detached(priority: .userInitiated) { try ReceiptImage.decodeOriginal(bytes) }
        let result = try await withTaskCancellationHandler { try await decode.value } onCancel: { decode.cancel() }
        guard isCurrent(session), searching, flow == .wallet, !privacyCovered else { throw CancellationError() }
        return result
    }

    func showSource(ids: [UUID] = []) {
        guard image != nil else { return }
        sourceLineIDs = ids; sourceVisible = true
        if flow == .review { draft.sourceOpened = true }
    }
    func open(_ record: ReceiptRecord, match: ReceiptSearchIndex.Match? = nil, onReady: (() -> Void)? = nil) {
        open(record, match: match, resumeReview: false, onReady: onReady)
    }

    func resumeSavedDraft(_ id: UUID) {
        guard flow == .wallet, active, !privacyCovered, !saving,
              let record = activeSavedDrafts.first(where: { $0.id == id }) else { return }
        open(record, match: nil, resumeReview: true)
    }

    private func open(_ record: ReceiptRecord, match: ReceiptSearchIndex.Match?, resumeReview: Bool, onReady: (() -> Void)? = nil) {
        guard let store, active, !saving else { return }
        newlyImportedReceiptID = nil
        task?.cancel(); let session = sessionID
        let loadingFlow: Flow = resumeReview ? .wallet : .detail
        if resumeReview {
            let focus = walletAnchorID.map { ReceiptWalletFocus(receiptID: $0, y: walletAnchorY) }
            savedDraftNavigation = SavedDraftNavigation(walletFocus: focus, remaining: activeSavedDrafts.map(\.id).filter { $0 != record.id })
        } else {
            savedDraftNavigation = nil
        }
        savedDraftOpenError = nil
        saving = resumeReview
        resetSavedEdit()
        selected = record; image = nil; extraction = record.original; searchMatch = match
        readerInput = nil; readerRevisionID = nil
        flow = loadingFlow; errorMessage = nil
        task = Task { [weak self] in
            do {
                guard let current = try await store.receipt(id: record.id) else { throw ReceiptStoreError.notFound }
                let readInput = Task.detached(priority: .userInitiated) {
                    current.current.reviewInput.flatMap { try? JSONDecoder().decode(ReceiptReviewDraft.self, from: $0) }
                }
                let input = await withTaskCancellationHandler { await readInput.value } onCancel: { readInput.cancel() }
                guard let self, self.isCurrent(session), self.flow == loadingFlow, self.selected?.id == record.id else { return }
                self.selected = current; self.readerInput = input; self.readerRevisionID = current.current.id

                // The digital paper is ready while the original image is still being loaded.
                let bytes = try await store.originalImage(receiptID: record.id)
                let recovery: Result<ReceiptEditCheckpoint?, Error>
                do { recovery = .success(try await store.savedEdit(for: record.id)) }
                catch { recovery = .failure(error) }
                let decode = Task.detached(priority: .userInitiated) { try ReceiptImage.decodeOriginal(bytes) }
                let decoded = try await withTaskCancellationHandler { try await decode.value } onCancel: { decode.cancel() }
                guard self.isCurrent(session), self.flow == loadingFlow, self.selected?.id == record.id else { return }
                switch recovery {
                case .success(let checkpoint): self.savedEdit = checkpoint
                case .failure: self.savedEditReadFailed = true
                }
                self.image = decoded; self.extraction = current.original
                if let index = self.receipts.firstIndex(where: { $0.id == current.id }), self.receipts[index] != current { self.receipts[index] = current }
                if resumeReview {
                    self.saving = false
                    guard Self.isActiveSavedDraft(current) else {
                        self.resetImport()
                        self.savedDraftOpenError = String(localized: "This receipt is no longer in your active drafts.")
                        return
                    }
                    self.edit()
                } else if !self.privacyCovered && !self.saving {
                    onReady?()
                }
            } catch {
                guard let self, self.isCurrent(session), self.flow == loadingFlow, self.selected?.id == record.id else { return }
                if resumeReview {
                    self.saving = false
                    self.resetImport()
                    self.savedDraftOpenError = Self.storageMessage(error)
                } else {
                    self.errorMessage = Self.storageMessage(error)
                }
            }
        }
    }
    private var savedReviewDraft: ReceiptReviewDraft? {
        guard let selected else { return nil }
        if readerRevisionID == selected.current.id, let readerInput { return readerInput }
        if let bytes = selected.current.reviewInput, let input = try? JSONDecoder().decode(ReceiptReviewDraft.self, from: bytes) { return input }
        var input = ReceiptReviewDraft(fields: selected.current.fields)
        if selected.current.reviewInput == nil, selected.current.review == .sourceReviewed, ReceiptCompletion.isComplete(selected) {
            input.subtotalNotPrinted = selected.current.fields.subtotal == nil
            input.sourceOpened = true; input.sourceChecked = true
        }
        return input
    }
    var receiptReviewBlocker: String? { savedReviewDraft?.reconciliation.issues.first }

    private func resetSavedEdit() {
        savedEditDelay?.cancel()
        savedEditDelay = nil
        savedEdit = nil
        savedEditReadFailed = false
        savedEditID = nil
        savedEditTarget = nil
        resumedEditTarget = nil
    }

    private func scheduleSavedEditCheckpoint() {
        guard savedEditDelay == nil else { return }
        savedEditDelay = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            self?.flushSavedEditCheckpoint()
        }
    }

    func flushSavedEditCheckpoint() {
        guard savedEditDelay != nil else { return }
        savedEditDelay?.cancel()
        savedEditDelay = nil
        guard active, !saving, flow == .review, let store, let selected, let editID = savedEditID else { return }
        let session = sessionID, receiptID = selected.id, previous = savedEditWrite
        let checkpoint = hasUnsavedReviewChanges
            ? ReceiptEditCheckpoint(id: editID, baseRevision: selected.current.id, draft: draft, target: savedEditTarget)
            : nil
        savedEditWrite = Task { [weak self] in
            await previous?.value
            // The copy was captured while the editor was authorized. The store drains these
            // encrypted writes before closing and still checks the receipt's current revision.
            do {
                if let checkpoint {
                    try await store.writeSavedEdit(checkpoint, for: receiptID)
                } else {
                    try await store.discardSavedEdit(for: receiptID, matching: editID)
                }
                guard let self, self.isCurrent(session), self.savedEditID == editID else { return }
                self.savedEdit = checkpoint
            } catch {
                guard let self, self.isCurrent(session), self.savedEditID == editID else { return }
                self.errorMessage = String(localized: "Couldn’t preserve editing progress. You can still save your changes while Sliplet is open.")
            }
        }
    }

    func edit() {
        guard active, !privacyCovered, let input = savedReviewDraft, let selected,
              image != nil, !saving, !savedEditIsStale else { return }
        guard !savedEditReadFailed else {
            errorMessage = String(localized: "Couldn’t open the editing copy. Reopen this receipt to try again.")
            return
        }
        reviewBaseline = input
        if ReceiptCompletion.isComplete(selected) { savedEditID = savedEdit?.id ?? UUID() }
        savedEditTarget = savedEdit?.target
        resumedEditTarget = savedEditTarget
        draft = savedEdit?.draft ?? input
        flow = .review; errorMessage = nil
    }

    func takeResumedEditTarget() -> ReceiptReviewSection? {
        defer { resumedEditTarget = nil }
        if case .line(let id) = resumedEditTarget, !draft.lines.contains(where: { $0.id == id }) { return nil }
        return resumedEditTarget
    }

    func discardStaleSavedEdit() {
        guard flow == .detail, savedEditIsStale, let id = savedEdit?.id else { return }
        discardSavedEdit(id, leavingEditor: false)
    }

    private func discardSavedEdit(_ id: UUID, leavingEditor: Bool) {
        guard active, !privacyCovered, !saving, let store, let receiptID = selected?.id else { return }
        savedEditDelay?.cancel()
        savedEditDelay = nil
        let previous = savedEditWrite, session = sessionID, lease = permit
        saving = true
        task = Task { [weak self] in
            await previous?.value
            do {
                try await store.discardSavedEdit(for: receiptID, matching: id, permit: lease)
                guard let self, self.isCurrent(session) else { return }
                self.saving = false
                self.resetSavedEdit()
                self.errorMessage = nil
                if leavingEditor { self.finishEditing() }
            } catch {
                guard let self, self.isCurrent(session) else { return }
                self.saving = false
                self.errorMessage = Self.storageMessage(error)
            }
        }
    }

    func finishEditing() {
        guard !saving else { return }
        if let savedEditID, savedEdit != nil || savedEditWrite != nil {
            discardSavedEdit(savedEditID, leavingEditor: true)
            return
        }
        resetSavedEdit()
        if savedDraftNavigation?.returnsFromReviewToWallet == true { backToWallet() }
        else if selected != nil { flow = .detail; draft = ReceiptReviewDraft(); reviewBaseline = nil; errorMessage = nil }
        else { cancelImport() }
    }

    func updateDraft(_ change: (inout ReceiptReviewDraft) -> Void) {
        guard !saving else { return }
        let previous = draft
        change(&draft)
        if !draft.hasSameReceiptValues(as: previous) {
            draft.sourceChecked = false
            if savedEditID != nil { rememberSavedEditTarget(previous: previous) }
        }
    }

    private func rememberSavedEditTarget(previous: ReceiptReviewDraft) {
        if draft.lines != previous.lines {
            if draft.lines.count == previous.lines.count,
               let line = zip(draft.lines, previous.lines).first(where: { $0.0 != $0.1 })?.0 {
                savedEditTarget = .line(line.id)
            } else { savedEditTarget = .items }
        } else if draft.merchant != previous.merchant { savedEditTarget = .receipt }
        else if draft.date != previous.date { savedEditTarget = .date }
        else if draft.currency != previous.currency { savedEditTarget = .currency }
        else if draft.subtotal != previous.subtotal || draft.subtotalNotPrinted != previous.subtotalNotPrinted { savedEditTarget = .subtotal }
        else if draft.total != previous.total { savedEditTarget = .total }
    }

    /// Focused sheets edit a local copy; cancel never touches the receipt or its review confirmation.
    func applyFocusedCorrection(_ input: ReceiptReviewDraft, check: ReceiptReviewGuidance, markChecked: Bool = true) {
        guard active, flow == .review, !saving, image != nil, !privacyCovered, ReceiptFocusedCorrection.canApply(input, replacing: draft) else { return }
        updateDraft { $0 = input }
        draft.sourceOpened = true // The original was displayed in the focused comparison.
        // Unchanged advisory checks preserve prior full review; actual value changes cleared it above.
        if !check.requiresCorrection && markChecked {
            if draft.guidanceChecks == nil { draft.guidanceChecks = [:] }
            let signature = check.signature(in: draft)
            draft.guidanceChecks?[check.id] = signature
        } else if !markChecked {
            draft.guidanceChecks?[check.id] = nil
        }
    }
    func saveDetailLine(_ input: ReceiptReviewDraft, revision: UUID) {
        guard flow == .detail, !privacyCovered, selected?.current.id == revision else { return }
        var corrected = input
        corrected.sourceChecked = false
        save(asDraft: true, input: corrected)
    }
    func save(asDraft: Bool, input: ReceiptReviewDraft? = nil) {
        let draft = input ?? self.draft
        guard active, !saving, let image, let extraction,
              asDraft ? draft.canSaveDraft : draft.canFinalize else { return }
        if !asDraft, selected.map(ReceiptCompletion.isComplete) == true, !hasUnsavedReviewChanges {
            finishEditing() // Preserve the existing revision and split.
            return
        }
        guard let store else { return }
        let saveStarted = selected == nil ? ReceiptImportTiming.begin() : nil
        let fields = draft.fields
        let review: ReceiptRevision.Review = asDraft ? .draft : .finished
        let session = sessionID, lease = permit, old = selected
        let inputFromDetail = input != nil
        let savedInput = draft
        let encodedInput: Data
        do { encodedInput = try JSONEncoder().encode(draft); try fields.validate() }
        catch { errorMessage = String(localized: "Check the entered values before saving."); return }
        let importID = pendingImportID
        let importWallet = old == nil && !searching ? activeWallet?.id : nil
        if old == nil { checkpointImport() }
        let resolvingEdit = inputFromDetail ? nil : savedEditID
        if resolvingEdit != nil { flushSavedEditCheckpoint() }
        let previous = checkpointWrite, previousEdit = savedEditWrite
        saving = true; errorMessage = nil
        task = Task { [weak self] in
            do {
                try lease.check()
                await previous?.value
                await previousEdit?.value
                try lease.check()
                ReceiptImportTiming.end(.saveCheckpoint, since: saveStarted)
                let commitStarted = old == nil ? ReceiptImportTiming.begin() : nil
                let saved: ReceiptRecord
                if let old {
                    saved = try await store.revise(id: old.id, expectedRevision: old.current.id, fields: fields, review: review, reviewInput: encodedInput, permit: lease, resolvingEdit: resolvingEdit)
                } else {
                    saved = try await store.create(extraction: extraction, originalImage: image.originalBytes, mediaType: image.mediaType,
                        correction: fields, review: review, reviewInput: encodedInput, permit: lease, pendingImportID: importID, walletID: importWallet)
                }
                try lease.check()
                guard let self, self.isCurrent(session) else { return }
                ReceiptImportTiming.end(.saveCommit, since: commitStarted)
                // Reflect the committed identity before refreshing. A failed list must not allow duplicate creation on retry.
                if inputFromDetail { self.detailLine = nil }
                if old == nil {
                    self.newlyImportedReceiptID = saved.id
                    if importID != nil {
                        self.pendingImportID = nil; self.hasPendingImport = false; self.importCheckpointError = nil
                    }
                }
                if old == nil, let walletID = importWallet {
                    if let index = self.customWallets.firstIndex(where: { $0.id == walletID }) {
                        self.customWallets[index].assign([saved.id], include: true)
                    }
                }
                self.selected = saved; self.readerInput = savedInput; self.readerRevisionID = saved.current.id
                self.savedDraftNavigation?.returnsFromReviewToWallet = false
                if resolvingEdit != nil { self.resetSavedEdit() }
                self.flow = .detail; self.draft = ReceiptReviewDraft()
                self.saveConfirmationID = self.privacyCovered ? nil : saved.current.id
                self.completionFeedback &+= 1
                if let index = self.receipts.firstIndex(where: { $0.id == saved.id }) { self.receipts[index] = saved }
                else {
                    self.receipts.append(saved)
                    self.walletAnchorID = saved.id; self.walletAnchorY = nil
                    self.walletFocus = ReceiptWalletFocus(receiptID: saved.id, y: nil)
                    if let rowID = self.browsing.firstRowByReceipt[saved.id] {
                        self.browseAnchor = ReceiptBrowsingAnchor(rowID: rowID, receiptID: saved.id, y: 0)
                        self.searchReturnID = rowID
                    }
                }
                ReceiptImportTiming.end(.saveToDetail, since: saveStarted)
                let refreshStarted = old == nil ? ReceiptImportTiming.begin() : nil
                let records = try await self.refreshedList(store)
                guard self.isCurrent(session) else { return }
                self.receipts = records
                if saved.organization?.itemCare != nil { self.reconcileReturnNotifications() }
                self.saving = false; self.flow = .detail
                self.notice = nil
                ReceiptImportTiming.end(.saveWalletRefresh, since: refreshStarted)
            } catch is CancellationError { }
            catch {
                guard let self, self.isCurrent(session) else { return }
                self.saving = false; self.errorMessage = self.selected?.current.id != old?.current.id && self.flow == .detail ? "Receipt saved, but the wallet could not refresh. Return to the wallet and reopen it." : Self.storageMessage(error)
                if error as? ReceiptStoreError == .editConflict { self.errorMessage = String(localized: "This receipt changed elsewhere. Return to the wallet and reopen it before editing again.") }
            }
        }
    }
    func loadShoppingList() async throws -> ShoppingList {
        guard active, !privacyCovered, availability == .ready, let store else { throw ReceiptStoreError.closed }
        let session = sessionID
        let list = try await store.shoppingList()
        guard isCurrent(session), !privacyCovered else { throw CancellationError() }
        return list
    }

    func changeShoppingList(_ change: ShoppingList.Change) async throws -> ShoppingList {
        guard active, !privacyCovered, availability == .ready, let store else { throw ReceiptStoreError.closed }
        let session = sessionID
        let list = try await store.changeShoppingList(change, permit: permit)
        guard isCurrent(session), !privacyCovered else { throw CancellationError() }
        return list
    }

    func addShoppingPurchase(_ purchase: PurchaseEndpoint) async throws -> ShoppingList.Selection {
        guard active, !privacyCovered, availability == .ready, let store else { throw ReceiptStoreError.closed }
        let session = sessionID
        let selection = try await store.addShoppingPurchase(purchase, permit: permit)
        guard isCurrent(session), !privacyCovered else { throw CancellationError() }
        return selection
    }

    @discardableResult
    func saveReturnReminder(_ reminder: ReceiptReturnReminder?, receiptID: UUID) async throws -> Bool {
        guard active, !privacyCovered, !saving, let store, let reminders = returnReminders else {
            throw ReceiptStoreError.closed
        }
        guard (flow == .detail && selected?.id == receiptID) || (flow == .wallet && reminders[receiptID] != nil) else {
            throw ReceiptStoreError.notFound
        }
        let session = sessionID, lease = permit
        let cancelledToken = reminder?.isHandled == true ? reminders[receiptID]?.token : nil
        saving = true
        defer { if isCurrent(session) { saving = false } }
        try await store.setReturnReminder(reminder, for: receiptID, permit: lease)
        // A committed completion must cancel its old notification even if the app locked during the save.
        if let cancelledToken {
            if isCurrent(session) { returnReminders?[receiptID] = reminder }
            await cancelReturnNotification(cancelledToken, session: session)
            guard isCurrent(session) else { throw CancellationError() }
            return false
        }
        guard isCurrent(session) else { throw CancellationError() }
        returnReminders?[receiptID] = reminder
        let synchronization = reconcileReturnNotifications(requestPermission: reminder?.notifyAt != nil)
        let scheduled = await synchronization?.value ?? []
        guard isCurrent(session) else { throw CancellationError() }
        return reminder.map { scheduled.contains($0.token) } ?? false
    }

    func setReturnHandled(_ handled: Bool, receiptID: UUID) async throws {
        guard let current = returnReminders?[receiptID] else { throw ReceiptStoreError.notFound }
        guard current.isHandled != handled else { return }
        let reminder = ReceiptReturnReminder(token: UUID(), returnBy: current.returnBy,
                                             notifyAt: nil, handledAt: handled ? .now : nil)
        _ = try await saveReturnReminder(reminder, receiptID: receiptID)
    }

    private func cancelReturnNotification(_ token: UUID, session: UUID) async {
        let previous = returnNotificationQueue, scheduler = returnNotifications
        let update = Task { [weak self] in
            let scheduled = await previous?.value ?? []
            await scheduler.cancel(token: token)
            let remaining = scheduled.subtracting([token])
            if let self, self.isCurrent(session) { self.scheduledReturnReminders = remaining }
            return remaining
        }
        returnNotificationQueue = update
        _ = await update.value
    }

    @discardableResult
    private func reconcileReturnNotifications(requestPermission: Bool = false) -> Task<Set<UUID>, Never>? {
        guard let returnReminders else { return nil }
        let reminders = Array(returnReminders.values) + receipts.flatMap(\.itemReminders)
        let previous = returnNotificationQueue, scheduler = returnNotifications, session = sessionID
        let update = Task { [weak self] in
            _ = await previous?.value
            let scheduled = await scheduler.reconcile(reminders, requestPermission: requestPermission)
            if let self, self.isCurrent(session) { self.scheduledReturnReminders = scheduled }
            return scheduled
        }
        returnNotificationQueue = update
        return update
    }

    func openReturnReminder(_ token: UUID) {
        guard active, !privacyCovered, availability == .ready, !saving, flow == .wallet || flow == .detail else { return }
        guard let id = returnReminders?.first(where: { !$0.value.isHandled && $0.value.token == token })?.key
                ?? receipts.first(where: { $0.itemReminders.contains { $0.token == token } })?.id,
              let record = receipts.first(where: { $0.id == id }) else {
            return
        }
        if flow == .detail && selected?.id == id { return }
        endSearch()
        open(record)
    }

    func measureStorage() async throws -> ReceiptStorageUsage {
        guard active, !privacyCovered, let store else { throw CancellationError() }
        let session = sessionID
        let result = try await ReceiptStorageUsage.measure(store: store, inbox: sharedInbox)
        guard isCurrent(session), !privacyCovered else { throw CancellationError() }
        return result
    }

    func clearTemporaryFiles(_ files: [ReceiptTemporaryFiles.Candidate]) async throws -> Int {
        guard active, !privacyCovered, !saving, !backupBusy, backupExportURL == nil,
              preparedBackup == nil, flow == .wallet else { throw ReceiptStoreError.editConflict }
        let lease = permit
        let work = Task.detached(priority: .utility) {
            try ReceiptTemporaryFiles.clear(files, permit: lease)
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    func trashFromStorage(_ items: [ReceiptRecord]) async throws {
        guard active, !privacyCovered, !saving, !backupBusy, flow == .wallet, let store,
              !items.isEmpty else { throw ReceiptStoreError.editConflict }
        let session = sessionID
        saving = true
        defer { if sessionID == session { saving = false } }
        let entries = try await store.moveToTrash(items, permit: permit)
        guard isCurrent(session) else { return }
        recentlyDeleted.insert(contentsOf: entries, at: 0)
        let ids = Set(entries.map(\.id))
        for entry in entries {
            for i in customWallets.indices { customWallets[i].forgetReceipt(entry.id) }
            returnReminders?.removeValue(forKey: entry.id)
        }
        receipts.removeAll { ids.contains($0.id) }
        reconcileReturnNotifications()
    }

    private func refreshRefundOwners(_ removed: Set<UUID>, store: ReceiptStore) async throws {
        guard !removed.isEmpty else { return }
        let session = sessionID
        let owners = receipts.filter { record in
            record.organization?.itemCare?.contains { $0.refundID.map(removed.contains) == true } == true
        }
        for owner in owners {
            let current = try await store.receipt(id: owner.id)
            guard isCurrent(session) else { throw CancellationError() }
            if let current, current != owner, let index = receipts.firstIndex(of: owner) {
                receipts[index] = current
                if selected?.id == current.id { selected = current }
            }
        }
    }

    func refreshTrash() async {
        guard active, !privacyCovered, !saving, let store else { return }
        let session = sessionID
        let entries = try? await store.recentlyDeleted(permit: permit)
        guard isCurrent(session), !saving else { return }
        if let entries {
            let expired = Set(recentlyDeleted.map(\.id)).subtracting(entries.map(\.id))
            recentlyDeleted = entries
            trashError = nil
            try? await refreshRefundOwners(expired, store: store)
        }
        else { trashError = String(localized: "Couldn’t load Recently Deleted.") }
    }

    func changeTrash(_ entry: ReceiptStore.DeletedReceipt, action: ReceiptStore.TrashAction) async {
        guard active, !privacyCovered, !saving, let store else { return }
        let session = sessionID, lease = permit
        saving = true; trashError = nil
        var committed = false
        defer { if sessionID == session { saving = false } }
        do {
            try await store.changeTrash(entry, action: action, permit: lease)
            committed = true
            guard isCurrent(session) else { return }
            recentlyDeleted.removeAll { $0.token == entry.token }
            if action == .erase {
                try await refreshRefundOwners([entry.id], store: store)
            } else {
                let wallets = try await store.walletCollections()
                let reminders = try await store.returnReminders()
                let records = try await store.receipts()
                guard isCurrent(session) else { return }
                customWallets = wallets; returnReminders = reminders; receipts = records
                reconcileReturnNotifications()
                notice = nil
            }
        } catch {
            guard isCurrent(session) else { return }
            trashError = committed ? String(localized: "Recently Deleted changed. Reopen Sliplet to refresh the wallet.") : Self.storageMessage(error)
        }
    }

    func deleteSelected() { if let selected { deleteReceipt(selected) } }
    func deleteReceipt(_ record: ReceiptRecord) {
        guard active, !saving, let store else { return }
        let selected = record
        let session = sessionID, lease = permit
        saving = true
        task = Task { [weak self] in
            var committed = false
            do {
                let entry = try await store.moveToTrash(selected, permit: lease)
                committed = true
                try lease.check()
                guard let self, self.isCurrent(session) else { return }
                self.recentlyDeleted.insert(entry, at: 0)
                self.resetSavedEdit()
                self.selected = nil; self.image = nil; self.extraction = nil; self.draft = ReceiptReviewDraft()
                self.readerInput = nil; self.readerRevisionID = nil
                self.sourceVisible = false; self.sourceLineIDs = []; self.searchMatch = nil; self.flow = .wallet
                for index in self.customWallets.indices { self.customWallets[index].forgetReceipt(selected.id) }
                self.receipts.removeAll { $0.id == selected.id }
                if self.returnReminders?.removeValue(forKey: selected.id) != nil || !selected.itemReminders.isEmpty {
                    self.reconcileReturnNotifications()
                }
                self.notice = String(localized: "Moved to Recently Deleted for 30 days.")
                let records = try await self.refreshedList(store)
                guard self.isCurrent(session) else { return }
                self.saving = false; self.receipts = records
                self.walletFeedback = WalletFeedback(String(localized: "Moved to Recently Deleted"), .restore(entry))
            } catch is CancellationError { }
            catch {
                guard let self, self.isCurrent(session) else { return }
                self.saving = false
                if committed { self.notice = String(localized: "Receipt moved to Recently Deleted, but the wallet could not refresh. Reopen the wallet to try again.") }
                else { self.errorMessage = Self.storageMessage(error); if self.flow == .wallet { self.notice = self.errorMessage } }
                if self.flow == .wallet, let notice = self.notice { self.walletFeedback = WalletFeedback(notice) }
            }
        }
    }
    func organize(_ record: ReceiptRecord, action: ReceiptWalletAction, undoing: Bool = false) {
        guard active, !saving, let store, action == .archive || action == .star else { return }
        let session = sessionID, lease = permit
        saving = true
        task = Task { [weak self] in
            do {
                let updated = try await store.organize(id: record.id, expectedRevision: record.current.id, action: action, permit: lease)
                try lease.check()
                guard let self, self.isCurrent(session) else { return }
                if let index = self.receipts.firstIndex(where: { $0.id == record.id }) { self.receipts[index] = updated }
                if self.selected?.id == record.id { self.selected = updated }
                self.saving = false
                if action == .archive {
                    if self.flow == .detail { self.backToWallet() }
                    let message = updated.isArchived ? String(localized: "Receipt archived") : String(localized: "Receipt unarchived")
                    self.walletFeedback = WalletFeedback(message, undoing ? nil : .archive(updated.id, updated.current.id, updated.isArchived))
                }
            } catch {
                guard let self, self.isCurrent(session) else { return }
                self.saving = false; self.notice = Self.storageMessage(error)
                self.walletFeedback = WalletFeedback(Self.storageMessage(error))
                if self.flow == .detail { self.errorMessage = self.notice }
            }
        }
    }

    func saveItemCare(_ receipt: ReceiptRecord, value: ReceiptItemCare) async throws -> Bool {
        guard let store, active, !privacyCovered, !saving else { throw CancellationError() }
        let session = sessionID, lease = permit
        saving = true
        defer { if sessionID == session { saving = false } }
        let updated = try await store.setItemCare(receipt: receipt, value: value, permit: lease)
        try lease.check()
        guard isCurrent(session) else { throw CancellationError() }
        if let index = receipts.firstIndex(where: { $0.id == receipt.id }) { receipts[index] = updated }
        if selected?.id == receipt.id { selected = updated }
        let requested = value.reminders.filter { ($0.notifyAt ?? .distantPast) > .now }
        let scheduled = await reconcileReturnNotifications(requestPermission: !requested.isEmpty)?.value
        return requested.allSatisfy { scheduled?.contains($0.token) == true }
    }

    func saveNote(for id: UUID, expected: String?, note: String?) async throws {
        guard let store, active, !privacyCovered, !saving, selected?.id == id else { throw CancellationError() }
        let session = sessionID, lease = permit
        saving = true
        defer { if sessionID == session { saving = false } }
        let updated = try await store.setNote(id: id, expectedNote: expected, note: note, permit: lease)
        try lease.check()
        guard isCurrent(session) else { throw CancellationError() }
        if let index = receipts.firstIndex(where: { $0.id == id }) { receipts[index] = updated }
        if selected?.id == id { selected = updated }
        if searchMatch?.basis == .note { searchMatch = nil }
    }

    func saveTags(for id: UUID, expected: [String], tags: [String]) async throws {
        guard let store, active, !privacyCovered, !saving, selected?.id == id else { throw CancellationError() }
        let session = sessionID, lease = permit
        saving = true
        defer { if sessionID == session { saving = false } }
        let updated = try await store.setTags(id: id, expected: expected, tags: tags, permit: lease)
        try lease.check()
        guard isCurrent(session) else { throw CancellationError() }
        if let index = receipts.firstIndex(where: { $0.id == id }) { receipts[index] = updated }
        if selected?.id == id { selected = updated }
    }

    func addTags(_ tags: [String], to ids: Set<UUID>) async throws {
        guard let store, active, !privacyCovered, !saving, flow == .wallet, searching else { throw CancellationError() }
        guard ids.allSatisfy({ browsing.firstRowByReceipt[$0] != nil }) else { throw ReceiptStoreError.editConflict }
        let session = sessionID, lease = permit
        saving = true
        defer { if sessionID == session { saving = false } }
        let updated = try await store.addTags(tags, to: ids, permit: lease)
        try lease.check()
        guard isCurrent(session) else { throw CancellationError() }
        guard !updated.isEmpty else { return }
        let replacements = Dictionary(uniqueKeysWithValues: updated.map { ($0.id, $0) })
        receipts = receipts.map { replacements[$0.id] ?? $0 }
        completionFeedback &+= 1
    }

    func applyPurchaseGroups(_ change: PurchaseGroupChange) async throws -> PurchaseGroupChange? {
        guard let store, active, !privacyCovered, !saving else { throw CancellationError() }
        let session = sessionID, lease = permit
        saving = true
        defer { if sessionID == session { saving = false } }
        let updated = try await store.applyPurchaseGroups(change, permit: lease)
        try lease.check()
        guard isCurrent(session) else { throw CancellationError() }
        receipts = receipts.map { updated[$0.id] ?? $0 }
        if let current = selected, let replacement = updated[current.id] { selected = replacement }
        return change.undo(after: updated)
    }

    func savePurchaseDecision(first: ReceiptRecord, line firstLine: UUID,
                              second: ReceiptRecord, line secondLine: UUID,
                              verdict: PurchaseLinkDecision.Verdict?, pack: PurchaseLinkDecision.Pack,
                              priceEvidence: PurchasePriceEvidence? = nil, separateSecond: Bool = false) async throws {
        guard let store, active, !privacyCovered, !saving else { throw CancellationError() }
        let session = sessionID, lease = permit
        saving = true
        defer { if sessionID == session { saving = false } }
        let updated = try await store.savePurchaseLink(
            first: PurchaseEvidence(record: first, lineID: firstLine),
            second: PurchaseEvidence(record: second, lineID: secondLine),
            expectedFirstLinks: first.purchaseLinks?.id, expectedSecondLinks: second.purchaseLinks?.id,
            verdict: verdict, pack: pack, priceEvidence: priceEvidence, separateSecond: separateSecond, permit: lease)
        try lease.check()
        guard isCurrent(session) else { throw CancellationError() }
        // Publish both endpoints together so the UI never observes a half-updated link.
        receipts = receipts.map { old in updated.first { $0.id == old.id } ?? old }
        if let current = selected, let replacement = updated.first(where: { $0.id == current.id }) {
            selected = replacement
        }
    }

    func linkedRefunds(for purchase: ReceiptRecord) -> [ReceiptRecord] {
        orderedReceipts.filter { $0.refundLink?.matches(purchase) == true }
    }

    func saveRefundLink(_ refund: ReceiptRecord, change: ReceiptRefundChange) async throws {
        guard let store, active, !privacyCovered, !saving, flow == .detail, let selected,
              selected.id == refund.id || selected.id == change.purchaseID || refund.refundLink?.matches(selected) == true else {
            throw CancellationError()
        }
        let session = sessionID, lease = permit
        saving = true
        defer { if isCurrent(session) { saving = false } }
        let updated = try await store.saveRefundLink(refund: refund, change: change, permit: lease)
        try lease.check()
        guard isCurrent(session) else { throw CancellationError() }
        if case .unlink = change {
            try await refreshRefundOwners([refund.id], store: store)
            guard isCurrent(session) else { throw CancellationError() }
        }
        receipts = receipts.map { $0.id == updated.id ? updated : $0 }
        if selected.id == updated.id { self.selected = updated }
    }

    func purchaseOriginal(id: UUID) async throws -> ReceiptImage {
        guard let store, active, !privacyCovered else { throw CancellationError() }
        let session = sessionID, lease = permit
        let bytes = try await store.originalImage(receiptID: id)
        try lease.check()
        let image = try await Task.detached(priority: .userInitiated) { try ReceiptImage.decodeOriginal(bytes) }.value
        try lease.check()
        guard isCurrent(session) else { throw CancellationError() }
        return image
    }

    func customizeWallet(_ scope: ReceiptWalletScope, color: ReceiptWalletColor, paper: ReceiptPaperAppearance) async throws {
        var settings = walletSettings
        switch scope {
        case .collection(let id):
            try await changeCustomWallets(.customize(id: id, color: color, paper: paper))
            return
        case .all:
            settings.walletColor = color
            settings.allPaper = paper
        case .favorites:
            settings.favoritesColor = color
            settings.favoritesPaper = paper
        }
        guard active, !privacyCovered, !saving, let store else { throw CancellationError() }
        let session = sessionID, lease = permit
        saving = true
        defer { if sessionID == session { saving = false } }
        try await store.saveWalletSettings(settings, permit: lease)
        try lease.check()
        guard isCurrent(session) else { throw CancellationError() }
        walletSettings = settings
        refreshWalletSummaries()
    }

    private func refreshedList(_ store: ReceiptStore) async throws -> [ReceiptRecord] {
        #if DEBUG
        if failNextListRefresh { failNextListRefresh = false; throw ReceiptStoreError.injectedFailure }
        #endif
        return try await store.receipts()
    }

    func saveSplit(_ plan: ReceiptSplitPlan, finalize: Bool) {
        guard let store, let selected, active, !saving else { return }
        let session = sessionID, lease = permit
        saving = true; errorMessage = nil
        task = Task { [weak self] in
            do {
                let saved = try await store.saveSplit(id: selected.id, expectedRevision: selected.current.id,
                    expectedPlan: selected.splitPlan?.id, plan: plan, finalize: finalize, permit: lease)
                try lease.check()
                guard let self, self.isCurrent(session), self.selected?.id == selected.id else { return }
                self.selected = saved
                if let index = self.receipts.firstIndex(where: { $0.id == saved.id }) { self.receipts[index] = saved }
                self.saving = false; self.notice = finalize ? "Split finalized." : "Split choices saved."
                if finalize { self.completionFeedback &+= 1 }
            } catch is CancellationError { }
            catch {
                guard let self, self.isCurrent(session) else { return }
                self.saving = false
                self.errorMessage = (error as? SplitError)?.errorDescription ?? Self.storageMessage(error)
            }
        }
    }


    /// Backup cancellation has its own lease so cancelling a file chooser never locks the wallet.
    func cancelBackup() {
        let restoring = preparedBackup != nil && backupBusy
        if restoring { saving = false }
        backupPermit?.revoke(); backupTask?.cancel(); backupTask = nil; backupPermit = nil
        preparedBackup = nil; backupPreview = nil; backupExportURL = nil; pendingBackupSnapshot = nil
        if let directory = backupExportDirectory { try? FileManager.default.removeItem(at: directory) }
        backupExportDirectory = nil; backupBusy = false; backupMessage = nil
        // A revoke may follow an already completed commit. Refresh after the actor finishes rather
        // than leaving a stale wallet or claiming that cancellation undid committed receipts.
        if restoring, active, let store {
            let session = sessionID
            Task { [weak self] in
                if let records = try? await store.receipts(), let self, self.isCurrent(session) { self.receipts = records }
            }
        }
    }
    func beginBackupExport(password: String, mode: ReceiptBackupMode = .export) {
        guard active, availability == .ready, !privacyCovered, !saving, !backupBusy, let store else { return }
        cancelBackup()
        let lease = ReceiptOperationPermit(), session = sessionID
        backupPermit = lease; backupBusy = true
        let progress = ReceiptBackupProgress(.encrypting)
        backupProgress = progress
        backupTask = Task { [weak self] in
            var outputDirectory: URL?
            do {
                let directory = try ReceiptBackupArchive.temporaryDirectory(); outputDirectory = directory
                let url = directory.appendingPathComponent(mode.isEvaluation ? "Sliplet-recognition.slipleteval" : "Sliplet-backup.slipletbackup")
                var snapshot: BackupSnapshot?
                switch mode {
                #if DEBUG || SLIPLET_EVALUATION
                case .evaluation: try await store.exportEvaluation(to: url, password: password, permit: lease)
                #endif
                case .export: snapshot = try await store.exportBackup(to: url, password: password, permit: lease, progress: progress)
                case .restore, .verify: throw ReceiptBackupError.unsupported
                }
                try lease.check()
                guard let self, self.isCurrent(session) else { try? FileManager.default.removeItem(at: directory); return }
                self.pendingBackupSnapshot = snapshot
                self.backupExportDirectory = directory; self.backupExportURL = url; self.backupBusy = false
            } catch {
                if let outputDirectory { try? FileManager.default.removeItem(at: outputDirectory) }
                guard let self, self.isCurrent(session), self.backupPermit === lease else { return }
                self.backupBusy = false
                if !(error is CancellationError) { self.backupMessage = Self.backupErrorMessage(error) }
            }
        }
    }
    func prepareReimbursement(_ report: ReceiptReimbursement, pdf: Bool = false,
                              permit exportPermit: ReceiptOperationPermit) async throws -> ReceiptReimbursementArchive {
        guard active, availability == .ready, !privacyCovered, !saving, let store else { throw CancellationError() }
        let session = sessionID, walletPermit = permit
        let work = Task.detached(priority: .userInitiated) {
            try await ReceiptReimbursementArchive.prepare(report, permit: exportPermit, pdf: pdf) { row in
                try walletPermit.check()
                let bytes = try await store.originalImage(receiptID: row.id, expectedRevision: row.revisionID)
                try walletPermit.check()
                return bytes
            }
        }
        let archive = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
        try exportPermit.check()
        try walletPermit.check()
        guard isCurrent(session) else { throw CancellationError() }
        return archive
    }

    func finishBackupExport(saved: Bool, mode: ReceiptBackupMode = .export) {
        if mode.isEvaluation {
            cancelBackup()
            backupMessage = saved ? String(localized: "Recognition data saved. Keep its password separately.") : String(localized: "Export cancelled.")
            return
        }
        let snapshot = pendingBackupSnapshot
        cancelBackup()
        guard saved, let snapshot, let store, active else {
            backupMessage = String(localized: "Export cancelled. No backup was saved by Sliplet.")
            return
        }
        let session = sessionID, date = Date()
        backupMessage = String(localized: "Encrypted backup saved. Keep its password separately.")
        Task { [weak self] in
            do { try await store.recordBackupExport(snapshot, at: date) }
            catch {
                guard let self, self.isCurrent(session) else { return }
                self.backupMessage = String(localized: "Backup saved, but the export date could not be recorded.")
            }
            guard let self, self.isCurrent(session) else { return }
            await self.refreshBackupStatus()
        }
    }
    func prepareBackupRestore(url: URL, password: String, verifyOnly: Bool = false) {
        guard active, availability == .ready, !privacyCovered, !saving, !backupBusy, let store else { return }
        cancelBackup()
        let lease = ReceiptOperationPermit(), session = sessionID
        backupPermit = lease; backupBusy = true
        let progress = ReceiptBackupProgress(.opening)
        backupProgress = progress
        let work = Task.detached(priority: .userInitiated) {
            try await ReceiptBackupPreparation.prepare(url: url, password: password, permit: lease, progress: progress)
        }
        backupTask = Task { [weak self] in
            do {
                let prepared = try await withTaskCancellationHandler { try await work.value } onCancel: { lease.revoke(); work.cancel() }
                if verifyOnly {
                    let match = try await store.recordVerification(prepared, permit: lease)
                    guard let self, self.isCurrent(session), self.backupPermit === lease else { return }
                    let info = prepared.manifest
                    self.backupMessage = String(localized: "Backup verified. \(info.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(info.receiptCount) receipts. \(match) No data restored.")
                    self.backupBusy = false
                    await self.refreshBackupStatus()
                    return
                }
                progress.update(.comparing)
                let preview = try await store.previewBackup(prepared, permit: lease)
                try lease.check()
                guard let self, self.isCurrent(session), self.backupPermit === lease else { return }
                self.preparedBackup = prepared; self.backupPreview = preview; self.backupBusy = false
            } catch {
                guard let self, self.isCurrent(session), self.backupPermit === lease else { return }
                self.backupBusy = false
                if !(error is CancellationError) { self.backupMessage = Self.backupErrorMessage(error) }
            }
        }
    }
    func confirmBackupRestore() {
        guard active, !privacyCovered, !saving, !backupBusy, let store, let preparedBackup,
              let expected = backupPreview, expected.hasAdditions, let lease = backupPermit else { return }
        let session = sessionID
        backupBusy = true; saving = true; backupMessage = nil
        let progress = ReceiptBackupProgress(.comparing)
        backupProgress = progress
        backupTask = Task { [weak self] in
            var result: ReceiptBackupPreview?
            do {
                result = try await store.mergeBackup(preparedBackup, expected: expected, permit: lease, progress: progress)
                progress.update(.refreshing)
                let wallets = try await store.walletCollections()
                let records = try await store.receipts(); try lease.check()
                guard let self, self.isCurrent(session), self.backupPermit === lease, let result else { return }
                self.customWallets = wallets
                self.returnReminders?.merge(result.returns) { existing, _ in existing }
                self.receipts = records; self.preparedBackup = nil; self.backupPreview = nil
                self.saving = false; self.backupBusy = false
                var messages: [String] = []
                let receipts = "Restored \(result.added) \(result.added == 1 ? "receipt" : "receipts"). Kept \(result.skipped) existing \(result.skipped == 1 ? "receipt" : "receipts") unchanged."
                if result.total > 0 { messages.append(receipts) }
                if let shopping = result.shopping {
                    messages.append("Added \(shopping.added) \(shopping.added == 1 ? "shopping item" : "shopping items").")
                }
                if let wallets = result.wallets {
                    messages.append("Added \(wallets.added) custom \(wallets.added == 1 ? "wallet" : "wallets").")
                }
                if !result.returns.isEmpty {
                    messages.append(String(localized: "Return dates restored. Notifications are off for restored returns."))
                }
                self.backupMessage = messages.joined(separator: " ")
            } catch {
                guard let self, self.isCurrent(session), self.backupPermit === lease else { return }
                self.saving = false; self.backupBusy = false
                self.preparedBackup = nil; self.backupPreview = nil
                self.backupMessage = result == nil ? Self.backupErrorMessage(error) : String(localized: "Backup restored. Reopen Sliplet to refresh the wallet.")
            }
        }
    }
    static func backupErrorMessage(_ error: Error) -> String {
        if let backup = error as? ReceiptBackupError, let message = backup.errorDescription { return message }
        let failure = error as NSError
        if (failure.domain == NSCocoaErrorDomain && failure.code == CocoaError.fileWriteOutOfSpace.rawValue)
            || (failure.domain == NSPOSIXErrorDomain && failure.code == Int(ENOSPC)) {
            return String(localized: "Not enough storage. Free space on this device for a temporary copy, then try again.")
        }
        return String(localized: "Sliplet couldn’t finish the backup operation. Unlock your device, check available storage and try again.")
    }

    func backToWallet() {
        guard !saving else { return }
        let savedDraftFocus = savedDraftNavigation?.walletFocus
        resetImport()
        if let savedDraftFocus, walletLayout.indexByID[savedDraftFocus.receiptID] != nil {
            walletFocus = savedDraftFocus
        }
    }
    static func storageMessage(_ error: Error) -> String {
        guard let error = error as? ReceiptStoreError else { return String(localized: "Local storage could not complete this action. Your stored data has not been reset. Try again after unlocking.") }
        switch error {
        case .missingKey, .invalidKey, .authenticationFailed:
            return String(localized: "The local encryption key is missing or does not match. Existing receipts have not been reset. Keep the app and its data intact.")
        case .corruptStore, .unsupportedSchema:
            return String(localized: "This local store cannot be read safely. Existing data has not been reset. Keep the app and its data intact.")
        case .keychain, .protectionUnavailable, .closed:
            return String(localized: "Local storage is unavailable. Unlock the device and try again. Existing data has not been reset.")
        case .sizeLimit: return String(localized: "This receipt exceeds a local storage limit. Return to the wallet and try a new import. The existing receipt is unchanged.")
        case .editConflict: return String(localized: "This receipt changed elsewhere. Reopen it before editing again.")
        case .notFound: return String(localized: "This receipt is no longer available. Return to the wallet.")
        default: return String(localized: "The local save did not complete. Check your receipt and try again.")
        }
    }
    #if DEBUG
    /// DEBUG-only selected-file fixture, available solely after a synthetic-preview launch.
    /// Prepares one new receipt, a conflicting version, and a wallet with a manual exception.
    func prepareFictionalBackupForNativeCheck(verifyOnly: Bool = false) {
        guard SyntheticNativePreview.enabled, ProcessInfo.processInfo.arguments.contains("--p205-backup-fixture"),
              active, !saving, !backupBusy, let store, let existing = receipts.first else { return }
        cancelBackup()
        let session = sessionID, lease = ReceiptOperationPermit()
        backupPermit = lease; backupBusy = true
        let (image, draft) = SyntheticNativePreview.fixture(index: 2)
        backupTask = Task { [weak self] in
            var directory: URL?
            do {
                let root = try ReceiptBackupArchive.temporaryDirectory(); directory = root
                let key = try ReceiptBackupArchive.randomKey()
                let source = try ReceiptStore(directory: root, keyProvider: ReceiptBackupTemporaryKey(bytes: key))
                let now = Date()
                let extraction = ReceiptExtraction(capturedAt: now, recognizer: "FICTIONAL", recognizerVersion: "1",
                    parser: "FICTIONAL", parserVersion: "1", rawOCR: [], rawParserOutput: Data("{}".utf8), fields: draft.fields, issues: [])
                let created = try await source.create(extraction: extraction, originalImage: image, mediaType: "image/png",
                    correction: draft.fields, review: .sourceReviewed, reviewInput: JSONEncoder().encode(draft), permit: lease)
                let person = SplitParticipant(id: UUID(), name: "FICTIONAL PERSON")
                let plan = ReceiptSplitPlan(participants: [person], assignments: Dictionary(uniqueKeysWithValues: created.current.fields.items.map { ($0.id, [person.id]) }))
                let added = try await source.saveSplit(id: created.id, expectedRevision: created.current.id, expectedPlan: nil, plan: plan, finalize: true, permit: lease)
                try await source.close()
                let oldImage = try await store.originalImage(receiptID: existing.id)
                var fields = existing.current.fields; fields.merchant = "FICTIONAL DIFFERING BACKUP VERSION"
                let revision = ReceiptRevision(id: UUID(), createdAt: now, fields: fields, review: .draft)
                let conflict = ReceiptRecord(id: existing.id, createdAt: existing.createdAt, updatedAt: now, original: existing.original,
                    asset: existing.asset, revisions: existing.revisions + [revision], organization: existing.organization)
                let url = root.appendingPathComponent("native-fixture.slipletbackup")
                let merchant = existing.current.fields.merchant.map(ReceiptHistoryChoice.value) ?? .missing
                let wallet = ReceiptWalletCollection(id: UUID(), title: "Fictional Grocery", color: .ivory,
                    receipts: [added.id], rule: .init(merchants: [merchant]), excludedReceipts: [conflict.id])
                let writer = try ReceiptBackupArchive.Writer(url: url, password: "fictional-backup-password")
                try writer.write(JSONEncoder().encode(ReceiptBackupManifest(version: 4, storeSchema: ReceiptStore.schemaVersion,
                    createdAt: now, receiptCount: 2, walletSettings: ReceiptWalletSettings(), customWalletCount: 1, returnCount: 1)),
                    maximum: 16_384, permit: lease)
                for (record, bytes) in [(conflict, oldImage), (added, image)] {
                    try writer.write(JSONEncoder().encode(record), maximum: ReceiptStore.maximumRecordBytes, permit: lease)
                    try writer.write(bytes, maximum: ReceiptStore.maximumAssetBytes, permit: lease)
                }
                try writer.write(JSONEncoder().encode([wallet]), maximum: ReceiptStore.maximumRecordBytes, permit: lease)
                let entry = ReceiptBackupReturn(receiptID: added.id, returnBy: ReceiptBrowsingPeriod.today(), handledAt: now)
                try writer.write(JSONEncoder().encode([entry]), maximum: ReceiptStore.maximumRecordBytes, permit: lease)
                try writer.finish(); try lease.check()
                guard let self, self.isCurrent(session), self.backupPermit === lease else { try? FileManager.default.removeItem(at: root); return }
                self.backupBusy = false
                self.prepareBackupRestore(url: url, password: "fictional-backup-password", verifyOnly: verifyOnly)
                self.backupExportDirectory = root // Keep the encrypted fixture until this backup session closes.
            } catch {
                if let directory { try? FileManager.default.removeItem(at: directory) }
                guard let self, self.isCurrent(session), self.backupPermit === lease else { return }
                self.backupBusy = false; self.backupMessage = "Fictional backup setup failed."
            }
        }
    }
    /// Explicit simulator action only; append ten marked samples without resetting records or settings.
    func addFictionalDemoReceipts() async -> Int {
        guard let store, active, !saving else { return 0 }
        var added = 0
        let session = sessionID, lease = permit
        saving = true
        defer { if isCurrent(session) { saving = false } }
        do {
            var existing = Set(receipts.map { $0.asset.sha256 })
            for index in 0..<10 {
                try Task.checkCancellation(); try lease.check()
                let (bytes, draft) = SyntheticNativePreview.demoFixture(index: index)
                let digest = Data(SHA256.hash(data: bytes))
                if existing.contains(digest) { continue }
                let result = try await Task.detached { try ReceiptRecognitionJob().run(ReceiptImage.decode(bytes)) }.value
                _ = try await store.create(extraction: ReceiptParser.extraction(result), originalImage: bytes, mediaType: "image/png",
                    correction: draft.fields, review: .sourceReviewed, reviewInput: JSONEncoder().encode(draft), permit: lease)
                existing.insert(digest); added += 1
            }
            let records = try await store.receipts(); try lease.check()
            if isCurrent(session) { receipts = records }
        } catch {
            if isCurrent(session) { notice = "Demo receipt setup did not finish. Existing receipts are preserved." }
        }
        return added
    }
    /// Called only for the separate fictional-preview store configured at launch.
    func seedFictionalRecordsForPreview(count: Int) async {
        guard SyntheticNativePreview.enabled, let store, active else { return }
        do {
            try Task.checkCancellation()
            try await store.purgeAllReceipts()
            let settings = ReceiptWalletSettings(paperAppearance: ProcessInfo.processInfo.arguments.contains("--t05-white-paper") ? .alwaysWhite : .matchAppearance)
            try await store.saveWalletSettings(settings)
            walletSettings = settings
            customWallets = []
            if SyntheticNativePreview.mode.hasPrefix("correction-") {
                let (bytes, extraction, draft) = try SyntheticCorrectionPreview.fixture(SyntheticNativePreview.mode)
                _ = try await store.create(extraction: extraction, originalImage: bytes, mediaType: "image/png", correction: draft.fields,
                    review: .draft, reviewInput: JSONEncoder().encode(draft), permit: permit)
                receipts = try await store.receipts()
                return
            }
            if ["search", "search-large", "wallet-months", "wallet-navigation"].contains(SyntheticNativePreview.mode) {
                let walletNavigation = SyntheticNativePreview.mode == "wallet-navigation"
                for index in 0..<count {
                    try Task.checkCancellation()
                    let (bytes, extraction, draft) = SyntheticSearchPreview.fixture(
                        index, organized: walletNavigation || SyntheticNativePreview.mode == "wallet-months")
                    let receipt = try await store.create(extraction: extraction, originalImage: bytes, mediaType: "image/png", correction: draft.fields,
                        review: draft.date.isEmpty ? .draft : .sourceReviewed, reviewInput: JSONEncoder().encode(draft), permit: permit)
                    if (walletNavigation && index.isMultiple(of: 9)) || (ProcessInfo.processInfo.arguments.contains("--p43-populated") && index.isMultiple(of: 2)) {
                        _ = try await store.organize(id: receipt.id, expectedRevision: receipt.current.id, action: .star, permit: permit)
                    }
                }
                if SyntheticNativePreview.mode == "wallet-months",
                   ProcessInfo.processInfo.arguments.contains("--p3004-rule-wallets") {
                    for (name, color, merchant) in [("Grocery", ReceiptWalletColor.ivory, "FICTIONAL GROVE"),
                                                    ("Travel", .brown, "FICTIONAL HARBOR")] {
                        let rule = ReceiptWalletRule(merchants: [.value(merchant)])
                        customWallets = try await store.changeWalletCollections(
                            .create(id: UUID(), title: name, color: color, receipts: [], rule: rule), permit: permit)
                    }
                }
                receipts = try await store.receipts()
                return
            }
            var fixtures: [(Data, ReceiptReviewDraft, ReceiptExtraction)] = []
            for index in 0..<3 {
                try Task.checkCancellation()
                let (bytes, draft) = SyntheticNativePreview.fixture(index: index)
                let result = try await Task.detached { try ReceiptRecognitionJob().run(ReceiptImage.decode(bytes)) }.value
                fixtures.append((bytes, draft, try ReceiptParser.extraction(result)))
            }
            for index in 0..<count {
                try Task.checkCancellation()
                let (bytes, draft, extraction) = fixtures[index % 3]
                _ = try await store.create(extraction: extraction, originalImage: bytes, mediaType: "image/png", correction: draft.fields,
                    review: .sourceReviewed, reviewInput: JSONEncoder().encode(draft), permit: permit)
            }
            receipts = try await store.receipts()
        } catch is CancellationError { }
        catch { notice = "Synthetic preview setup failed." }
    }
    #endif

}
