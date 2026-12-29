import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// Keep UIKit's paging appearance and overflow behavior. The enclosing button
// owns taps, while horizontal drags use the same track as the leather pocket.
private struct WalletPageDots: UIViewRepresentable {
    let count: Int
    let index: Int

    func makeUIView(context: Context) -> UIPageControl {
        let dots = UIPageControl()
        dots.isUserInteractionEnabled = false
        dots.currentPageIndicatorTintColor = .label
        dots.pageIndicatorTintColor = .label.withAlphaComponent(0.32)
        return dots
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIPageControl, context: Context) -> CGSize? {
        // UIKit includes internal margins in its page capacity. Compressing
        // the bounds to the visible dot span collapses even two pages to one.
        let ideal = uiView.size(forNumberOfPages: count)
        return CGSize(width: min(ideal.width, 190), height: ideal.height)
    }

    func updateUIView(_ dots: UIPageControl, context: Context) {
        if dots.numberOfPages != count { dots.numberOfPages = count }
        if dots.currentPage != index { dots.currentPage = index }
    }
}

private struct FirstCaptureStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(scheme == .dark ? Color.black : .white)
            .frame(width: 64, height: 64)
            .background(scheme == .dark ? Color.white : .black, in: .circle)
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

private struct WalletSwitcherLabel: View {
    let paging: ReceiptWalletPaging
    let wallets: [ReceiptWalletSummary]
    let index: Int
    let reduced: Bool
    let feedbackEnabled: Bool
    @State private var lingering = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let moving = paging.tracking || paging.settling
        let dots = moving || lingering
        let page = wallets.firstIndex { $0.scope == paging.previewScope } ?? index
        let solid = ReceiptAccessibility.reduceTransparency(opaque) || ReceiptAccessibility.contrast(contrast) == .increased
        let label = ZStack {
            HStack(spacing: 4) {
                Image(systemName: "wallet.bifold").imageScale(.small)
                Text("Wallets")
            }
            .font(.caption.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(.primary.opacity(solid ? 1 : 0.76))
            .fixedSize()
            .padding(.horizontal, 11)
            .opacity(dots ? 0 : 1)
            WalletPageDots(count: wallets.count, index: page)
                // Follow the visible selection. Committing the same preview must not tick again.
                .sensoryFeedback(trigger: wallets[page].scope) { _, _ in
                    feedbackEnabled && (moving || (reduced && lingering)) ? .selection : nil
                }
                .scaleEffect(0.82)
                .frame(height: 28)
                .allowsHitTesting(false)
                .opacity(dots ? 1 : 0)
        }
        .frame(height: 28)
        Group {
            if solid {
                label.background(Color(uiColor: .secondarySystemBackground), in: .capsule)
                    .overlay { Capsule().stroke(.primary.opacity(0.5), lineWidth: 1) }
            } else {
                label.glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        .frame(minWidth: 90, minHeight: 44)
        .contentShape(Rectangle())
        .animation(reduced ? nil : .easeOut(duration: dots ? 0.09 : 0.2), value: dots)
        .task(id: moving) {
            if moving {
                lingering = true
            } else if lingering {
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { lingering = false }
            }
        }
    }
}

struct ReceiptHome: View {
    @Bindable var workspace: ReceiptWorkspace
    @Binding var hapticFeedbackEnabled: Bool
    let returnReminderRoute: ReceiptReturnReminderRoute
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingReturnReminder = false
    @State private var showingReceiptNote = false
    @State private var showingReceiptTags = false
    private enum WalletPresentation: Identifiable {
        case overview, assign(Set<UUID>)
        var id: Bool { if case .overview = self { true } else { false } }
    }
    @State private var walletPresentation: WalletPresentation?
    @State private var walletPaging = ReceiptWalletPaging()
    @State private var selectedSearchReceipts: Set<UUID>?
    @State private var showingBulkTags = false
    @State private var selectionReimbursement: ReceiptReimbursement?
    @State private var importChoices = false
    private enum ImportPickerMode: String, Identifiable {
        case check, replace, queue
        var id: Self { self }
    }
    private struct PhotoPickerResult {
        let session: UUID
        let mode: ImportPickerMode
        let photos: [PhotoImageLoader]
    }
    @State private var photoPickerMode: ImportPickerMode?
    @State private var photoPickerResult: PhotoPickerResult?
    @State private var camera = false
    @State private var cameraMode: ImportPickerMode = .check
    @State private var cameraSession: UUID?
    @State private var reviewAfterCamera = false
    @State private var cameraDismissalStarted: ReceiptImportTiming.Start = nil
    @State private var files = false
    @State private var filePickerMode: ImportPickerMode = .check
    @State private var discard = false
    @State private var discardStaleEdit = false
    @State private var discardPending = false
    @State private var confirmReplacement = false
    @State private var showingSharedReceipts = false
    @State private var sharedReceiptAddition: SharedReceiptInbox.Addition?
    @State private var sharedReceiptSelection: SharedReceiptSelection?
    private enum SharedReceiptSelection {
        case review(UUID), resume, draft(UUID)
    }
    @State private var duplicateSave: DuplicateSave?
    private struct DuplicateSave {
        let match: ReceiptImportMatch
        let asDraft: Bool
    }

    private func saveReview(asDraft: Bool) {
        editing = nil
        if let match = workspace.duplicateBeforeImportSave {
            duplicateSave = DuplicateSave(match: match, asDraft: asDraft)
        } else {
            workspace.save(asDraft: asDraft)
        }
    }
    @State private var delete = false
    @State private var deleteTarget: ReceiptRecord?
    @State private var sharingReceipt = false
    @State private var settings = false
    @State private var recoveryAISettings = false
    @State private var walletInformation = false
    @State private var showingShoppingList = false
    @State private var showingRefunds = false
    @State private var purchaseOverview: ReceiptOverviewNavigation?
    @State private var presentedPurchaseOverview: ReceiptOverviewNavigation?
    @State private var overviewReceiptID: UUID?
    @FocusState private var editing: String?
    @FocusState private var searchFocused: Bool
    @State private var focusSearchOnEntry = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var showsDuplicateSave: Binding<Bool> {
        Binding(get: { duplicateSave != nil }, set: { if !$0 { duplicateSave = nil } })
    }

    @ViewBuilder private func photoSources(replacing: Bool) -> some View {
        Button("Take a photo") { openCamera(replacing: replacing) }
        Button("Photo library") {
            photoPickerMode = replacing ? .replace : .check
        }
        Button("Files") { openFiles(replacing ? .replace : .check) }
    }

    private var availableQueueSlots: Int {
        SharedReceiptInbox.maximumCount - workspace.sharedReceiptIDs.count
    }

    private func finishPhotoPicker() {
        guard let result = photoPickerResult else { return }
        photoPickerResult = nil
        acceptPhotos(result)
    }

    private func acceptPhotos(_ result: PhotoPickerResult) {
        guard result.session == workspace.sessionID, let first = result.photos.first else { return }
        if result.mode == .queue || (result.mode == .check && result.photos.count > 1) {
            let photos = result.photos
            workspace.queuePhotos(count: photos.count, load: { try await photos[$0].load(boundedFile: true) },
                                  onQueued: showQueuedPhotos)
        } else {
            workspace.startImport(chooseRecognition: true, replacingPendingImport: result.mode == .replace) {
                try await first.load()
            }
        }
    }

    private func openFiles(_ mode: ImportPickerMode) {
        filePickerMode = mode
        files = true
    }

    private func finishFilePicker(_ result: Result<[URL], Error>, session: UUID, mode: ImportPickerMode) {
        guard session == workspace.sessionID else { return }
        switch result {
        case .success(let urls):
            guard let first = urls.first else { return }
            if mode == .queue || (mode == .check && urls.count > 1) {
                workspace.queueFiles(urls, onQueued: showQueuedPhotos)
            } else {
                workspace.importFile(first, chooseRecognition: true, replacingPendingImport: mode == .replace)
            }
        case .failure(let error):
            guard (error as NSError).code != CocoaError.userCancelled.rawValue else { return }
            if mode == .queue {
                workspace.sharedReceiptError = "Couldn’t open the selected files. Try again."
            } else {
                workspace.reportImportPickerFailure(replacingPendingImport: mode == .replace)
            }
        }
    }

    private func openCamera(replacing: Bool) {
        guard cameraSession == nil, workspace.active, !workspace.privacyCovered, !workspace.saving else { return }
        cameraMode = replacing ? .replace : (workspace.flow == .wallet && workspace.hasPendingImport ? .queue : .check)
        cameraSession = workspace.sessionID
        camera = true
    }

    private func finishCamera(_ result: ReceiptCameraResult) {
        guard camera else { return }
        camera = false
        guard let session = cameraSession, session == workspace.sessionID, workspace.active, !workspace.privacyCovered else { return }
        if cameraMode == .check && workspace.flow == .wallet && workspace.hasPendingImport { cameraMode = .queue }
        switch result {
        case .photo(let bytes, let quick):
            cameraDismissalStarted = ReceiptImportTiming.begin()
            if cameraMode == .queue {
                workspace.queuePhotos(count: 1, load: { _ in bytes }, onQueued: showQueuedPhotos)
            } else if quick && cameraMode == .check && workspace.flow == .wallet {
                workspace.quickCapture(bytes)
            } else {
                workspace.startImport(chooseRecognition: true, fromCamera: true,
                                      replacingPendingImport: cameraMode == .replace) { bytes }
            }
        case .library(let photos):
            acceptPhotos(PhotoPickerResult(session: session, mode: cameraMode, photos: photos))
        case .files(let urls):
            finishFilePicker(.success(urls), session: session, mode: cameraMode)
        case .review: reviewAfterCamera = true
        case .cancelled: break
        }
    }

    private func cameraDidDismiss() {
        let session = cameraSession
        cameraSession = nil
        ReceiptImportTiming.end(.cameraDismissal, since: cameraDismissalStarted)
        cameraDismissalStarted = nil
        defer { reviewAfterCamera = false }
        guard session == workspace.sessionID, workspace.active, !workspace.privacyCovered else { return }
        if reviewAfterCamera { showingSharedReceipts = true }
        confirmReplacement = workspace.importReplacementReady
    }

    private var canPresentFromWallet: Bool {
        guard scenePhase == .active, workspace.active, !workspace.privacyCovered,
              workspace.availability == .ready, !workspace.saving,
              workspace.flow == .wallet || workspace.flow == .detail,
              !showingReturnReminder, !showingReceiptNote, !showingReceiptTags, !showingBulkTags, selectedSearchReceipts == nil, !settings, !sharingReceipt, !walletInformation, !showingShoppingList,
              !workspace.splitVisible, !workspace.sourceVisible, workspace.detailLine == nil,
              !workspace.searchFiltersExpanded, !showingSharedReceipts,
              presentedPurchaseOverview == nil, walletPresentation == nil, !showingRefunds,
              cameraSession == nil, !workspace.importReplacementReady,
              photoPickerMode == nil, !files, !delete, !importChoices else { return false }
        return true
    }

    private var readyReturnReminder: UUID? {
        canPresentFromWallet ? returnReminderRoute.pending : nil
    }

    private var captureRequest: ContinuousClock.Instant? {
        guard scenePhase == .active, workspace.active, !workspace.privacyCovered,
              workspace.availability == .ready else { return nil }
        return CaptureRequest.shared.pending
    }

    private var canCheckSharedReceipts: Bool {
        scenePhase == .active && workspace.active && !workspace.privacyCovered &&
        workspace.availability == .ready && workspace.flow == .wallet && !workspace.searching && !workspace.saving
    }

    private var presentedContent: some View {
        let session = workspace.sessionID
        return NavigationStack {
            screen(isSearchRoute: false)
                .navigationDestination(isPresented: $workspace.searching) { screen(isSearchRoute: true) }
        }
        .fullScreenCover(isPresented: $camera, onDismiss: cameraDidDismiss) {
            ReceiptCameraView(walletCapture: cameraMode != .replace && workspace.flow == .wallet,
                              workspace: workspace, completion: finishCamera)
        }
        .sheet(item: $photoPickerMode, onDismiss: finishPhotoPicker) { mode in
            ReceiptPhotoPicker(selectionLimit: mode == .replace ? 1 : max(1, availableQueueSlots)) { photos in
                photoPickerResult = PhotoPickerResult(session: session, mode: mode, photos: photos)
                photoPickerMode = nil
            }.ignoresSafeArea()
        }
        .fileImporter(isPresented: $files, allowedContentTypes: [.png, .jpeg, .heic, .heif, .pdf],
                      allowsMultipleSelection: filePickerMode != .replace && availableQueueSlots > 1) { result in
            finishFilePicker(result, session: session, mode: filePickerMode)
            filePickerMode = .check
        }
        .confirmationDialog(workspace.canPauseImport ? "Leave this import?" : "Discard unsaved changes?",
                            isPresented: $discard, titleVisibility: .visible) {
            if workspace.canPauseImport {
                Button("Keep for later", action: workspace.pauseImport)
                    .accessibilityIdentifier("pauseReceiptImport")
            }
            Button("Discard changes", role: .destructive) { workspace.finishEditing() }
        } message: {
            if workspace.canPauseImport {
                Text("You can pick up where you left off from Wallet.")
            } else {
                Text("Only receipts you explicitly saved are kept.")
            }
        }
        .alert("This receipt has changed", isPresented: $discardStaleEdit) {
            Button("Keep old edits", role: .cancel) {}
            Button("Discard old edits", role: .destructive, action: workspace.discardStaleSavedEdit)
        } message: {
            Text("The unfinished edit is based on an earlier version. Discard it to edit the current receipt.")
        }
        .confirmationDialog("Discard unfinished import?", isPresented: $discardPending, titleVisibility: .visible) {
            Button("Discard import", role: .destructive, action: workspace.discardPendingImport)
                .accessibilityIdentifier("discardPendingImportConfirm")
        } message: { Text("This removes the photo and progress for this import from Sliplet.") }
        .alert("Replace unfinished import?", isPresented: $confirmReplacement) {
            Button("Keep current import", role: .cancel, action: workspace.cancelImportReplacement)
            Button("Replace import", role: .destructive, action: workspace.confirmImportReplacement)
        } message: {
            Text("The new photo will replace your current photo and its unsaved progress.")
        }
        .alert(duplicateSave?.match.kind == .samePhoto ? "Photo already saved" : "Possible duplicate",
               isPresented: showsDuplicateSave, presenting: duplicateSave) { decision in
            if decision.match.kind == .samePhoto {
                Button("Open saved receipt") { workspace.openSavedDuplicate(decision.match.record) }
                    .accessibilityIdentifier("openSavedDuplicate")
            }
            Button(decision.asDraft ? "Save separate draft" : "Save separately") {
                if !workspace.privacyCovered { workspace.save(asDraft: decision.asDraft) }
            }.accessibilityIdentifier("saveDuplicateSeparately")
            Button("Keep reviewing", role: .cancel) { }
        } message: { decision in
            if decision.match.kind == .samePhoto {
                Text("This photo is already in your wallet. Opening the saved receipt discards this import.")
            } else {
                Text("A saved receipt has the same store, date, total and receipt lines. If these are separate purchases, you can keep both.")
            }
        }
        .alert("Move to Recently Deleted?", isPresented: $delete) {
            Button("Move to Recently Deleted", role: .destructive) { if let deleteTarget { workspace.deleteReceipt(deleteTarget) }; deleteTarget = nil }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        } message: { Text("You can recover this receipt and its original in Settings for 30 days. New backups won’t include them.") }
        .sheet(item: $workspace.detailLine) { line in
            ReceiptFocusedCorrectionView(workspace: workspace, check: line.check, detailLine: line)
        }
        .sheet(isPresented: $sharingReceipt) {
            if let id = workspace.selected?.id { ReceiptShareView(workspace: workspace, receiptID: id) }
        }
        .sheet(isPresented: $showingReceiptNote) {
            if workspace.active, !workspace.privacyCovered, let record = workspace.selected {
                ReceiptNoteEditor(note: record.note) { expected, value in
                    try await workspace.saveNote(for: record.id, expected: expected, note: value)
                }.id(record.id)
            }
        }
        .sheet(isPresented: $showingReceiptTags) {
            if workspace.active, !workspace.privacyCovered, let record = workspace.selected {
                ReceiptTagEditor(tags: record.tags, available: workspace.browseTags) { expected, tags in
                    try await workspace.saveTags(for: record.id, expected: expected, tags: tags)
                }.id(record.id)
            }
        }
        .sheet(isPresented: $showingBulkTags) {
            if workspace.active, !workspace.privacyCovered, let ids = selectedSearchReceipts, !ids.isEmpty {
                ReceiptTagEditor(tags: [], available: workspace.browseTags, receiptCount: ids.count) { _, tags in
                    try await workspace.addTags(tags, to: ids)
                    endReceiptSelection()
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { selectionReimbursement != nil },
            set: { if !$0 { selectionReimbursement = nil } }
        )) {
            if let report = selectionReimbursement {
                NavigationStack {
                    ReceiptReimbursementView(workspace: workspace, report: report)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { selectionReimbursement = nil }
                                    .accessibilityIdentifier("closeSelectedReimbursement")
                            }
                        }
                }
            }
        }
        .onChange(of: workspace.privacyCovered) { _, covered in
            if covered {
                showingReceiptNote = false
                showingReceiptTags = false
                showingRefunds = false
                walletPresentation = nil
                // The Files picker can briefly make the scene inactive.
                if selectionReimbursement == nil { endReceiptSelection() }
            }
        }
        .sheet(isPresented: $showingReturnReminder) {
            if let receiptID = workspace.selected?.id {
                ReceiptReturnReminderView(workspace: workspace, receiptID: receiptID)
            }
        }
        .sheet(isPresented: $showingRefunds) {
            if let receiptID = workspace.selected?.id {
                ReceiptRefundsView(workspace: workspace, receiptID: receiptID)
            }
        }
        .sheet(isPresented: $workspace.splitVisible) { ReceiptSplitView(workspace: workspace) }
        .sheet(isPresented: $workspace.sourceVisible) { ReceiptSourceView(workspace: workspace) }
        .sheet(isPresented: $workspace.searchFiltersExpanded) { ReceiptBrowseFiltersView(workspace: workspace) }
        .sheet(isPresented: $walletInformation) { WalletInformationView() }
        .sheet(isPresented: $settings) {
            ReceiptWalletSettingsView(workspace: workspace, hapticFeedbackEnabled: $hapticFeedbackEnabled)
                .dynamicTypeSize(typeSize)
        }
        .sheet(isPresented: $showingShoppingList) {
            if workspace.active && !workspace.privacyCovered {
                ShoppingListView(workspace: workspace)
                    .dynamicTypeSize(typeSize)
            } else {
                ReceiptLockScreen()
            }
        }
        .sheet(item: $presentedPurchaseOverview, onDismiss: finishOverviewPresentation) { navigation in
            if workspace.privacyCovered {
                ReceiptLockScreen()
            } else {
                ReceiptPurchaseOverviewView(workspace: workspace, showWalletMonth: { key in
                    guard workspace.active, !workspace.privacyCovered else { return }
                    workspace.focusWalletMonth(key)
                    presentedPurchaseOverview = nil
                }, navigation: navigation, records: workspace.walletReceipts,
                   scopeTitle: workspace.overviewScopeTitle,
                   revision: workspace.purchaseOverviewRevision) { id in
                    overviewReceiptID = id
                    presentedPurchaseOverview = nil
                }.dynamicTypeSize(typeSize)
            }
        }
        .sheet(isPresented: $recoveryAISettings) {
            NavigationStack {
                ReceiptAISettingsView(connection: workspace.aiConnection, privacyCovered: workspace.privacyCovered)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { recoveryAISettings = false }
                        }
                    }
            }
        }
    }

    @ViewBuilder
    private func walletSheet(_ presentation: WalletPresentation) -> some View {
        if workspace.privacyCovered {
            ReceiptLockScreen()
        } else {
            switch presentation {
            case .overview:
                ReceiptWalletOverview(workspace: workspace) { scope in
                    workspace.selectWallet(scope)
                    walletPresentation = nil
                }
                .dynamicTypeSize(typeSize)
            case .assign(let receipts):
                ReceiptWalletAssignment(workspace: workspace, receipts: receipts) { walletPresentation = nil }
            }
        }
    }

    var body: some View {
        AnyView(presentedContent)
        .sheet(item: $walletPresentation, content: walletSheet)
        .sheet(isPresented: $showingSharedReceipts, onDismiss: finishSharedReceiptSelection) {
            if workspace.privacyCovered {
                ReceiptLockScreen()
            } else {
                ReceiptSharedInboxView(workspace: workspace, addition: sharedReceiptAddition, review: { id in
                    sharedReceiptSelection = .review(id)
                    showingSharedReceipts = false
                }, resume: {
                    sharedReceiptSelection = .resume
                    showingSharedReceipts = false
                }, openDraft: { id in
                    sharedReceiptSelection = .draft(id)
                    showingSharedReceipts = false
                })
                .dynamicTypeSize(typeSize)
            }
        }
        .disabled(workspace.saving)
        .accessibilityHidden(workspace.photoQueueProgress != nil)
        .overlay {
            if let progress = workspace.photoQueueProgress, !workspace.privacyCovered {
                ReceiptPhotoQueueProgressView(progress: progress, cancel: workspace.cancelAddingPhotos)
            }
        }
        .alert("Import progress unavailable", isPresented: Binding(
            get: { cameraSession == nil && workspace.flow != .wallet && !workspace.openedFromSavedDraftShortcut && workspace.importCheckpointError != nil },
            set: { if !$0 { workspace.dismissCheckpointError() } }
        )) {
            Button("OK", role: .cancel) { workspace.dismissCheckpointError() }
        } message: { Text(workspace.importCheckpointError ?? "") }
        .alert("Couldn’t open draft", isPresented: Binding(
            get: { workspace.savedDraftOpenError != nil },
            set: { if !$0 { workspace.savedDraftOpenError = nil } }
        )) {
            Button("OK", role: .cancel) { workspace.savedDraftOpenError = nil }
        } message: { Text(workspace.savedDraftOpenError ?? "") }
        .alert("Waiting receipts", isPresented: Binding(
            get: { workspace.sharedReceiptError != nil && !workspace.privacyCovered && !showingSharedReceipts },
            set: { if !$0 { workspace.sharedReceiptError = nil } }
        )) {
            Button("OK", role: .cancel) { workspace.sharedReceiptError = nil }
        } message: {
            Text(workspace.sharedReceiptError ?? "")
        }
        .task(id: canCheckSharedReceipts) {
            guard canCheckSharedReceipts else { return }
            await workspace.refreshSharedReceipts()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            workspace.refreshCalendarGrouping()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in
            workspace.refreshWalletPreviews()
        }
        .onChange(of: captureRequest, initial: true) { _, request in
            guard request != nil, CaptureRequest.shared.consume(),
                  canPresentFromWallet, returnReminderRoute.pending == nil,
                  workspace.flow == .wallet, !workspace.searching else { return }
            openCamera(replacing: false)
        }
        .onChange(of: readyReturnReminder, initial: true) { _, token in
            guard let token else { return }
            returnReminderRoute.pending = nil
            workspace.openReturnReminder(token)
        }
        .task(id: workspace.saveConfirmationID) {
            guard let id = workspace.saveConfirmationID else { return }
            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
            if workspace.saveConfirmationID == id { workspace.saveConfirmationID = nil }
        }
        .onChange(of: workspace.flow) { _, flow in
            if flow != .wallet {
                searchFocused = false
                endReceiptSelection()
            }
            if flow == .wallet && overviewReceiptID != nil {
                overviewReceiptID = nil
                presentedPurchaseOverview = workspace.active && !workspace.privacyCovered ? purchaseOverview : nil
            }
        }
        .onChange(of: workspace.searching) { _, searching in
            if !searching {
                searchFocused = false
                focusSearchOnEntry = false
                endReceiptSelection()
                workspace.endSearch()
            }
        }
        .onChange(of: workspace.browseVersion) { _, _ in
            guard let selectedSearchReceipts else { return }
            let visible = selectedSearchReceipts.filter { workspace.browsing.firstRowByReceipt[$0] != nil }
            if visible != selectedSearchReceipts { self.selectedSearchReceipts = visible }
        }
        .onChange(of: workspace.importReplacementReady) { _, ready in
            if cameraSession == nil { confirmReplacement = ready }
        }
        .onChange(of: workspace.aiConnection.canUseAI) { _, ready in
            if !ready && workspace.aiUploadStarted && workspace.flow == .reading { workspace.stopReading() }
        }
        .tint(.primary)
        .environment(\.receiptPaperAppearance, workspace.walletSummary.paperAppearance)
        .environment(\.receiptWalletColor, workspace.walletSummary.color)
    }

    private func screen(isSearchRoute: Bool) -> some View {
        // When opening a result, the covered Wallet remains on the stack at its original scroll position.
        let screenFlow: ReceiptWorkspace.Flow = !isSearchRoute && workspace.searching ? .wallet : workspace.flow
        let content = AnyView(screenContent(screenFlow, isSearchRoute: isSearchRoute))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { screenBackground(screenFlow, isSearchRoute: isSearchRoute) }
            .navigationTitle(isSearchRoute && screenFlow == .wallet ? searchTitle : title(for: screenFlow))
            .navigationBarBackButtonHidden(isSearchRoute && screenFlow != .wallet)
            .navigationBarTitleDisplayMode(.inline)
        // Bound the generic view type across the navigation, toolbar and safe-area layers.
        // Resolving the combined type crashed during startup on iOS 27.2.1.
        let chrome = AnyView(content.toolbar { screenToolbar(screenFlow, isSearchRoute: isSearchRoute) })
        return chrome
        .overlay(alignment: .top) {
            if screenFlow == .wallet, !workspace.privacyCovered, workspace.active,
               isSearchRoute == workspace.searching, let feedback = workspace.walletFeedback {
                WalletFeedbackBar(workspace: workspace, feedback: feedback)
                    .id(feedback.id)
                    .padding(.horizontal, 16).padding(.top, 6)
            }
        }
        .safeAreaBar(edge: .top, spacing: 0) {
            if let stage = importStage(for: screenFlow) {
                ReceiptImportProgress(stage: stage)
            } else if screenFlow == .detail && !workspace.privacyCovered {
                let drafts = isSearchRoute ? 0 : workspace.nextDraftIDs.count
                let count = isSearchRoute ? 0 : max(drafts, workspace.postSaveQueueCount)
                let reminder = workspace.selected.flatMap { workspace.returnReminders?[$0.id] }
                let linkedRefundCount = workspace.selected.map { workspace.linkedRefunds(for: $0).count } ?? 0
                if count > 0 || reminder != nil || linkedRefundCount > 0 {
                    VStack(spacing: 0) {
                        if let reminder { returnReminderBanner(reminder) }
                        if linkedRefundCount > 0 { refundsBanner(linkedRefundCount) }
                        if count > 0 { reviewNextAfterSaveBar(count: count, drafts: drafts > 0) }
                    }
                }
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if workspace.availability == .ready && !workspace.privacyCovered && [.detail, .review].contains(screenFlow) {
                bottomActions(for: screenFlow).modifier(ReceiptActionBarLayout())
            }
        }
        .ignoresSafeArea(.keyboard, edges: !isSearchRoute && screenFlow == .wallet ? .bottom : [])
    }

    private func importStage(for flow: ReceiptWorkspace.Flow) -> ReceiptImportStage? {
        guard workspace.availability == .ready, !workspace.privacyCovered, workspace.selected == nil else { return nil }
        switch flow {
        case .loading: return .photo
        case .preparingUpload: return workspace.importStep == .photo ? .photo : .read
        case .reading: return .read
        case .failed: return workspace.image == nil ? .photo : .read
        case .review: return .review
        case .detail, .wallet: return nil
        }
    }

    @ViewBuilder private func screenContent(_ screenFlow: ReceiptWorkspace.Flow, isSearchRoute: Bool) -> some View {
        Group {
            if workspace.privacyCovered { ReceiptLockScreen() }
            else {
                switch workspace.availability {
                case .closed, .opening: SlipLoading("Opening local wallet")
                case .failed(let message):
                    ContentUnavailableView {
                        Label("Wallet unavailable", systemImage: "lock.trianglebadge.exclamationmark")
                    } description: { Text(message) } actions: { Button("Try again", action: workspace.retryOpen).buttonStyle(ReceiptSecondaryStyle()) }
                case .ready: flow(screenFlow, isSearchRoute: isSearchRoute)
                }
            }
        }
    }

    @ViewBuilder private func screenBackground(_ screenFlow: ReceiptWorkspace.Flow, isSearchRoute: Bool) -> some View {
        if workspace.availability == .ready && !workspace.privacyCovered &&
            (screenFlow == .detail || (screenFlow == .wallet && !isSearchRoute)) {
            // The retained Wallet and its reader share lighting throughout the paper transition.
            AtmosphericBackground().ignoresSafeArea()
        } else {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
        }
    }

    @ToolbarContentBuilder private func screenToolbar(_ screenFlow: ReceiptWorkspace.Flow, isSearchRoute: Bool) -> some ToolbarContent {
        if workspace.availability == .ready && !workspace.privacyCovered {
            workflowToolbar(screenFlow, isSearchRoute: isSearchRoute)
            browseToolbar(screenFlow, isSearchRoute: isSearchRoute)
            detailToolbar(screenFlow)
            #if DEBUG
            if !isSearchRoute { debugToolbar(screenFlow) }
            #endif
        }
    }

    @ToolbarContentBuilder private func workflowToolbar(_ screenFlow: ReceiptWorkspace.Flow, isSearchRoute: Bool) -> some ToolbarContent {
        let previousImportStep = screenFlow == .preparingUpload && workspace.photoDuplicatePrompt == nil
            ? workspace.importStep.previous : nil
        if screenFlow != .wallet && screenFlow != .reading && screenFlow != .loading {
            ToolbarItem(placement: .topBarLeading) {
                Button(screenFlow == .preparingUpload ? (previousImportStep != nil ? "Back" : "Cancel") : screenFlow == .review ? "Cancel" : isSearchRoute ? "Search" : overviewReceiptID != nil ? "Purchase overview" : "Wallet", systemImage: "chevron.left") {
                    if screenFlow == .preparingUpload && workspace.importCropping { workspace.importCropping = false }
                    else if let previousImportStep {
                        workspace.navigateImport(to: previousImportStep)
                    }
                    else if screenFlow == .review && !workspace.canPauseImport && !workspace.hasUnsavedReviewChanges {
                        editing = nil; workspace.finishEditing()
                    }
                    else if screenFlow == .review || screenFlow == .reading || screenFlow == .loading || screenFlow == .preparingUpload || (screenFlow == .failed && workspace.image != nil) { editing = nil; discard = true }
                    else { workspace.backToWallet() }
                }.disabled(workspace.saving).accessibilityIdentifier("back")
            }
        }
        if workspace.image != nil && screenFlow != .wallet && screenFlow != .reading && screenFlow != .loading {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editing = nil
                    let match = isSearchRoute && screenFlow == .detail ? workspace.searchMatch : nil
                    workspace.showSource(ids: match?.sourceLineIDs ?? [])
                } label: { Text("Original") }
                    .accessibilityIdentifier("original").disabled(workspace.saving)
            }
        }
    }

    private var searchTitle: String {
        guard let selection = selectedSearchReceipts else { return String(localized: "Search") }
        return selection.isEmpty ? String(localized: "Select receipts") : String(localized: "\(selection.count) selected")
    }

    private func endReceiptSelection() {
        showingBulkTags = false
        selectionReimbursement = nil
        selectedSearchReceipts = nil
    }

    private func beginReceiptSelection() {
        searchFocused = false
        selectedSearchReceipts = []
    }

    private var allMatchingReceiptsSelected: Bool {
        workspace.browsing.receiptCount > 0 && selectedSearchReceipts?.count == workspace.browsing.receiptCount
    }

    private var receiptSelectionActions: some View {
        let selectionUnavailable = workspace.saving || (selectedSearchReceipts?.isEmpty ?? true)
        return ReceiptPairedActions {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Button(allMatchingReceiptsSelected ? "Deselect all" : "Select all") {
                    selectedSearchReceipts = allMatchingReceiptsSelected ? [] : Set(workspace.browsing.firstRowByReceipt.keys)
                }
                .buttonStyle(ReceiptSecondaryStyle())
                .disabled(workspace.saving || workspace.browsing.receiptCount == 0)
                .accessibilityIdentifier("selectAllSearchReceipts")

                Menu {
                    Button("Add to Wallet", systemImage: "wallet.bifold") {
                        if let selectedSearchReceipts { walletPresentation = .assign(selectedSearchReceipts) }
                    }
                    .accessibilityIdentifier("addSelectionToWallet")
                    Button("Add tags", systemImage: "tag") { showingBulkTags = true }
                        .accessibilityIdentifier("addTagsToSearchSelection")
                } label: {
                    Label("Organize", systemImage: "tray")
                }
                .buttonStyle(ReceiptSecondaryStyle())
                .disabled(selectionUnavailable)
                .accessibilityIdentifier("organizeSearchSelection")
            }
        } primary: {
            Button(action: previewSelectedReimbursement) { ReceiptExportLabel() }
                .buttonStyle(ReceiptProminentStyle())
                .disabled(selectionUnavailable)
                .accessibilityIdentifier("exportSearchSelection")
        }
    }

    private func previewSelectedReimbursement() {
        guard workspace.active, !workspace.privacyCovered, !workspace.saving,
              let ids = selectedSearchReceipts, !ids.isEmpty else { return }
        let report = ReceiptReimbursement(selectedIDs: ids, records: workspace.orderedReceipts)
        if report.rows.count == ids.count { selectionReimbursement = report }
    }

    @ToolbarContentBuilder private func browseToolbar(_ screenFlow: ReceiptWorkspace.Flow, isSearchRoute: Bool) -> some ToolbarContent {
        if screenFlow == .wallet && isSearchRoute && selectedSearchReceipts != nil {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Cancel", action: endReceiptSelection)
                    .disabled(workspace.saving)
                    .accessibilityIdentifier("cancelSearchReceiptSelection")
            }
        } else if screenFlow == .wallet {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !isSearchRoute {
                    Button("Search", systemImage: "magnifyingglass", action: openSearch)
                        .accessibilityIdentifier("receiptSearch")
                }
                Button("Filters", systemImage: workspace.hasBrowseFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    workspace.searchFiltersExpanded = true
                }.accessibilityIdentifier("searchFilters")
                if isSearchRoute && workspace.browsing.receiptCount > 0 {
                    Button("Select", action: beginReceiptSelection)
                        .disabled(workspace.saving)
                        .accessibilityIdentifier("selectSearchReceipts")
                }
            }
            if !isSearchRoute {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { settings = true }
                        .accessibilityIdentifier("walletSettings")
                }
            }
        }
    }

    private func reviewNextAfterSaveBar(count: Int, drafts: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text(drafts ? (count == 1 ? "1 draft left" : "\(count) drafts left")
                 : (count == 1 ? "1 receipt waiting" : "\(count) receipts waiting"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button(drafts ? "Next draft" : "Review next receipt", systemImage: "arrow.right") {
                if drafts { workspace.reviewNextDraft() } else { workspace.reviewNextAfterSaving() }
            }
                .buttonStyle(ReceiptSecondaryStyle())
                .disabled(workspace.saving)
                .accessibilityIdentifier("reviewNextAfterSave")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
    }

    private func returnReminderBanner(_ reminder: ReceiptReturnReminder) -> some View {
        let date = ReceiptDateSelection.date(ExactInput.dateText(reminder.returnBy))
        let label = reminder.isHandled ? "Return handled" :
            date.map { "Return by " + $0.formatted(date: .abbreviated, time: .omitted) } ?? "Return reminder"
        let symbol = reminder.isHandled ? "checkmark.circle" :
            workspace.scheduledReturnReminders.contains(reminder.token) ? "bell" : "calendar"
        return Button { showingReturnReminder = true } label: {
            Label(label, systemImage: symbol)
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .accessibilityIdentifier("returnReminderBanner")
    }

    @ToolbarContentBuilder private func detailToolbar(_ screenFlow: ReceiptWorkspace.Flow) -> some ToolbarContent {
        if screenFlow == .detail {
            if workspace.selected != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    ReceiptShareButton { sharingReceipt = true }.disabled(workspace.saving)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let record = workspace.selected {
                        Button(record.isStarred ? "Unstar receipt" : "Star receipt", systemImage: record.isStarred ? "star.fill" : "star") { workspace.organize(record, action: .star) }
                        Button("Add to Wallet", systemImage: "wallet.bifold") {
                            walletPresentation = .assign([record.id])
                        }
                        .accessibilityIdentifier("addReceiptToWallet")
                        Button(record.note == nil ? "Add note" : "Edit note", systemImage: "note.text") {
                            showingReceiptNote = true
                        }
                        .disabled(workspace.saving)
                        .accessibilityIdentifier("openReceiptNote")
                        Button("Tags", systemImage: "tag") { showingReceiptTags = true }
                            .disabled(workspace.saving)
                            .accessibilityIdentifier("openReceiptTags")
                        Divider()
                        if let reminders = workspace.returnReminders {
                            let reminder = reminders[record.id]
                            Button(reminder?.isHandled == true ? "Return details" :
                                    reminder == nil ? "Set return reminder" : "Edit return reminder",
                                   systemImage: "bell") { showingReturnReminder = true }
                                .accessibilityIdentifier("openReturnReminder")
                        }
                        if record.refundLink != nil || record.positiveRefundConfirmed == true ||
                            ReceiptRefundLink.isPurchase(record) || !workspace.linkedRefunds(for: record).isEmpty {
                            Button(record.refundLink != nil ? "Linked purchase" :
                                    record.positiveRefundConfirmed == true ? "Refund details" : "Refunds",
                                   systemImage: "arrow.uturn.backward") {
                                showingRefunds = true
                            }
                            .disabled(workspace.saving)
                            .accessibilityIdentifier("openRefunds")
                        }
                        Divider()
                        Button(record.isArchived ? "Unarchive receipt" : "Archive receipt", systemImage: "archivebox") { workspace.organize(record, action: .archive) }
                        Button("Storage details", systemImage: "info.circle") { walletInformation = true }
                    }
                    Divider()
                    Button("Delete receipt", systemImage: "trash", role: .destructive) { deleteTarget = workspace.selected; delete = true }
                        .accessibilityIdentifier("delete")
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("Receipt options").accessibilityIdentifier("receiptOptions")
            }
        }
    }

    private func refundsBanner(_ count: Int) -> some View {
        Button { showingRefunds = true } label: {
            Label(count == 1 ? "1 linked refund" : "\(count) linked refunds", systemImage: "arrow.uturn.backward")
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .accessibilityIdentifier("refundsBanner")
    }

    #if DEBUG
    @ToolbarContentBuilder private func debugToolbar(_ screenFlow: ReceiptWorkspace.Flow) -> some ToolbarContent {
        if SyntheticNativePreview.enabled && SyntheticNativePreview.mode == "search-import" && screenFlow == .wallet && workspace.receipts.isEmpty {
            ToolbarItem(placement: .topBarLeading) {
                Button("Import fictional image", systemImage: "doc.badge.plus") {
                    let bytes = SyntheticNativePreview.fixture(index: 0).0
                    workspace.startImport { bytes }
                }
                .labelStyle(.iconOnly)
                .accessibilityIdentifier("searchDemoImport")
            }
        }
        if ReceiptUploadFixture.enabled && screenFlow == .wallet {
            ToolbarItem(placement: .topBarLeading) {
                Button("Fictional import", systemImage: "doc.badge.plus") {
                    let bytes = SyntheticNativePreview.fixture(index: 0, forImport: true).0
                    workspace.startImport(chooseRecognition: true) { bytes }
                }.labelStyle(.iconOnly).accessibilityIdentifier("uploadFixture")
            }
        }
        if WorkflowTestInput.enabled {
            if screenFlow == .wallet {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Local test image") {
                        if let url = try? WorkflowTestInput.imageURL() { workspace.importFile(url) }
                    }.accessibilityIdentifier("debugImport")
                }
            }
            if screenFlow == .review {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Test reference") { WorkflowTestInput.applyReference(workspace) }.accessibilityIdentifier("debugReference")
                }
            }
            if screenFlow == .detail {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Test verify") { WorkflowTestInput.verify(workspace) }.accessibilityIdentifier("debugVerify")
                }
            }
        }
    }
    #endif

    private func showPurchaseOverview(_ month: String?) {
        guard workspace.flow == .wallet, !workspace.searching, !workspace.privacyCovered, !workspace.saving else { return }
        let today = ReceiptBrowsingPeriod.today()
        let currentMonth = String(format: "%04d-%02d", today.year, today.month)
        let navigation = ReceiptOverviewNavigation(month: month ?? currentMonth)
        if month == nil && !workspace.walletReceipts.isEmpty { navigation.path = [.undated] }
        purchaseOverview = navigation
        presentedPurchaseOverview = navigation
    }

    private func finishOverviewPresentation() {
        guard let id = overviewReceiptID else {
            purchaseOverview = nil
            return
        }
        if workspace.active, !workspace.privacyCovered, !workspace.saving,
           let record = workspace.orderedReceipts.first(where: { $0.id == id }) {
            workspace.open(record)
        } else {
            overviewReceiptID = nil
            purchaseOverview = nil
        }
    }

    private func openSearch() {
        focusSearchOnEntry = true
        workspace.searching = true
    }

    private func focusSearchAfterPush() {
        guard focusSearchOnEntry, workspace.active, !workspace.privacyCovered,
              workspace.searching, workspace.flow == .wallet else { return }
        focusSearchOnEntry = false
        searchFocused = true
    }

    private var searchBar: some View {
        Group {
            if ReceiptAccessibility.reduceTransparency(reduceTransparency) || ReceiptAccessibility.contrast(colorSchemeContrast) == .increased {
                searchField.background(Color(uiColor: .secondarySystemGroupedBackground), in: .capsule)
                    .overlay { Capsule().stroke(.primary.opacity(0.35), lineWidth: 1).allowsHitTesting(false) }
            } else {
                // Keep the field and clear button independently hittable under the glass.
                searchField.background {
                    Color.clear
                        .glassEffect(.regular, in: .capsule)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            TextField("Merchant, item or code", text: Binding(get: { workspace.searchQuery }, set: workspace.editSearchQuery))
                .focused($searchFocused)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityAddTraits(.isSearchField)
                .accessibilityIdentifier("receiptSearchField")
                .onSubmit { searchFocused = false }
            if !workspace.searchQuery.isEmpty {
                Button { workspace.editSearchQuery("") } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear text")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, workspace.searchQuery.isEmpty ? 14 : 3)
        .frame(minHeight: 48)
    }

    private func showQueuedPhotos(_ addition: SharedReceiptInbox.Addition) {
        sharedReceiptAddition = addition
        if cameraSession != nil { reviewAfterCamera = true }
        else { showingSharedReceipts = true }
    }

    private func finishSharedReceiptSelection() {
        sharedReceiptAddition = nil
        let selection = sharedReceiptSelection
        sharedReceiptSelection = nil
        guard workspace.active, !workspace.privacyCovered else { return }
        switch selection {
        case .review(let id): workspace.reviewSharedReceipt(id)
        case .resume: workspace.resumePendingImport()
        case .draft(let id): workspace.resumeSavedDraft(id)
        case nil: break
        }
    }

    private struct ReviewAction {
        let id: String
        let value: String
        let perform: () -> Void
    }

    private var reviewAction: ReviewAction? {
        let count = workspace.reviewInboxCount
        guard count > 0 else { return nil }
        if count > 1 {
            return ReviewAction(id: "reviewInbox", value: "\(count) receipts") {
                showingSharedReceipts = true
            }
        }
        if workspace.hasPendingImport {
            return ReviewAction(id: "resumePendingImport", value: workspace.pendingImportTitle) {
                workspace.resumePendingImport()
            }
        }
        if let id = workspace.sharedReceiptIDs.first {
            return ReviewAction(id: "reviewNextSharedReceipt", value: "1 receipt waiting") {
                workspace.reviewSharedReceipt(id)
            }
        }
        guard let id = workspace.activeSavedDrafts.first?.id else { return nil }
        return ReviewAction(id: "savedDraftShortcut", value: "1 saved draft") {
            workspace.resumeSavedDraft(id)
        }
    }

    @ViewBuilder private var walletImportActions: some View {
        let count = workspace.reviewInboxCount
        let pending = workspace.hasPendingImport
        let waiting = workspace.sharedReceiptIDs.count
        VStack(spacing: 8) {
            let wallets = workspace.walletSummaries
            if let index = wallets.firstIndex(where: { $0.scope == workspace.walletScope }) {
                Button { walletPresentation = .overview } label: {
                    WalletSwitcherLabel(paging: walletPaging, wallets: wallets, index: index,
                                        reduced: ReceiptAccessibility.reduceMotion(reduceMotion),
                                        feedbackEnabled: hapticFeedbackEnabled && scenePhase == .active && !workspace.privacyCovered)
                }
                .buttonStyle(.plain)
                .gesture(walletPaging.gesture(workspace: workspace,
                                              reduceMotion: ReceiptAccessibility.reduceMotion(reduceMotion)))
                .accessibilityLabel(wallets[index].title)
                .accessibilityValue("Wallet \(index + 1) of \(wallets.count)")
                .accessibilityHint("Shows all wallets and customization options")
                .accessibilityIdentifier("browseTitle")
                // Center the visible capsule between the pocket and import
                // action without changing the height reserved for the stack.
                .padding(.top, -29)
                .padding(.bottom, 7)
            }
            if pending, let message = workspace.importCheckpointError {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                // Equal side columns keep capture stationary as the inbox changes.
                Color.clear.frame(height: 64).overlay(alignment: .trailing) {
                    if let action = reviewAction {
                        Button(action: action.perform) {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 6) {
                                    Text("To review")
                                    reviewCount(count)
                                }
                                .fixedSize()
                                HStack(spacing: 6) {
                                    Image(systemName: "tray")
                                    reviewCount(count)
                                }
                                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                                .fixedSize()
                            }
                            .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(ReceiptSecondaryStyle())
                        .accessibilityLabel("To review")
                        .accessibilityValue(action.value)
                        .accessibilityHint(count > 1 ? "Choose an item from all wallets." : "Continue this item.")
                        .accessibilityIdentifier(action.id)
                    }
                }
                let capture = Button { openCamera(replacing: false) } label: {
                    Image(systemName: "plus").font(.title.weight(.bold))
                }
                Group {
                    if workspace.canTrySampleReceipt {
                        capture.buttonStyle(FirstCaptureStyle())
                    } else {
                        capture.buttonStyle(ReceiptSecondaryStyle(circular: true, diameter: 64))
                    }
                }
                    .accessibilityLabel("Import receipt")
                    .accessibilityHint("Opens the camera with options for Photos and Files.")
                    .accessibilityIdentifier("import")
                Color.clear.frame(height: 64).overlay(alignment: .leading) {
                    if pending || (count == 1 && waiting == 1) {
                        importTaskOptions(continuing: pending)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func reviewCount(_ count: Int) -> some View {
        Text(count, format: .number).monospacedDigit()
            .contentTransition(ReceiptAccessibility.reduceMotion(reduceMotion) ? .identity : .numericText())
    }

    @ViewBuilder private func bottomActions(for screenFlow: ReceiptWorkspace.Flow) -> some View {
        switch screenFlow {
        case .wallet:
            walletImportActions
        case .detail:
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { detailTools; editAction }
                    .fixedSize(horizontal: true, vertical: false)
                ReceiptPairedActions {
                    detailTools.labelStyle(.iconOnly)
                        .font(.system(size: 20, weight: .medium))
                        .buttonStyle(ReceiptSecondaryStyle(circular: true, diameter: 48))
                } primary: {
                    editAction
                }
            }
            .buttonStyle(ReceiptSecondaryStyle())
            .frame(maxWidth: .infinity)
        case .review:
            if editing != nil {
                HStack {
                    Spacer()
                    Button("Done") { editing = nil }.buttonStyle(ReceiptSecondaryStyle()).accessibilityIdentifier("keyboardDone")
                }
            } else { ReceiptPairedActions {
                Button { saveReview(asDraft: true) } label: {
                    Text("Save draft")
                }.buttonStyle(ReceiptSecondaryStyle())
                    .disabled(!workspace.draft.canSaveDraft || workspace.saving).accessibilityIdentifier("saveDraft")
            } primary: {
                Button { saveReview(asDraft: false) } label: {
                    Text("Finish")
                }.buttonStyle(ReceiptProminentStyle())
                    .disabled(!workspace.draft.canFinalize || workspace.saving).accessibilityIdentifier("finishSave")
            }.frame(maxWidth: .infinity) }
        case .loading, .preparingUpload, .reading, .failed: EmptyView()
        }
    }
    private var detailTools: some View {
        HStack(spacing: 12) {
            Button("Split", systemImage: "person.2") { workspace.splitVisible = true }
                .disabled(workspace.image == nil)
                .accessibilityIdentifier("splitOpen")
                .accessibilityShowsLargeContentViewer { Label("Split", systemImage: "person.2") }
            if let record = workspace.selected, let reminders = workspace.returnReminders,
               reminders[record.id] == nil, ReceiptRefundLink.isPurchase(record) {
                Button("Return", systemImage: "calendar.badge.plus") { showingReturnReminder = true }
                    .accessibilityLabel("Set return reminder")
                    .accessibilityIdentifier("detailSetReturn")
                    .accessibilityShowsLargeContentViewer { Label("Set return reminder", systemImage: "calendar.badge.plus") }
            }
        }
        .disabled(workspace.saving || workspace.selected == nil)
    }

    private var editAction: some View {
        let continuation = workspace.savedEditIsStale ? "Review unsaved changes"
            : workspace.hasSavedEdit ? "Continue editing"
            : workspace.selected.map(ReceiptCompletion.isComplete) == false ? "Continue review" : nil
        let button = Button(continuation ?? "Edit", systemImage: "pencil") {
            if workspace.savedEditIsStale { discardStaleEdit = true }
            else { workspace.edit() }
        }
        return Group {
            if continuation != nil { button.buttonStyle(ReceiptProminentStyle()) }
            else { button.buttonStyle(ReceiptSecondaryStyle()).accessibilityLabel("Edit receipt") }
        }
        .accessibilityIdentifier("edit")
        .disabled(workspace.saving || workspace.image == nil)
    }
    private func title(for screenFlow: ReceiptWorkspace.Flow) -> String {
        switch screenFlow {
        case .wallet: ""
        case .review: String(localized: "Review receipt")
        case .detail: workspace.saveConfirmationTitle ?? String(localized: "Receipt")
        case .failed: String(localized: "Import needs attention")
        case .loading, .preparingUpload, .reading: String(localized: "Import receipt")
        }
    }
    @ViewBuilder private func flow(_ screenFlow: ReceiptWorkspace.Flow, isSearchRoute: Bool) -> some View {
        switch screenFlow {
        case .wallet, .detail, .review:
            let opensOutsideCurrentWallet = workspace.walletScope != .all &&
                (workspace.selected.map { workspace.walletLayout.indexByID[$0.id] == nil } ?? false)
            let shortcutDetail = (workspace.openedFromSavedDraftShortcut || opensOutsideCurrentWallet) && screenFlow == .detail
            let hideHome = screenFlow == .review || shortcutDetail
            if isSearchRoute {
                let showingResults = screenFlow == .wallet
                ZStack {
                    VStack(spacing: 0) {
                        if workspace.hasBrowseFilters {
                            ReceiptActiveFiltersBar(workspace: workspace)
                                .disabled(selectedSearchReceipts != nil)
                        }
                        ReceiptSearchResultsView(workspace: workspace, selectedReceipts: $selectedSearchReceipts,
                                                 showReturn: { showingReturnReminder = true },
                                                 requestDelete: requestBrowseDeletion) {
                            searchFocused = false
                        }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if selectedSearchReceipts != nil {
                            receiptSelectionActions.modifier(ReceiptActionBarLayout())
                        } else {
                            searchBar.modifier(ReceiptActionBarLayout())
                        }
                    }
                    .background {
                        SearchScreenAppearance(action: focusSearchAfterPush)
                            .frame(width: 0, height: 0)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .opacity(showingResults ? 1 : 0)
                    .allowsHitTesting(showingResults)
                    .accessibilityHidden(true, isEnabled: !showingResults)
                    if screenFlow == .review { ReceiptReviewView(workspace: workspace, editing: $editing) }
                    else if screenFlow == .detail { receiptSearchDetail }
                }
            } else {
                ZStack {
                    // Disable this modifier when visible so decorative child visibility is preserved.
                    wallet.opacity(hideHome ? 0 : 1)
                        .allowsHitTesting(!hideHome)
                        .accessibilityHidden(true, isEnabled: hideHome)
                    if screenFlow == .review { ReceiptReviewView(workspace: workspace, editing: $editing) }
                    else if shortcutDetail { receiptSearchDetail }
                    else if workspace.openedFromSavedDraftShortcut && workspace.saving {
                        SlipLoading("Opening draft")
                            .padding(16).background(.regularMaterial, in: .rect(cornerRadius: 16))
                    }
                }
            }
        case .preparingUpload:
            if let record = workspace.photoDuplicatePrompt {
                duplicatePhoto(record)
            } else {
                ReceiptUploadPreview(workspace: workspace, retake: { openCamera(replacing: false) })
            }
        case .loading, .reading:
            ReceiptReadingView(openingPhoto: workspace.flow == .loading,
                               usingAI: workspace.flow == .reading && workspace.aiUploadStarted,
                               provider: workspace.aiConnection.provider,
                               savingPhoto: workspace.flow == .loading && workspace.saving) {
                if workspace.flow == .reading { workspace.stopReading() }
                else { workspace.cancelImport() }
            }
            #if DEBUG
            .dynamicTypeSize(ReceiptUploadFixture.enabled
                             && ProcessInfo.processInfo.arguments.contains("--p1201-large-reading")
                             ? .accessibility5 : typeSize)
            #endif

        case .failed: importRecovery
        }
    }

    private func duplicatePhoto(_ record: ReceiptRecord) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Label("Photo already saved", systemImage: "doc.on.doc")
                    .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                ReceiptSummary(record: record)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .modifier(ReceiptImportSurface())
                if let error = workspace.errorMessage { Text(error).foregroundStyle(.secondary) }
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            ReceiptPairedActions {
                Button("Import another copy", action: workspace.continueDuplicatePhoto)
                    .buttonStyle(ReceiptSecondaryStyle()).accessibilityIdentifier("continueDuplicatePhoto")
            } primary: {
                Button("Open saved receipt") { workspace.openSavedDuplicate(record) }
                    .buttonStyle(ReceiptProminentStyle()).accessibilityIdentifier("openSavedDuplicate")
            }
            .disabled(workspace.saving)
            .modifier(ReceiptActionBarLayout())
        }
    }

    private var retryUploadFirst: Bool {
        guard workspace.aiUploadStarted, workspace.aiConnection.canUseAI else { return false }
        switch workspace.lastAIReadFailure {
        case .timedOut, .invalidResponse: return true
        default: return false
        }
    }

    private var importRecoveryTitle: String {
        guard workspace.image != nil else { return String(localized: "Couldn’t open the photo") }
        if workspace.image?.pdfBytes != nil { return String(localized: "Continue with your PDF") }
        guard workspace.aiUploadStarted else { return String(localized: "Continue with your photo") }
        switch workspace.lastAIReadFailure {
        case .timedOut: return String(localized: "AI reading timed out")
        case .offline: return String(localized: "You’re offline")
        case .rateOrQuotaLimit: return String(localized: "\(workspace.aiConnection.provider.name) usage limit reached")
        case .billingRequired, .accessDenied, .modelUnavailable, .invalidKey, .secureStorage:
            return String(localized: "Check the AI connection")
        case .serviceUnavailable, .invalidResponse: return String(localized: "AI couldn’t read this receipt")
        case nil: return String(localized: "Continue with your photo")
        }
    }

    private var importRecovery: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: workspace.image == nil ? "photo" : "doc.viewfinder")
                        .font(.title2).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .background(.primary.opacity(0.07), in: .rect(cornerRadius: 12))
                        .accessibilityHidden(true)
                    Text(importRecoveryTitle).font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    if let message = workspace.errorMessage { Text(message).font(.subheadline).foregroundStyle(.secondary) }
                    if workspace.image != nil && workspace.aiUploadStarted {
                        Text(retryUploadFirst
                             ? "Your photo and covers are still here. Review the image again before retrying."
                             : "Your photo is still here. You can read it on this iPhone.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .modifier(ReceiptImportSurface())
                if workspace.image != nil {
                    VStack(alignment: .leading, spacing: 16) {
                        if workspace.aiUploadStarted {
                            if let usage = workspace.aiConnection.provider.usageURL,
                               workspace.lastAIReadFailure == .rateOrQuotaLimit || workspace.lastAIReadFailure == .billingRequired {
                                ReceiptExternalLink(title: "Check \(workspace.aiConnection.provider.name) usage", destination: usage)
                            }
                            if retryUploadFirst {
                                Button("Read on device instead", systemImage: "iphone", action: workspace.readImage)
                                    .accessibilityIdentifier("recoverLocal")
                            } else if workspace.aiConnection.canUseAI {
                                retryImportButton
                            }
                            Button("AI settings", systemImage: "gear") { recoveryAISettings = true }
                                .accessibilityIdentifier("recoverAISettings")
                            Button("Enter manually", systemImage: "pencil", action: workspace.manualReview)
                                .accessibilityIdentifier("manual")
                        } else if workspace.image?.pdfBytes != nil {
                            Button("Retry on-device reading", systemImage: "arrow.clockwise", action: workspace.readImage)
                                .accessibilityIdentifier("recoverLocal")
                        } else {
                            Button("Reading options", systemImage: "doc.viewfinder", action: workspace.chooseRecognition)
                                .accessibilityIdentifier("recoverPreview")
                        }
                        chooseAnotherImage
                    }
                    .font(.body)
                    .buttonStyle(.borderless)
                }
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollClipDisabled().scrollEdgeEffectStyle(.soft, for: .vertical)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            Group {
                if workspace.image == nil {
                    chooseAnotherImage
                } else if retryUploadFirst {
                    retryImportButton
                } else if workspace.aiUploadStarted {
                    Button("Read on device", systemImage: "iphone", action: workspace.readImage)
                        .accessibilityIdentifier("recoverLocal")
                } else {
                    Button("Enter manually", systemImage: "pencil", action: workspace.manualReview)
                        .accessibilityIdentifier("manual")
                }
            }
            .buttonStyle(ReceiptProminentStyle())
            .modifier(ReceiptActionBarLayout())
        }
    }

    private var retryImportButton: some View {
        Button("Review and retry upload", systemImage: "eye", action: workspace.chooseRecognition)
            .accessibilityIdentifier("recoverPreview")
    }

    private var chooseAnotherImage: some View {
        Button("Choose another file", systemImage: "doc") { importChoices = true }
            .confirmationDialog("Import receipts", isPresented: $importChoices, titleVisibility: .visible) {
                photoSources(replacing: false)
            }
    }

    @ViewBuilder private func importTaskOptions(continuing: Bool) -> some View {
        if !continuing {
            Button { showingSharedReceipts = true } label: {
                Image(systemName: "tray").frame(width: 44, height: 44)
            }
            .buttonStyle(ReceiptSecondaryStyle(circular: true))
            .accessibilityLabel("View waiting receipts")
            .accessibilityIdentifier("openSharedReceiptInbox")
        } else {
            Menu {
                Button("Add photos to queue", systemImage: "photo.on.rectangle") { photoPickerMode = .queue }
                    .disabled(availableQueueSlots <= 0)
                    .accessibilityIdentifier("pickPhotosForReview")
                Button("Add files to queue", systemImage: "folder") { openFiles(.queue) }
                    .disabled(availableQueueSlots <= 0)
                    .accessibilityIdentifier("pickFilesForReview")
                Menu("Choose another photo", systemImage: "photo") {
                    photoSources(replacing: true)
                }
                Button("Discard import", systemImage: "trash", role: .destructive) { discardPending = true }
                    .accessibilityIdentifier("discardPendingImport")
            } label: {
                let icon = Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                if ReceiptAccessibility.reduceTransparency(reduceTransparency) || ReceiptAccessibility.contrast(colorSchemeContrast) == .increased {
                    icon.background(Color(uiColor: .secondarySystemGroupedBackground), in: .circle)
                        .overlay { Circle().stroke(.primary.opacity(0.35), lineWidth: 1).allowsHitTesting(false) }
                } else {
                    icon.glassEffect(.regular.interactive(), in: .circle)
                }
            }
            .accessibilityLabel("Unfinished import options")
            .accessibilityIdentifier("pendingImportOptions")
        }
    }

    private var receiptSearchDetail: some View {
        ReceiptSearchDetailView(workspace: workspace,
                                editNote: { showingReceiptNote = true },
                                editTags: { showingReceiptTags = true })
    }

    @ViewBuilder private var wallet: some View {
        if overviewReceiptID != nil && workspace.flow != .wallet {
            receiptSearchDetail
        } else {
            walletPage
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    // The draft editor covers this wallet. Retain its inset so the stack
                    // does not reflow when returning from an edit.
                    if workspace.flow == .wallet || workspace.searching || workspace.openedFromSavedDraftShortcut {
                        bottomActions(for: .wallet).modifier(ReceiptActionBarLayout())
                    }
                }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
    }

    private var walletPage: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let pages = workspace.walletPages
            let center = pages.firstIndex { $0.scope == workspace.walletScope } ?? 0
            ZStack {
                ForEach(Array(pages.enumerated()), id: \.element.scope) { index, page in
                    let current = index == center
                    ReceiptWalletScene(workspace: workspace, hapticFeedbackEnabled: hapticFeedbackEnabled,
                                       openOverview: showPurchaseOverview, openShoppingList: { showingShoppingList = true },
                                       editNote: { showingReceiptNote = true },
                                       editTags: { showingReceiptTags = true }, requestDelete: requestBrowseDeletion,
                                       page: page, paging: walletPaging, adjacent: workspace.adjacentPapers[page.scope],
                                       directLaunch: returnReminderRoute.pending != nil || captureRequest != nil || cameraSession != nil)
                        .environment(\.receiptWalletColor, page.color)
                        .environment(\.receiptPaperAppearance, page.paperAppearance)
                        .allowsHitTesting(current)
                        .modifier(WalletPageVisibility(paging: walletPaging, current: current))
                        .accessibilityHidden(true, isEnabled: !current)
                        .offset(x: CGFloat(index - center) * width)
                }
            }
            .modifier(WalletTrackOffset(paging: walletPaging))
            .frame(width: geometry.size.width, height: geometry.size.height)
            // During travel neither pocket covers the whole touch area.
            // Keep this second pan surface stationary, including across a rebase.
            .overlay(alignment: .bottom) {
                if walletPaging.settling || walletPaging.tracking {
                    Color.clear.frame(height: walletPaging.pocketHeight)
                        .contentShape(.rect)
                        .gesture(walletPaging.gesture(workspace: workspace,
                                                       reduceMotion: ReceiptAccessibility.reduceMotion(reduceMotion)))
                        .padding(.bottom, 20)
                        .accessibilityHidden(true)
                }
            }
            .onDisappear { walletPaging.reset() }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                walletPaging.reset()
                walletPaging.width = max(1, $0)
            }
        }
    }

    private func requestBrowseDeletion(_ record: ReceiptRecord) {
        deleteTarget = record
        delete = true
    }

    @ViewBuilder private var debugControls: some View {
        #if DEBUG
        WorkflowTestControls(workspace: workspace)
        #endif
    }
}

/// Illustration only: no fake receipt data or competing action.
struct WalletInformationView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    SlipSettingsRow(title: "Private by default", symbol: "lock",
                                    detail: "Read receipts on your device or choose AI. Only the image you preview and approve is sent for AI reading.")
                    SlipSettingsRow(title: "Storage", symbol: "internaldrive",
                                    detail: "Receipts stay on this device. Backups are manual. Go to Settings → Encrypted backups to save a copy.")
                }
                Section("Receipt gestures") {
                    LabeledContent("Swipe left", value: "Delete")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("walletSwipeLeftInfo")
                    LabeledContent("Swipe right", value: "Archive")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("walletSwipeRightInfo")
                }
                Section {
                    SlipSettingsRow(title: "Unfinished work", symbol: "doc.text",
                                    detail: "Tap To review to continue an import or edit a saved draft from any wallet.")
                }
                #if DEBUG
                if !SyntheticNativePreview.enabled {
                    Section("Development") { NavigationLink("Synthetic diagnostics") { DiagnosticsView() } }
                }
                #endif
            }.labeledContentStyle(ReceiptAdaptiveLabeledContentStyle(alignment: .center))
                .navigationTitle("Your local wallet").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct ReceiptSummary: View {
    let record: ReceiptRecord
    var showsReviewStatus = true
    var displayedTotal: ReceiptMoney? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    private var total: String {
        (displayedTotal ?? record.current.fields.total)
            .map { "\($0.currency.code) \(ExactInput.format($0.minorUnits, scale: $0.currency.minorUnitScale))" } ?? "Total missing"
    }
    private var merchant: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(record.current.fields.merchant ?? "Merchant missing").font(.headline).fixedSize(horizontal: false, vertical: true)
            Text(PurchasePresentation.date(record.current.fields.purchaseDate)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if typeSize.isAccessibilitySize {
                merchant
                Text(total).font(.headline.monospacedDigit())
            } else {
                PurchaseAmountColumns {
                    merchant
                    Text(total).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.55)
                }
            }
            if record.isStarred { Label("Starred", systemImage: "star.fill").font(.caption) }
            if showsReviewStatus && !ReceiptCompletion.isComplete(record) {
                Label("Needs review", systemImage: "exclamationmark.circle").font(.caption.weight(.medium))
            }
        }.foregroundStyle(.primary).accessibilityElement(children: .combine)
    }
}

private struct WalletFeedbackBar: View {
    @Bindable var workspace: ReceiptWorkspace
    let feedback: ReceiptWorkspace.WalletFeedback
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text(feedback.message).font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            if let action = feedback.action {
                Button {
                    Task { await workspace.respondToWalletFeedback(feedback) }
                } label: {
                    Group {
                        if case .show = action { Text("View") } else { Text("Undo") }
                    }
                    .font(.body.bold()).frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("walletFeedbackAction")
            }
            Button { workspace.walletFeedback = nil } label: {
                Image(systemName: "xmark").font(.footnote.bold()).frame(width: 44, height: 44)
            }.accessibilityLabel("Dismiss")
        }
        .padding(.leading, 16).padding(.trailing, 4)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
        .shadow(color: .black.opacity(0.14), radius: 8, y: 2)
        .task(id: voiceOver) {
            if voiceOver { AccessibilityNotification.Announcement(feedback.message).post(); return }
            do { try await Task.sleep(for: .seconds(size.isAccessibilitySize ? 10 : 5)) } catch { return }
            if workspace.walletFeedback?.id == feedback.id { workspace.walletFeedback = nil }
        }
    }
}
