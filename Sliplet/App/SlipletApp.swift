import SwiftUI

@main
struct SlipletApp: App {
    @UIApplicationDelegateAdaptor(ReceiptPrivacyDelegate.self) private var privacyDelegate
    #if DEBUG
    @State private var archiveStudy = ProcessInfo.processInfo.arguments.contains("--paper-archive")
    #endif
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if archiveStudy {
                PaperArchiveStudy { archiveStudy = false }
            } else {
                ReceiptSessionView(returnReminderRoute: privacyDelegate.returnReminderRoute)
            }
            #else
            ReceiptSessionView(returnReminderRoute: privacyDelegate.returnReminderRoute)
            #endif
        }
    }
}

struct ReceiptSessionView: View {
    let returnReminderRoute: ReceiptReturnReminderRoute
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var systemTypeSize
    @AppStorage("sliplet.hapticFeedbackEnabled") private var hapticFeedbackEnabled = true
    @State private var workspace: ReceiptWorkspace = {
        #if DEBUG
        if SyntheticNativePreview.enabled {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let walletPrototype = SyntheticNativePreview.mode == "wallet-navigation"
            let directory = walletPrototype ? "P30WalletPrototypeStore" : "T05SyntheticPreviewStore"
            let service = walletPrototype ? "com.mobyyyc.RcpLens.P30-wallet-preview" : "com.mobyyyc.RcpLens.T05-synthetic-preview"
            let workspace = ReceiptWorkspace(directory: base.appendingPathComponent(directory),
                keyProvider: KeychainReceiptStoreKey(service: service, account: "v1"),
                returnNotifications: FictionalReceiptReturnNotifications(),
                sharedInbox: SharedReceiptInbox(directory: base.appendingPathComponent(directory + "-Inbox")))
            workspace.resetFictionalImportOnNextOpen = SyntheticNativePreview.mode != "resume"
            return workspace
        }
        if WorkflowTestInput.enabled {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            return ReceiptWorkspace(directory: base.appendingPathComponent("T05WorkflowTestStore"),
                keyProvider: KeychainReceiptStoreKey(service: "com.mobyyyc.RcpLens.T05-local-test", account: "v1"),
                returnNotifications: FictionalReceiptReturnNotifications())
        }
        #endif
        return ReceiptWorkspace()
    }()
    @State private var appLock: ReceiptAppLock = {
        #if DEBUG
        if SyntheticNativePreview.enabled || WorkflowTestInput.enabled { return ReceiptAppLockFixture.make() }
        #endif
        return ReceiptAppLock()
    }()
    var body: some View {
        Group {
            if appLock.unlocked {
                unlockedContent.id(workspace.sessionID)
            }
            else { ReceiptLockScreen(lock: appLock) }
        }.environment(appLock)
            .sensoryFeedback(trigger: workspace.completionFeedback) { _, _ in
                guard hapticFeedbackEnabled, scenePhase == .active, appLock.unlocked,
                      workspace.active, !workspace.privacyCovered else { return nil }
                return .impact(flexibility: .soft, intensity: 0.5)
            }
            #if DEBUG
            .dynamicTypeSize(SyntheticNativePreview.enabled && ProcessInfo.processInfo.arguments.contains("--t05-large-text") ? .accessibility5 : systemTypeSize)
            .preferredColorScheme(SyntheticNativePreview.enabled ? (ProcessInfo.processInfo.arguments.contains("--t05-light") ? .light : .dark) : nil)
            #endif
            .task {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--synthetic-diagnostics") || ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--synthetic-storage-") }) {
                    return
                }
                #endif
                appLock.resume()
                if appLock.unlocked { activateWorkspace() }
                else { await appLock.unlock() }
                #if DEBUG
                if SyntheticNativePreview.enabled && ProcessInfo.processInfo.arguments.contains("--capture-intent") {
                    _ = try? await CaptureReceiptIntent().perform()
                }
                ReceiptPDFFixture.seedFilesIfRequested()
                await SyntheticNativePreview.run(workspace)
                await SyntheticNativePreview.addRequestedDemoReceipts(workspace)
                #endif
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background: appLock.suspend(); workspace.suspend()
                case .active:
                    ReceiptPrivacyCover.hide()
                    let authenticateReturn = appLock.resume()
                    if appLock.unlocked { activateWorkspace() }
                    else if authenticateReturn { Task { await appLock.unlock() } }
                    // Transient Face ID inactivity never starts another prompt.
                case .inactive:
                    ReceiptPrivacyCover.show()
                    workspace.flushImportCheckpoint()
                    workspace.flushSavedEditCheckpoint()
                    workspace.privacyCovered = true // Unsaved data is retained through transient picker inactivity.
                @unknown default: workspace.suspend()
                }
            }
            .onChange(of: appLock.unlocked) { _, unlocked in
                if unlocked && scenePhase == .active { activateWorkspace() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in appLock.revoke(); workspace.suspend() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                if scenePhase == .active {
                    ReceiptPrivacyCover.hide()
                    let authenticateReturn = appLock.resume()
                    if appLock.unlocked { activateWorkspace() }
                    else if authenticateReturn { Task { await appLock.unlock() } }
                }
            }
            #if DEBUG
            .sheet(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("--synthetic-diagnostics"))) {
                NavigationStack { DiagnosticsView(autoRun: true) }
            }
            .onChange(of: workspace.flow) { _, _ in WorkflowTestInput.recordState(workspace, event: "flow") }
            .onChange(of: workspace.availability) { _, _ in WorkflowTestInput.recordState(workspace, event: "availability") }
            .task { await SyntheticStorageDiagnostics.runIfRequested() }
            #endif
    }
    @ViewBuilder
    private var unlockedContent: some View {
        #if DEBUG
        if SyntheticNativePreview.enabled && SyntheticNativePreview.mode == "wallet-navigation" {
            SyntheticWalletNavigationPreview(workspace: workspace, hapticFeedbackEnabled: hapticFeedbackEnabled)
        } else {
            home
        }
        #else
        home
        #endif
    }

    private var home: some View {
        ReceiptHome(workspace: workspace, hapticFeedbackEnabled: $hapticFeedbackEnabled,
                    returnReminderRoute: returnReminderRoute)
    }

    private func activateWorkspace() {
        guard appLock.unlocked else { return }
        workspace.activate(protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable)
    }

}
