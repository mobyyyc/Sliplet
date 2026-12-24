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
    @State private var preferCloud = false
    @State private var expandedPreview = false
    private var forward: Bool { workspace.importForward }
    @State private var task: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var initialized = false
    private var step: ReceiptImportStep { workspace.importStep }
    private var stepAnimation: Animation {
        ReceiptAccessibility.reduceMotion(reduceMotion) ? .easeOut(duration: 0.12) : .smooth(duration: 0.26)
    }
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
                .disabled(workspace.saving)
        }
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
        .onChange(of: workspace.aiConnection.defaultProvider) { _, source in
            preferCloud = source != nil
            acknowledged = false
        }
        .onChange(of: workspace.aiConnection.activeModel) { _, _ in acknowledged = false }
        .onChange(of: workspace.aiConnection.canUseAI) { _, _ in acknowledged = false }
        .onChange(of: workspace.privacyCovered) { _, covered in
            if covered { acknowledged = false; cancelPreparation() }
        }
        .task {
            guard !initialized else { return }; initialized = true
            workspace.aiConnection.beginPhoto()
            preferCloud = workspace.aiConnection.defaultProvider != nil
            crop = [workspace.importAdjustment.crop]
            loadPhoto()
        }
        .onDisappear { acknowledged = false; cancelPreparation() }
        .sheet(isPresented: $settings, onDismiss: {
            if step == .photo && workspace.aiConnection.defaultProvider != nil {
                workspace.aiConnection.beginPhoto()
            }
        }) {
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
            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch step {
                        case .photo: photoStep(height: geometry.size.height - 24, sideBySide: inlinePhotoControls)
                        case .privacy: privacyStep(height: geometry.size.height - 24)
                        case .upload: confirmationStep(sideBySide: sideBySide)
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
                .transition(ReceiptAccessibility.reduceMotion(reduceMotion) ? .opacity : .asymmetric(
                    insertion: .offset(x: forward ? 28 : -28).combined(with: .opacity),
                    removal: .offset(x: forward ? -28 : 28).combined(with: .opacity)))
            }
            .animation(stepAnimation, value: step)
        }
        .safeAreaBar(edge: .top, spacing: 0) {
            Text(title)
                .font(typeSize.isAccessibilitySize ? .headline : .title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .contentTransition(.opacity)
                .animation(stepAnimation, value: title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 5).padding(.bottom, 8)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if !inlinePhotoControls {
                VStack(spacing: 9) {
                    if step == .photo { photoControls }
                    else if step == .privacy { coverControls }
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
            } else {
                VStack(spacing: 8) {
                    if workspace.aiConnection.canUseAI && preferCloud {
                        localReadingAction.buttonStyle(ReceiptSecondaryStyle())
                        cloudReadingAction.buttonStyle(ReceiptProminentStyle())
                    } else {
                        if workspace.aiConnection.canUseAI {
                            cloudReadingAction.buttonStyle(ReceiptSecondaryStyle())
                        }
                        localReadingAction.buttonStyle(ReceiptProminentStyle())
                    }
                }
                .disabled(preparing || prepared == nil)
            }
        case .privacy:
            Button(action: prepareUpload) { Label("Review upload", systemImage: "eye").frame(maxWidth: .infinity) }
                .buttonStyle(ReceiptProminentStyle()).accessibilityIdentifier("reviewUpload")
                .disabled(preparing || prepared == nil)
        case .upload:
            Button(action: sendReviewedUpload) { Label("Upload and read", systemImage: "arrow.up.circle").frame(maxWidth: .infinity) }
                .buttonStyle(ReceiptProminentStyle()).accessibilityIdentifier("sendReceiptAI")
                .disabled(!canSendUpload)
        }
    }

    private var cloudReadingAction: some View {
        Button(action: startAI) {
            Label("Read with \(workspace.aiConnection.provider.title)", systemImage: "sparkles")
                .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("previewAI")
        .accessibilityHint("Opens privacy tools before upload")
    }

    private var photoReaderMenu: some View {
        let connection = workspace.aiConnection
        return Menu {
            Button("On device", systemImage: "iphone") {
                workspace.aiConnection.beginPhoto()
                preferCloud = false
            }
            ForEach(ReceiptCloudProvider.allCases, id: \.self) { source in
                let choices = connection.readyModels(source)
                if !choices.isEmpty {
                    Section(source.title) {
                        ForEach(choices) { model in
                            Button(model == .custom ? "Saved custom model" : model.title) {
                                acknowledged = false
                                connection.chooseForPhoto(model)
                                preferCloud = connection.canUseAI
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(preferCloud && connection.canUseAI ? connection.modelTitle : "On device")
                    .lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(.footnote.weight(.medium)).frame(minHeight: 44)
        }
        .accessibilityLabel("Reader for this photo")
        .accessibilityIdentifier("photoReaderMenu")
    }

    private var localReadingAction: some View {
        Button(action: workspace.readImage) {
            Label("Read on device", systemImage: "iphone").frame(maxWidth: .infinity)
        }
            .accessibilityIdentifier("readLocal")
            .accessibilityHint("Reads offline on this iPhone")
    }

    @ViewBuilder private func photoStep(height: CGFloat, sideBySide: Bool) -> some View {
        if sideBySide {
            HStack(alignment: .center, spacing: 20) {
                photoCanvas.frame(maxWidth: .infinity).frame(height: max(154, height))
                VStack(spacing: 12) {
                    photoGuidance(compact: true)
                    photoControls
                    stepActions
                }.frame(width: 264)
            }
        } else {
            ReceiptImportPageLayout(availableHeight: height) {
                photoCanvas
                photoGuidance(compact: false)
            }
        }
    }

    @ViewBuilder private var photoCanvas: some View {
        ZStack {
            if let photo {
                if cropEditing {
                    ReceiptImportCanvas(image: photo, cropMode: true, regions: $crop, selected: $cropSelection)
                        .accessibilityIdentifier("photoAdjustmentCanvas")
                } else {
                    ReceiptImportCanvas(image: preparedPhoto ?? photo, regions: .constant([]), selected: .constant(nil))
                        .accessibilityIdentifier("photoCheckCanvas")
                }
            }
            if preparing || (photo == nil && failure == nil) {
                ProgressView(photo == nil ? "Opening photo" : "Preparing photo")
                    .padding(14).modifier(ReceiptImportSurface(radius: 14))
            } else if photo == nil {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.title).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(ReceiptImportSurface(radius: 20))
    }

    private func photoGuidance(compact: Bool) -> some View {
        let tip = cropEditing
            ? "Drag the white corners. Keep the merchant, items and totals inside. Pinch to zoom."
            : "Check that the receipt is sharp, upright and complete. Your original stays unchanged."
        return VStack(alignment: .leading, spacing: 0) {
            guidance(compact && !cropEditing ? "Keep the receipt sharp and upright." : tip,
                     icon: cropEditing ? "viewfinder" : "info.circle")
            if !cropEditing {
                HStack(spacing: 12) {
                    if workspace.canPauseImport {
                        Button("Keep for later", action: workspace.pauseImport)
                            .font(.footnote.weight(.medium))
                            .frame(minHeight: 44)
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("keepPhotoForLater")
                            .accessibilityHint("Saves this import on your iPhone and returns to Wallet")
                    }
                    Spacer(minLength: 0)
                    if ReceiptCloudProvider.allCases.contains(where: { !workspace.aiConnection.readyModels($0).isEmpty }) {
                        photoReaderMenu
                    }
                    Button(workspace.aiConnection.canUseAI ? "AI settings" : workspace.aiConnection.settingsActionTitle) {
                        settings = true
                    }
                    .font(.footnote.weight(.medium))
                    .frame(minHeight: 44, alignment: .center)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("importAISettings")
                }
            }
        }
    }

    private var photoControls: some View {
        HStack(spacing: 4) {
            tool(cropEditing ? "Cancel" : "Crop", icon: cropEditing ? "xmark" : "crop") {
                if cropEditing { crop = [workspace.importAdjustment.crop] }
                withAnimation(ReceiptAccessibility.reduceMotion(reduceMotion) ? nil : .easeInOut(duration: 0.2)) { cropEditing.toggle() }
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
            if workspace.importFromCamera && !cropEditing {
                tool("Retake", icon: "camera", action: retake)
                    .accessibilityLabel("Retake photo").accessibilityIdentifier("cameraRetake")
            }
        }.padding(4).clipShape(.capsule).modifier(ReceiptImportSurface(capsule: true)).disabled(preparing)
    }
    private func tool(_ title: String, icon: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).frame(height: 21)
                if !typeSize.isAccessibilitySize { Text(title).font(.caption2.weight(.medium)).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(.primary.opacity(selected ? 0.12 : 0), in: .capsule)
            .contentShape(.capsule)
        }.buttonStyle(ReceiptImportToolStyle())
            .accessibilityLabel(title)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func guidance(_ text: String, icon: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: icon).accessibilityHidden(true)
        }
        .font(.footnote).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func privacyStep(height: CGFloat) -> some View {
        ReceiptImportPageLayout(availableHeight: height) {
            ZStack {
                if let preparedPhoto {
                    ReceiptImportCanvas(image: preparedPhoto, drawing: drawing, onEditBegan: rememberCovers, regions: Binding(get: { redactions }, set: { redactions = $0 }), selected: $selection)
                }
                if preparing || (preparedPhoto == nil && failure == nil) {
                    ProgressView("Preparing photo").padding(14).modifier(ReceiptImportSurface(radius: 14))
                } else if preparedPhoto == nil {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.title).foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(ReceiptImportSurface(radius: 20))
            guidance(drawing
                ? "Drag over sensitive details. Use two fingers to move the photo. Keep items and prices visible."
                : "Cover personal or payment details. Tap a cover to move or resize it. Pinch to zoom.",
                     icon: "hand.raised")
        }
    }
    private var coverControls: some View {
        HStack(spacing: 4) {
            tool(drawing ? "Done" : "Cover", icon: drawing ? "checkmark" : "rectangle.dashed", selected: drawing) {
                drawing.toggle(); selection = nil
            }.accessibilityLabel(drawing ? "Done drawing" : "Add cover").accessibilityIdentifier("drawCovers")
            tool("Undo", icon: "arrow.uturn.backward") {
                if let previous = coverUndo.popLast() { redactions = previous }; selection = nil
            }.disabled(coverUndo.isEmpty)
            tool("Delete", icon: "trash") {
                if let selection, redactions.indices.contains(selection) { rememberCovers(); redactions.remove(at: selection) }
                selection = nil
            }.disabled(selection == nil).accessibilityLabel("Delete selected cover")
        }.padding(4).clipShape(.capsule).modifier(ReceiptImportSurface(capsule: true))
            .disabled(preparing || preparedPhoto == nil)
    }
    private func confirmationStep(sideBySide: Bool) -> some View {
        let layout = sideBySide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 0) {
                if let preview {
                    Button { expandedPreview = true } label: {
                        HStack(spacing: 12) {
                            Image(uiImage: preview).resizable().scaledToFit().frame(width: 56, height: 64)
                                .background(.primary.opacity(0.07), in: .rect(cornerRadius: 8))
                                .accessibilityHidden(true)
                            Text("Image to upload").font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        .padding(12).contentShape(Rectangle())
                    }
                    .buttonStyle(ReceiptImportToolStyle()).accessibilityIdentifier("finalUploadPreview")
                    .accessibilityHint("Opens a full-size preview")
                }
                SlipPerforation().padding(.horizontal, 14)
                Button("Edit hidden areas", systemImage: "rectangle.dashed") { workspace.navigateImport(to: .privacy) }
                    .font(.subheadline.weight(.medium)).buttonStyle(.plain)
                    .frame(minHeight: 44).frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(maxWidth: .infinity)
            .modifier(ReceiptImportSurface())

            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    SlipGlyph(symbol: "sparkles")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Send to \(workspace.aiConnection.endpoint?.url.host ?? workspace.aiConnection.provider.attribution)").font(.subheadline.weight(.semibold))
                        Text(workspace.aiConnection.modelTitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(workspace.aiConnection.provider.notice)
                    .font(.footnote)
                Text("\(workspace.aiConnection.destination) receives this image and reading instructions. Your original, photo metadata and other receipts stay on your device. Covering details cannot guarantee anonymity.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let terms = workspace.aiConnection.provider.termsURL {
                    ReceiptExternalLink(title: "\(workspace.aiConnection.provider.name) data-use terms", destination: terms)
                        .font(.footnote)
                } else if let endpoint = workspace.aiConnection.endpoint {
                    Text(endpoint.url.absoluteString).font(.caption.monospaced()).fixedSize(horizontal: false, vertical: true)
                }
                Divider().padding(.top, 3)
                Toggle(isOn: $acknowledged) {
                    Text("Allow this upload to \(workspace.aiConnection.destination)").font(.subheadline.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .tint(.green).frame(minHeight: 44).accessibilityIdentifier("uploadConsent")
                if !workspace.aiConnection.canUseAI {
                    Button(workspace.aiConnection.settingsActionTitle) { settings = true }
                        .buttonStyle(ReceiptSecondaryStyle()).accessibilityIdentifier("importAISettings")
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .modifier(ReceiptImportSurface())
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
        failure = nil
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
        failure = nil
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
        failure = nil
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
