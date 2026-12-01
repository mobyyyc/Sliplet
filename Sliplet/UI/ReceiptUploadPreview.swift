import SwiftUI

/// One import session; only an explicit confirmed action can send the flattened payload.
struct ReceiptUploadPreview: View {
    @Bindable var workspace: ReceiptWorkspace
    var retake: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var drawing = false
    private var cropEditing: Bool {
        get { workspace.importCropping }
        nonmutating set { workspace.importCropping = newValue }
    }
    @State private var crop: [CGRect] = [CGRect(x: 0, y: 0, width: 1, height: 1)]
    @State private var cropSelection: Int? = 0
    private var redactions: [CGRect] {
        get { workspace.importCovers }
        nonmutating set { workspace.importCovers = newValue }
    }
    @State private var coverUndo: [[CGRect]] = []
    @State private var selection: Int?
    @State private var photo: UIImage?
    @State private var prepared: ReceiptImage?
    @State private var preparedPhoto: UIImage?
    @State private var upload: ReceiptUploadImage?
    @State private var preview: UIImage?
    @State private var acknowledged = false
    @State private var preparing = false
    @State private var failure: String?
    @State private var settings = false
    @State private var expandedPreview = false
    private var forward: Bool { workspace.importForward }
    @State private var task: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var initialized = false
    private var step: ReceiptImportStep { workspace.importStep }
    private var title: String {
        switch step {
        case .photo: cropEditing ? "Crop photo" : "Check photo"
        case .privacy: "Hide sensitive details"
        case .upload: "Confirm upload"
        }
    }

    var body: some View {
        GeometryReader { window in
            let sideBySide = window.size.width >= 560 && window.size.width > window.size.height && !typeSize.isAccessibilitySize
            importPage(sideBySide: sideBySide)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.3), value: step)
        .onChange(of: step) { old, new in
            acknowledged = false; drawing = false; failure = nil
            if new.rawValue < old.rawValue {
                clearUploadReview()
                cancelPreparation()
                if prepared == nil { loadPhoto() }
            }
        }
        .onChange(of: workspace.importAdjustment) { _, _ in
            clearUploadReview()
            workspace.checkpointImport()
        }
        .onChange(of: cropEditing) { _, editing in
            if !editing { crop = [workspace.importAdjustment.crop] }
        }
        .onChange(of: redactions) { _, _ in clearUploadReview() }
        .onChange(of: workspace.aiConnection.preferences.credentialID) { _, _ in acknowledged = false }
        .onChange(of: workspace.aiConnection.preferences.model) { _, _ in acknowledged = false }
        .onChange(of: workspace.aiConnection.canUseAI) { _, _ in acknowledged = false }
        .onChange(of: workspace.privacyCovered) { _, covered in
            if covered { acknowledged = false; cancelPreparation() }
        }
        .task {
            guard !initialized else { return }; initialized = true
            crop = [workspace.importAdjustment.crop]
            loadPhoto()
        }
        .onDisappear { acknowledged = false; cancelPreparation() }
        .sheet(isPresented: $settings) {
            NavigationStack {
                ReceiptAISettingsView(connection: workspace.aiConnection, privacyCovered: workspace.privacyCovered)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { settings = false } } }
            }
        }
        .sheet(isPresented: $expandedPreview) {
            NavigationStack {
                if let preview, !workspace.privacyCovered {
                    ReceiptImportCanvas(image: preview, regions: .constant([]), selected: .constant(nil))
                        .padding().navigationTitle("Image to upload").navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { expandedPreview = false } } }
                }
            }
        }
    }

    private func importPage(sideBySide: Bool) -> some View {
        let inlinePhotoControls = step == .photo && sideBySide
        return GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch step {
                    case .photo: photoStep(height: geometry.size.height - 24, sideBySide: inlinePhotoControls)
                    case .privacy: privacyStep(height: geometry.size.height - 24)
                    case .upload: confirmationStep
                    }
                    if let failure { Label(failure, systemImage: "exclamationmark.circle").font(.callout) }
                    if let message = workspace.errorMessage { Text(message).font(.callout) }
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .accessibilityIdentifier("importStepContent")
            .id(step)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
        }
        .safeAreaBar(edge: .top, spacing: 0) { header }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if !inlinePhotoControls {
                VStack(spacing: 12) {
                    if step == .photo { photoControls }
                    if step == .privacy { coverControls }
                    if preparing { ProgressView("Preparing photo").font(.caption) }
                    stepActions
                }.modifier(ReceiptActionBarLayout())
            }
        }
    }

    @ViewBuilder private var stepActions: some View {
        switch step {
        case .photo:
            if cropEditing {
                Button("Apply crop", action: applyCrop)
                    .buttonStyle(ReceiptProminentStyle()).accessibilityIdentifier("applyImportCrop")
                    .disabled(preparing || photo == nil)
            } else if workspace.aiConnection.canUseAI {
                ReceiptPairedActions {
                    Button("Read with AI", systemImage: "sparkles", action: startAI)
                        .buttonStyle(ReceiptSecondaryStyle()).accessibilityIdentifier("previewAI")
                        .accessibilityHint("Opens privacy tools before upload")
                } primary: {
                    localReadingAction
                }
                .disabled(preparing || prepared == nil)
            } else {
                localReadingAction.disabled(preparing || prepared == nil)
            }
        case .privacy:
            Button(action: prepareUpload) { Text("Review upload").frame(maxWidth: .infinity) }
                .buttonStyle(ReceiptProminentStyle()).accessibilityIdentifier("reviewUpload")
                .disabled(preparing || prepared == nil)
        case .upload:
            Button(action: sendReviewedUpload) { Text("Upload and read").frame(maxWidth: .infinity) }
                .buttonStyle(ReceiptProminentStyle()).accessibilityIdentifier("sendReceiptAI")
                .disabled(!canSendUpload)
        }
    }

    private var localReadingAction: some View {
        Button("Read on device", action: workspace.readImage)
            .buttonStyle(ReceiptProminentStyle()).accessibilityIdentifier("readLocal")
            .accessibilityHint("Reads offline on this iPhone")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            if step != .photo {
                let current = step == .privacy ? 1 : 2
                HStack(alignment: .top, spacing: 6) {
                    ForEach(Array(["Photo", "Privacy", "Upload"].enumerated()), id: \.offset) { index, label in
                        VStack(spacing: 7) {
                            Capsule().fill(index <= current ? Color.primary : Color.primary.opacity(0.12)).frame(height: 4)
                            if !typeSize.isAccessibilitySize {
                                Text(label)
                                    .font(.caption.weight(index == current ? .semibold : .regular))
                                    .foregroundStyle(index <= current ? Color.primary : Color.secondary)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(current + 1) of 3")
                if typeSize.isAccessibilitySize {
                    Text("Photo · Privacy · Upload")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(title).font(typeSize.isAccessibilitySize ? .headline : .title2.bold()).accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 10)
    }

    @ViewBuilder private func photoStep(height: CGFloat, sideBySide: Bool) -> some View {
        if sideBySide {
            HStack(alignment: .top, spacing: 20) {
                photoCanvas.frame(maxWidth: .infinity).frame(height: max(132, height))
                VStack(spacing: 8) {
                    photoControls
                    photoGuidance(compact: true)
                    retakeAction
                    if preparing { ProgressView("Preparing photo").font(.caption) }
                    stepActions
                }.frame(width: 264)
            }
        } else {
            ReceiptImportPageLayout(availableHeight: height) {
                photoCanvas
                photoGuidance(compact: false)
                retakeAction
            }
        }
    }

    @ViewBuilder private var photoCanvas: some View {
        if let photo {
            if cropEditing {
                ReceiptImportCanvas(image: photo, cropMode: true, regions: $crop, selected: $cropSelection)
                    .accessibilityIdentifier("photoAdjustmentCanvas")
            } else {
                ReceiptImportCanvas(image: preparedPhoto ?? photo, regions: .constant([]), selected: .constant(nil))
                    .accessibilityIdentifier("photoCheckCanvas")
            }
        } else { ProgressView("Opening photo") }
    }

    private func photoGuidance(compact: Bool) -> some View {
        let tip = cropEditing
            ? "Drag the white corners. Keep the merchant, items and totals inside. Pinch to zoom."
            : "Check that the receipt is sharp, upright and complete. Your original stays unchanged."
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                guidance("Photo tips", text: compact && !cropEditing ? "Keep the receipt sharp and upright." : tip)
                if compact && !cropEditing {
                    Button("AI settings", systemImage: "gearshape") { settings = true }
                        .labelStyle(.iconOnly).buttonStyle(ReceiptSecondaryStyle(circular: true))
                        .accessibilityIdentifier("importAISettings")
                }
            }
            if !compact && !cropEditing {
                HStack(alignment: .center, spacing: 8) {
                    if workspace.aiConnection.canUseAI {
                        Text("With AI, review the image before upload.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button(workspace.aiConnection.canUseAI ? "AI settings" : workspace.aiConnection.settingsActionTitle) {
                        settings = true
                    }
                    .font(.footnote.weight(.medium))
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("importAISettings")
                }
            }
        }
    }

    @ViewBuilder private var retakeAction: some View {
        if workspace.importFromCamera && !cropEditing {
            Button("Retake photo", systemImage: "camera", action: retake)
                .buttonStyle(ReceiptSecondaryStyle()).frame(maxWidth: .infinity).accessibilityIdentifier("cameraRetake")
        }
    }
    private var photoControls: some View {
        HStack(spacing: 10) {
                tool(cropEditing ? "Cancel" : "Crop", icon: cropEditing ? "xmark" : "crop") {
                    if cropEditing { crop = [workspace.importAdjustment.crop] }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { cropEditing.toggle() }
                }.accessibilityIdentifier("cropImportPhoto").accessibilityLabel(cropEditing ? "Cancel crop" : "Crop")
                tool("Rotate", icon: "rotate.right") {
                    workspace.importAdjustment.turns = (workspace.importAdjustment.turns + 1) % 4
                    crop = [CGRect(x: 0, y: 0, width: 1, height: 1)]; workspace.importAdjustment.crop = crop[0]
                    redactions = []; coverUndo = []; preparedPhoto = nil; loadPhoto()
                }.accessibilityIdentifier("rotateImportPhoto")
                tool("Reset", icon: "arrow.counterclockwise") {
                    workspace.importAdjustment = ReceiptPhotoAdjustment(); crop = [workspace.importAdjustment.crop]
                    redactions = []; coverUndo = []; preparedPhoto = nil; loadPhoto()
                }.accessibilityIdentifier("resetImportPhoto")
            }.disabled(preparing)
    }
    private func tool(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(height: 22)
                if !typeSize.isAccessibilitySize { Text(title).font(.caption.weight(.medium)).lineLimit(1) }
            }.frame(maxWidth: .infinity, minHeight: 42)
        }.buttonStyle(ReceiptSecondaryStyle()).accessibilityLabel(title)
    }
    private func guidance(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func privacyStep(height: CGFloat) -> some View {
        ReceiptImportPageLayout(availableHeight: height) {
            Group {
                if let preparedPhoto {
                    ReceiptImportCanvas(image: preparedPhoto, drawing: drawing, onEditBegan: rememberCovers, regions: Binding(get: { redactions }, set: { redactions = $0 }), selected: $selection)
                } else { ProgressView("Preparing photo") }
            }
            guidance(drawing ? "Draw to hide" : "Privacy tips", text: drawing
                ? "Drag over sensitive details. Use two fingers to move the photo. Keep items and prices visible."
                : "Cover personal or payment details. Tap a cover to move or resize it. Pinch to zoom.")
        }
    }
    private var coverControls: some View {
        HStack(spacing: 10) {
                tool(drawing ? "Done" : "Cover", icon: drawing ? "checkmark" : "rectangle.dashed") {
                    drawing.toggle(); selection = nil
                }.accessibilityLabel(drawing ? "Done drawing" : "Add cover").accessibilityIdentifier("drawCovers")
                tool("Undo", icon: "arrow.uturn.backward") {
                    if let previous = coverUndo.popLast() { redactions = previous }; selection = nil
                }.disabled(coverUndo.isEmpty)
                tool("Delete", icon: "trash") {
                    if let selection, redactions.indices.contains(selection) { rememberCovers(); redactions.remove(at: selection) }
                    selection = nil
                }.disabled(selection == nil).accessibilityLabel("Delete selected cover")
            }
    }
    private var confirmationStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let preview {
                Button { expandedPreview = true } label: {
                    HStack(spacing: 14) {
                        Image(uiImage: preview).resizable().scaledToFit().frame(width: 48, height: 60)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Final image").font(.headline)
                            Text("Tap to inspect").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(); Image(systemName: "arrow.up.left.and.arrow.down.right")
                    }.padding(14).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                }.buttonStyle(.plain).accessibilityIdentifier("finalUploadPreview")
            }
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Google · Gemini", systemImage: "sparkles").font(.headline)
                    Text(workspace.aiConnection.preferences.model.title).font(.caption).foregroundStyle(.secondary)
                }
                Text("Uses your API allowance. Free-tier uploads may be reviewed by people and used to improve Google’s products.")
                    .font(.subheadline)
                Text("Only this image and reading instructions are sent. Your original stays here; metadata and other receipts aren’t sent. Covers can’t guarantee anonymity.")
                    .font(.footnote).foregroundStyle(.secondary)
                Link("Google data-use terms", destination: URL(string: "https://ai.google.dev/gemini-api/terms")!)
                    .font(.footnote)
            }
            Toggle(isOn: $acknowledged) { Text("Allow this upload to Google").font(.subheadline).fixedSize(horizontal: false, vertical: true) }
                .tint(.green).accessibilityIdentifier("uploadConsent")
            Button("Edit hidden areas") { workspace.navigateImport(to: .privacy) }
                .buttonStyle(ReceiptSecondaryStyle()).frame(maxWidth: .infinity)
            if !workspace.aiConnection.canUseAI {
                Button(workspace.aiConnection.settingsActionTitle) { settings = true }
                    .buttonStyle(ReceiptSecondaryStyle())
                    .accessibilityIdentifier("importAISettings")
            }
        }
    }
    private var canSendUpload: Bool {
        acknowledged && upload != nil && preview != nil && !preparing && workspace.aiConnection.canUseAI
    }

    private func clearUploadReview() {
        acknowledged = false; upload = nil; preview = nil
    }

    private func rememberCovers() {
        coverUndo.append(redactions)
        if coverUndo.count > 30 { coverUndo.removeFirst() }
    }

    private func cancelPreparation() { task?.cancel(); task = nil; generation = UUID(); preparing = false }
    private func loadPhoto() {
        guard let original = workspace.image else { return }
        let started = ReceiptImportTiming.begin()
        cancelPreparation()
        if let cameraPreview = workspace.takeCameraImportPreview() {
            photo = cameraPreview; prepared = original; preparedPhoto = cameraPreview
            ReceiptImportTiming.end(.photoPrepare, since: started)
            return
        }
        preparing = true; prepared = nil; preparedPhoto = nil
        let adjustment = workspace.importAdjustment
        let token = generation
        task = Task {
            do {
                let work = Task.detached(priority: .userInitiated) {
                    let rotated = try ReceiptPhotoAdjustment(turns: adjustment.turns).prepare(original)
                    let display = try ReceiptPhotoAdjustment.displayImage(rotated)
                    guard adjustment.crop != CGRect(x: 0, y: 0, width: 1, height: 1) else {
                        return (display, rotated, display)
                    }
                    let prepared = try adjustment.prepare(original)
                    return (display, prepared, try ReceiptPhotoAdjustment.displayImage(prepared))
                }
                let result = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled, generation == token, !workspace.privacyCovered else { return }
                photo = result.0; prepared = result.1; preparedPhoto = result.2; preparing = false
                ReceiptImportTiming.end(.photoPrepare, since: started)
            } catch { if !Task.isCancelled && generation == token { preparing = false; failure = "Couldn’t prepare this photo. Try resetting it." } }
        }
    }
    private func prepareCrop() {
        guard let original = workspace.image else { return }
        cancelPreparation(); preparing = true; prepared = nil; preparedPhoto = nil
        let adjustment = workspace.importAdjustment, token = generation
        task = Task {
            do {
                let work = Task.detached(priority: .userInitiated) {
                    let result = try adjustment.prepare(original)
                    return (result, try ReceiptPhotoAdjustment.displayImage(result))
                }
                let result = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled, generation == token, !workspace.privacyCovered else { return }
                prepared = result.0; preparedPhoto = result.1; preparing = false
            } catch { if !Task.isCancelled && generation == token { preparing = false; failure = "Couldn’t prepare this photo. Try resetting it." } }
        }
    }
    private func applyCrop() {
        guard !preparing, photo != nil, let value = crop.first else { return }
        if value != workspace.importAdjustment.crop {
            redactions = []; coverUndo = []; workspace.importAdjustment.crop = value
        }
        cropEditing = false
        workspace.checkpointImport()
        prepareCrop()
    }

    private func startAI() {
        guard !preparing, prepared != nil, workspace.aiConnection.canUseAI else { return }
        workspace.navigateImport(to: .privacy)
    }

    private func prepareUpload() {
        guard !preparing, let prepared else { return }
        let started = ReceiptImportTiming.begin()
        cancelPreparation(); preparing = true
        let covers = redactions, token = generation
        task = Task {
            do {
                let work = Task.detached(priority: .userInitiated) {
                    try ReceiptUploadImage.prepare(prepared, redactions: covers)
                }
                let result = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled, generation == token, !workspace.privacyCovered else { return }
                guard redactions == covers else { preparing = false; return }
                guard let preview = UIImage(data: result.bytes) else { throw ImportFailure.unsupportedImage }
                upload = result; self.preview = preview; preparing = false
                workspace.navigateImport(to: .upload)
                ReceiptImportTiming.end(.uploadPrepare, since: started)
            } catch {
                if !Task.isCancelled && generation == token {
                    preparing = false
                    failure = "Couldn’t prepare the upload. Try again."
                }
            }
        }
    }

    private func sendReviewedUpload() {
        guard canSendUpload, let upload else { return }
        workspace.sendToAI(upload, covers: .init(drawn: redactions))
    }

}


/// The image receives the space left after measuring tools and guidance. At large
/// accessibility sizes, the page can grow naturally and the outer scroll view takes over.
private struct ReceiptImportPageLayout: Layout {
    let availableHeight: CGFloat
    let spacing: CGFloat = 12
    func metrics(width: CGFloat, subviews: Subviews) -> (CGFloat, [CGFloat]) {
        let fixed = subviews.dropFirst().map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let remainder = fixed.reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1))
        let imageHeight = max(120, availableHeight - remainder)
        return (imageHeight + remainder, [imageHeight] + fixed)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 350
        return CGSize(width: width, height: metrics(width: width, subviews: subviews).0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = metrics(width: bounds.width, subviews: subviews).1
        var y = bounds.minY
        for (index, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                       proposal: ProposedViewSize(width: bounds.width, height: heights[index]))
            y += heights[index] + spacing
        }
    }
}
