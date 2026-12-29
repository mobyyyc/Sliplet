import SwiftUI
import UniformTypeIdentifiers
@preconcurrency import AVFoundation

/// A serial queue owns all capture configuration, start/stop and photo output work.
/// The preview layer only reads the session; UI updates are delivered to the main actor.
final class ReceiptCameraDriver: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    enum Event: Sendable { case live, photo(Data), failed(String) }
    let session = AVCaptureSession()
    let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    private let queue = DispatchQueue(label: "Sliplet.receipt-camera", qos: .userInitiated)
    private let output = AVCapturePhotoOutput()
    private var configured = false
    private var inFlightID: Int64?
    private var processedPhoto: Data?
    private var callback: (@MainActor @Sendable (Event) -> Void)?
    private var observers: [NSObjectProtocol] = []

    func start(_ callback: @escaping @MainActor @Sendable (Event) -> Void) {
        queue.async { [self] in
            self.callback = callback
            do {
                if !configured { try configure() }
                if !session.isRunning { session.startRunning() }
                emit(session.isRunning ? .live : .failed(String(localized: "The camera couldn’t start. Try again.")))
            } catch { emit(.failed(String(localized: "The camera couldn’t start. Try again."))) }
        }
    }
    private func configure() throws {
        guard let device else { throw ImportFailure.unavailableFile }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else { throw ImportFailure.unavailableFile }
        session.addInput(input); session.addOutput(output)
        if (try? device.lockForConfiguration()) != nil {
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
            device.unlockForConfiguration()
        }
        output.maxPhotoQualityPrioritization = .quality
        // Keep text sharp without requesting a 48 MP image or decoding full-size pixels in the UI.
        let dimensions = device.activeFormat.supportedMaxPhotoDimensions
        if let size = dimensions.filter({ Int64($0.width) * Int64($0.height) <= 16_000_000 })
            .max(by: { Int64($0.width) * Int64($0.height) < Int64($1.width) * Int64($1.height) }) ?? dimensions.first {
            output.maxPhotoDimensions = size
        }
        configured = true
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                self.queue.async {
                    self.inFlightID = nil
                    self.processedPhoto = nil
                    if self.session.isRunning { self.session.stopRunning() }
                    self.emit(.failed(String(localized: "Camera interrupted. Try again when the camera is available.")))
                }
            })
        }
    }
    func stop() {
        queue.async { [self] in
            callback = nil
            inFlightID = nil
            processedPhoto = nil
            if session.isRunning { session.stopRunning() }
        }
    }
    func capture(angle: CGFloat) {
        queue.async { [self] in
            guard session.isRunning, inFlightID == nil else { emit(.failed(String(localized: "The camera isn’t ready. Try again."))); return }
            guard let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(angle) else {
                emit(.failed(String(localized: "Camera orientation isn’t ready. Try again."))); return
            }
            connection.videoRotationAngle = angle
            processedPhoto = nil
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            settings.maxPhotoDimensions = output.maxPhotoDimensions
            settings.photoQualityPrioritization = .balanced
            settings.flashMode = .off
            inFlightID = settings.uniqueID
            output.capturePhoto(with: settings, delegate: self)
        }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        let id = photo.resolvedSettings.uniqueID
        queue.async { [self] in
            guard inFlightID == id else { return }
            processedPhoto = data
        }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        // A second shutter press is safe only once AVFoundation finishes the first request.
        let id = resolvedSettings.uniqueID
        let success = error == nil
        queue.async { [self] in
            guard inFlightID == id else { return }
            inFlightID = nil
            defer { processedPhoto = nil }
            if success, let processedPhoto { emit(.photo(processedPhoto)) }
            else { emit(.failed(String(localized: "The photo couldn’t be captured. Try again."))) }
        }
    }
    private func emit(_ event: Event) {
        guard let callback else { return }
        Task { @MainActor in callback(event) }
    }
    deinit { for observer in observers { NotificationCenter.default.removeObserver(observer) } }
}

@MainActor @Observable final class ReceiptCameraModel {
    enum State: Equatable { case starting, live, capturing, captured, denied, restricted, unavailable, failed(String) }
    var state: State = .starting
    @ObservationIgnored weak var previewLayer: AVCaptureVideoPreviewLayer?
    @ObservationIgnored let driver = ReceiptCameraDriver()
    @ObservationIgnored private var bytes: Data?
    @ObservationIgnored private var runID = UUID()
    @ObservationIgnored private var ended = false
    @ObservationIgnored private var preparing: Task<Void, Never>?
    @ObservationIgnored private var captureStarted: ReceiptImportTiming.Start = nil
    #if DEBUG
    private var fixtureIndex = 0
    #endif
    var fixture: String? {
        #if DEBUG
        if SyntheticNativePreview.enabled {
            return ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--camera-fixture=") })?.split(separator: "=").last.map(String.init)
        }
        #endif
        return nil
    }
    func prepare() {
        guard !ended else { return }
        runID = UUID()
        preparing?.cancel(); state = .starting
        #if DEBUG
        if let fixture {
            switch fixture {
            case "denied": state = .denied
            case "restricted": state = .restricted
            case "unavailable": state = .unavailable
            default: state = .live
            }
            return
        }
        #endif
        guard driver.device != nil else { state = .unavailable; return }
        preparing = Task { [weak self] in
            var permission = AVCaptureDevice.authorizationStatus(for: .video)
            if permission == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .video)
                permission = AVCaptureDevice.authorizationStatus(for: .video)
            }
            guard let self, !self.ended, !Task.isCancelled else { return }
            switch permission {
            case .authorized: self.run()
            case .denied: self.state = .denied
            case .restricted: self.state = .restricted
            default: self.state = .failed(String(localized: "Camera access couldn’t be checked. Try again."))
            }
        }
    }
    private func run() {
        driver.start { [weak self, runID] event in
            guard let self, self.runID == runID, !self.ended else { return }
            switch event {
            case .live: if self.state == .starting || self.state == .live { self.state = .live }
            case .photo(let data): self.receivePhoto(data)
            case .failed(let message):
                if self.state != .captured { self.state = .failed(message) }
            }
        }
    }
    func capture() {
        guard state == .live, !ended else { return }
        captureStarted = ReceiptImportTiming.begin()
        state = .capturing
        #if DEBUG
        if fixture != nil {
            if fixture == "failure" { state = .failed(String(localized: "The photo couldn’t be captured. Try again.")) }
            else {
                receivePhoto(SyntheticNativePreview.demoFixture(index: fixtureIndex).0)
                if fixture == "series" { fixtureIndex = (fixtureIndex + 1) % 10 }
            }
            return
        }
        #endif
        // A downward-facing camera can report a different gravity-based capture angle
        // from the visible guide. Freeze the actual viewfinder orientation at shutter time.
        guard let connection = previewLayer?.connection else {
            state = .failed(String(localized: "The camera preview isn’t ready. Try again.")); return
        }
        driver.capture(angle: connection.videoRotationAngle)
    }
    private func receivePhoto(_ data: Data) {
        guard state == .capturing, !ended else { return }
        ReceiptImportTiming.end(.cameraCapture, since: captureStarted)
        captureStarted = nil
        bytes = data
        state = .captured
    }
    func usePhoto(keepRunning: Bool = false) -> Data? {
        guard state == .captured, let bytes, !ended else { return nil }
        if keepRunning {
            self.bytes = nil
            state = .live
        } else { close() }
        return bytes
    }
    func pause() {
        runID = UUID()
        if state == .starting { preparing?.cancel() }
        if state == .capturing {
            captureStarted = nil
            state = .failed(String(localized: "Camera interrupted. Try again when the camera is available."))
        }
        driver.stop()
    }
    func resume() {
        guard !ended else { return }
        if state == .starting || (state == .live && fixture == nil) { prepare() }
    }
    func close() {
        guard !ended else { return }
        ended = true; preparing?.cancel(); bytes = nil
        driver.stop()
    }
}

enum ReceiptCameraResult {
    case cancelled, review, photo(Data, quick: Bool), library([PhotoImageLoader]), files([URL])
}

private enum CameraPicker { case photos, files }

struct ReceiptCameraView: View {
    let walletCapture: Bool
    let workspace: ReceiptWorkspace
    private var slots: Int { max(0, SharedReceiptInbox.maximumCount - workspace.sharedReceiptIDs.count) }
    private var selectionLimit: Int { walletCapture ? max(1, slots) : 1 }
    private var queueSlots: Int? { walletCapture && workspace.hasPendingImport ? slots : nil }
    private var allowsQuickCapture: Bool { walletCapture && !workspace.hasPendingImport }
    @State private var continuous = false
    @State private var kept = 0
    @State private var batchMessage: String?
    let completion: (ReceiptCameraResult) -> Void
    @State private var quick = false
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var pickerActive = false
    @State private var pendingSelection: ReceiptCameraResult?
    @State private var finished = false
    @State private var started = false
    @State private var pickerError: String?
    @State private var model = ReceiptCameraModel()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var systemTypeSize
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    private var controlFill: AnyShapeStyle {
        let solid = ReceiptAccessibility.reduceTransparency(opaque) || ReceiptAccessibility.contrast(contrast) == .increased
        return solid ? AnyShapeStyle(Color(white: 0.17)) : AnyShapeStyle(.thinMaterial)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if queueSlots == 0 {
                VStack {
                    header("To review")
                    ContentUnavailableView {
                        Label("Receipt queue full", systemImage: "tray.full")
                    } description: {
                        Text("Review a waiting receipt to make room. Your unfinished import is safe.")
                    } actions: {
                        Button("To review") { finish(.review) }
                            .buttonStyle(ReceiptProminentStyle())
                            .accessibilityIdentifier("cameraReviewQueue")
                    }
                }
            } else if [.live, .capturing, .starting].contains(model.state) || (continuous && model.state == .captured) {
                ReceiptCameraPreview(model: model).ignoresSafeArea()
                #if DEBUG
                if model.fixture != nil { fictionalPreview.ignoresSafeArea().accessibilityHidden(true) }
                #endif
                LinearGradient(colors: [.black.opacity(0.65), .clear, .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea().allowsHitTesting(false)
                VStack(spacing: 0) {
                    header(batchMessage ?? "")
                    GeometryReader { geometry in
                        if geometry.size.width > geometry.size.height {
                            HStack(spacing: 8) {
                                VStack(spacing: 4) {
                                    receiptGuide
                                    guidance
                                }
                                VStack(spacing: 12) {
                                    sourceButton(.photos)
                                    shutter
                                    sourceButton(.files)
                                }.padding(.horizontal, 16)
                            }
                        } else {
                            VStack(spacing: 16) {
                                receiptGuide
                                guidance
                                HStack {
                                    sourceButton(.photos)
                                    Spacer()
                                    shutter
                                    Spacer()
                                    sourceButton(.files)
                                }.padding(.horizontal, 32)
                            }
                        }
                    }
                    .padding(.bottom, 16)
                }
                if model.state == .starting { ProgressView("Opening camera").padding(20).background(.regularMaterial, in: .capsule).allowsHitTesting(false) }
            } else if model.state == .captured {
                ProgressView("Opening photo").tint(.white)
            } else {
                VStack {
                    header("Camera")
                    Spacer(minLength: 12)
                    ContentUnavailableView {
                        Label(fallbackTitle, systemImage: "camera")
                    } description: { Text(fallbackMessage) } actions: {
                        VStack(spacing: 16) {
                            if model.state == .denied {
                                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                                    .buttonStyle(ReceiptProminentStyle()).accessibilityIdentifier("cameraSettings")
                            }
                            if case .failed = model.state {
                                Button("Try again", action: model.prepare).buttonStyle(ReceiptProminentStyle()).accessibilityIdentifier("cameraRetry")
                            }
                        }
                    }
                    if queueSlots != nil { queueNotice }
                    HStack(spacing: 60) {
                        sourceButton(.photos, labeled: true)
                        sourceButton(.files, labeled: true)
                    }.padding(.bottom, 16)
                }
            }
        }
        .disabled(workspace.saving)
        .preferredColorScheme(.dark).tint(.white)
        #if DEBUG
        .dynamicTypeSize(SyntheticNativePreview.enabled && ProcessInfo.processInfo.arguments.contains("--t05-large-text") ? .accessibility5 : systemTypeSize)
        #endif
        .task {
            guard !started, queueSlots != 0 else { return }
            started = true
            model.prepare()
        }
        .sheet(isPresented: $showingPhotos, onDismiss: pickerDismissed) {
            ReceiptPhotoPicker(selectionLimit: selectionLimit) { photos in
                guard !finished else { return }
                if !photos.isEmpty { pendingSelection = .library(photos) }
                showingPhotos = false
            }.ignoresSafeArea()
        }
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.png, .jpeg, .heic, .heif, .pdf],
                      allowsMultipleSelection: selectionLimit > 1) { result in
            guard !finished else { return }
            switch result {
            case .success(let urls):
                if urls.count > selectionLimit {
                    pickerError = "Select up to \(selectionLimit) files. Nothing was added."
                } else if !urls.isEmpty {
                    pendingSelection = .files(urls)
                }
            case .failure(let error):
                if (error as NSError).code != CocoaError.userCancelled.rawValue {
                    pickerError = "Choose an available image or single-page PDF and try again."
                }
            }
            pickerDismissed()
        } onCancellation: {
            pickerDismissed()
        }
        .alert("Couldn’t add files", isPresented: Binding(get: { pickerError != nil },
                                                      set: { if !$0 { pickerError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(pickerError ?? "") }
        .onDisappear { if !pickerActive { model.close() } }
        .onChange(of: model.state) { _, state in
            guard state == .captured, !finished, let bytes = model.usePhoto(keepRunning: continuous) else { return }
            guard continuous else { finish(.photo(bytes, quick: quick)); return }
            guard workspace.active, !workspace.privacyCovered, workspace.flow == .wallet,
                  !workspace.saving else { finish(.cancelled); return }
            if workspace.hasPendingImport {
                workspace.queuePhotos(count: 1, load: { _ in bytes }) { addition in
                    if addition.ids.isEmpty { batchMessage = "Duplicate skipped" }
                    else { markKept() }
                }
            } else {
                workspace.quickCapture(bytes, onKept: markKept)
            }
        }
        .onChange(of: queueSlots) { _, slots in
            if slots == 0 { model.close() }
        }
        .onChange(of: workspace.sharedReceiptError) { _, error in
            if continuous && error != nil { finish(.cancelled) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { finish(.cancelled) }
            else if phase == .inactive { model.pause() }
            else if phase == .active && !pickerActive && !finished { resumeCamera() }
        }
        .animation(ReceiptAccessibility.reduceMotion(reduceMotion) ? nil : .easeInOut(duration: 0.18), value: model.state)
    }
    private var receiptGuide: some View {
        GeometryReader { geometry in
            let height = max(0, geometry.size.height - 20)
            let width = max(0, min(geometry.size.width - 48, height * 0.66))
            ReceiptCameraCorners().stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .shadow(color: .black.opacity(0.5), radius: 3)
                .frame(width: width, height: height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
        }
    }
    private func markKept() {
        kept += 1
        batchMessage = "\(kept) kept"
        AccessibilityNotification.Announcement("Photo kept for review").post()
    }

    private var queueNotice: some View {
        Text(queueSlots == 1 ? "Queue for review · 1 slot left" : "Queue for review · \(queueSlots ?? 0) slots left")
            .accessibilityIdentifier("cameraQueueNotice")
            .font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
            .padding(.horizontal)
    }

    private var guidance: some View {
        VStack(spacing: 12) {
            if continuous {
                Text(workspace.saving ? "Saving photo…" : "Keep shooting · Review later")
                    .font(.subheadline.weight(.medium))
            } else if queueSlots != nil {
                queueNotice
            } else {
                Text(quick ? "Shutter reads on device" : "Keep all four edges in view")
                    .font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                    .shadow(radius: 3).padding(.horizontal, 20)
            }
            if allowsQuickCapture && !continuous {
                Button { quick.toggle() } label: {
                    Label("Quick capture", systemImage: quick ? "bolt.fill" : "bolt")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(quick ? Color.yellow : Color.white)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .background(controlFill, in: .capsule)
                .padding(.horizontal, 16)
                .accessibilityValue(quick ? "On" : "Off")
                .accessibilityHint("Uses on-device reading for the shutter only.")
                .accessibilityIdentifier("quickCapture")
                .disabled(model.state != .live)
                .disabled(model.state == .capturing)
            }
        }
    }

    private func sourceButton(_ source: CameraPicker, labeled: Bool = false) -> some View {
        Button {
            guard !pickerActive, !finished else { return }
            model.pause()
            pickerActive = true
            if source == .photos { showingPhotos = true }
            else { showingFiles = true }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: source == .photos ? "photo.on.rectangle" : "folder")
                    .font(.system(size: 21, weight: .medium)).frame(width: 52, height: 52)
                    .background(controlFill, in: .circle)
                    .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
                if labeled { Text(source == .photos ? "Photos" : "Files").font(.subheadline) }
            }
        }
        .buttonStyle(SlipPress())
        .accessibilityLabel(source == .photos ? "Photo library" : "Files")
        .disabled(model.state == .capturing || finished)
    }

    private func pickerDismissed() {
        pickerActive = false
        resumeCamera()
    }

    private func resumeCamera() {
        guard !finished, scenePhase == .active else { return }
        if let selection = pendingSelection {
            pendingSelection = nil
            finish(selection)
        } else if queueSlots != 0 {
            model.resume()
        }
    }

    private func header(_ title: String) -> some View {
        HStack(spacing: 12) {
            Button { finish(.cancelled) } label: { Image(systemName: kept > 0 ? "checkmark" : "xmark").font(.system(size: 17, weight: .semibold)) }
                .buttonStyle(ReceiptSecondaryStyle(circular: true)).accessibilityLabel(kept > 0 ? "Done" : "Cancel camera").accessibilityIdentifier("cameraCancel")
            Text(title).font(.headline).frame(maxWidth: .infinity)
            if (quick || queueSlots != nil), queueSlots != 0, model.state == .live || model.state == .capturing {
                Button { continuous.toggle() } label: {
                    Image(systemName: continuous ? "square.stack.3d.up.fill" : "square.stack.3d.up")
                        .foregroundStyle(continuous ? Color.yellow : Color.white)
                }
                .buttonStyle(ReceiptSecondaryStyle(circular: true))
                .disabled(model.state != .live)
                .accessibilityIdentifier("continuousCapture")
                .accessibilityLabel("Keep camera open")
                .accessibilityValue(continuous ? "On" : "Off")
            } else {
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            }
        }.padding(.horizontal, 20).padding(.top, 8)
    }
    private var shutter: some View {
        Button(action: model.capture) {
            ZStack {
                Circle().stroke(.white.opacity(0.9), lineWidth: 3).frame(width: 72, height: 72)
                Circle().fill(.white).frame(width: 60, height: 60)
                if model.state == .capturing { ProgressView().tint(.black) }
            }
        }.buttonStyle(SlipPress()).disabled(model.state != .live)
            .opacity(model.state == .live || model.state == .capturing ? 1 : 0.4)
            .accessibilityLabel("Take receipt photo").accessibilityHint("Photographs the entire image; the guide does not crop it.")
            .accessibilityIdentifier("cameraShutter")
    }
    private var fallbackTitle: String {
        switch model.state {
        case .denied: String(localized: "Allow camera access")
        case .restricted: String(localized: "Camera access is restricted")
        case .unavailable: String(localized: "No camera available")
        default: String(localized: "Camera needs attention")
        }
    }
    private var fallbackMessage: String {
        switch model.state {
        case .denied: String(localized: "Enable Camera for Sliplet in Settings, or import a receipt from Photos or Files.")
        case .restricted: String(localized: "Camera access is restricted on this device. You can still import from Photos or Files.")
        case .unavailable:
            #if targetEnvironment(simulator)
            String(localized: "Simulator has no camera. Import a receipt from Photos or Files, or take a photo on your iPhone.")
            #else
            String(localized: "A rear camera isn’t available on this device. You can still import from Photos or Files.")
            #endif
        case .failed(let message): message
        default: String(localized: "Choose a receipt image from Photos or Files.")
        }
    }
    private func finish(_ result: ReceiptCameraResult) {
        guard !finished else { return }
        finished = true
        pendingSelection = nil
        showingPhotos = false
        showingFiles = false
        model.close()
        completion(result)
    }
    #if DEBUG
    private var fictionalPreview: some View {
        ZStack {
            Color(white: 0.16)
            if let image = UIImage(data: SyntheticNativePreview.demoFixture(index: 0).0) {
                Image(uiImage: image).resizable().scaledToFit().padding(.horizontal, 70).padding(.vertical, 180)
            }
        }
    }
    #endif
}

private struct ReceiptCameraCorners: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let length: CGFloat = min(28, rect.width / 5)
        let radius: CGFloat = 10
        for (x, y, dx, dy) in [(rect.minX, rect.minY, 1.0, 1.0), (rect.maxX, rect.minY, -1.0, 1.0),
                                (rect.minX, rect.maxY, 1.0, -1.0), (rect.maxX, rect.maxY, -1.0, -1.0)] {
            path.move(to: CGPoint(x: x, y: y + dy * length))
            path.addLine(to: CGPoint(x: x, y: y + dy * radius))
            path.addQuadCurve(to: CGPoint(x: x + dx * radius, y: y), control: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + dx * length, y: y))
        }
        return path
    }
}

private struct ReceiptCameraPreview: UIViewRepresentable {
    let model: ReceiptCameraModel
    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.previewLayer.session = model.driver.session
        view.previewLayer.videoGravity = .resizeAspectFill
        model.previewLayer = view.previewLayer
        if let device = model.driver.device {
            view.rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: view.previewLayer)
            view.observation = view.rotation?.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak view] _, _ in
                Task { @MainActor in view?.applyRotation() }
            }
        }
        return view
    }
    func updateUIView(_ view: CameraPreviewView, context: Context) { view.applyRotation() }
    static func dismantleUIView(_ view: CameraPreviewView, coordinator: ()) {
        view.observation?.invalidate(); view.previewLayer.session = nil
    }
}

@MainActor private final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    var rotation: AVCaptureDevice.RotationCoordinator?
    var observation: NSKeyValueObservation?
    override func layoutSubviews() { super.layoutSubviews(); applyRotation() }
    func applyRotation() {
        guard window != nil, let rotation else { return }
        let angle = rotation.videoRotationAngleForHorizonLevelPreview
        if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
    }
}
