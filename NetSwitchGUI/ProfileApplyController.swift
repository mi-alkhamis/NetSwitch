import AppKit
import Combine
import SwiftUI
import NetSwitchCore

@MainActor
final class ProfileApplyController: ObservableObject {
    @Published private(set) var isApplying = false
    @Published private(set) var confirmedProfileID: UUID?
    @Published private(set) var seconds = 0
    @Published private(set) var message = ""
    @Published private(set) var restoring = false
    private let networkStatus: NetworkStatusController
    private let alertCenter: AppAlertCenter
    private let session = RollbackSession(file: URL.applicationSupportDirectory
        .appending(path: "NetSwitch/pending-network-change.plist"))
    private var panel: NSPanel?
    private var countdown: Task<Void, Never>?
    private var candidate: Profile?
    private var fromMenu = false
    private var quitRequested = false

    init(networkStatus: NetworkStatusController, alertCenter: AppAlertCenter) {
        self.networkStatus = networkStatus
        self.alertCenter = alertCenter
    }

    func recoverOnLaunch() {
        guard session.needsRecovery, !isApplying else { return }
        isApplying = true
        restore()
    }

    func requestQuit() -> NSApplication.TerminateReply {
        guard isApplying else { return .terminateNow }
        quitRequested = true
        if panel != nil && !restoring { restore() }
        return .terminateLater
    }

    func apply(_ profile: Profile) { performApply(profile, menuBar: false) }
    func applyFromMenuBar(_ profile: Profile) { performApply(profile, menuBar: true) }

    private func performApply(_ profile: Profile, menuBar: Bool) {
        guard !isApplying else { return }
        isApplying = true
        fromMenu = menuBar
        Task {
            do {
                var lastReading: NetworkInfo?
                let verified = try await ProfileVerification.applyAndVerify(profile) {
                    try await Task.detached(priority: .userInitiated) { [session] in
                        try session.start(profile)
                    }.value
                    confirmedProfileID = nil
                } refresh: {
                    lastReading = await networkStatus.readForVerification(service: profile.service)
                    return lastReading
                }
                guard verified, !quitRequested else {
                    let field = lastReading?.verificationMismatch(profile) ?? "network service"
                    restore(reason: verified ? "" : "Could not verify \(field).")
                    return
                }
                candidate = profile
                message = "Keep “\(profile.name)” on \(profile.service)?"
                seconds = session.secondsLeft()
                guard seconds > 0 else { restore(); return }
                showPanel()
                countdown = Task {
                    while !Task.isCancelled {
                        seconds = session.secondsLeft()
                        if seconds == 0 { restore(); return }
                        try? await Task.sleep(for: .milliseconds(200))
                    }
                }
            } catch {
                if session.needsRecovery {
                    confirmedProfileID = nil
                    restore(reason: error.localizedDescription)
                } else {
                    finish(AppAlert(kind: .error, title: "Could Not Apply Profile", message: error.localizedDescription))
                }
            }
        }
    }

    private func showPanel() {
        if panel == nil {
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 180),
                                 styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "NetSwitch"
            window.level = .floating
            window.hidesOnDeactivate = false
            let content = NSHostingView(rootView: RollbackPrompt(controller: self))
            window.contentView = content
            window.setContentSize(content.fittingSize)
            window.center()
            panel = window
        }
        NSApp.activate()
        panel?.makeKeyAndOrderFront(nil)
    }

    func keep() {
        guard !restoring, isApplying else { return }
        if candidate != nil, session.secondsLeft() == 0 { restore(); return }
        do {
            try session.finish()
            confirmedProfileID = candidate?.id
            finish(AppAlert(kind: .success, title: "Network Settings", message: "Current network settings kept."))
        } catch { message = error.localizedDescription }
    }

    func restore(reason: String = "") {
        guard !restoring, isApplying else { return }
        countdown?.cancel()
        candidate = nil
        seconds = 0
        restoring = true
        message = "Restoring previous network settings…"
        showPanel()
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { [session] in
                    try session.restore()
                }.value
                let text = [reason, "Previous settings restored."].filter { !$0.isEmpty }.joined(separator: " ")
                finish(AppAlert(kind: reason.isEmpty ? .success : .error, title: "Network Settings", message: text))
            } catch {
                restoring = false
                message = "Could not restore settings. \(error.localizedDescription) Keeping current settings discards the recovery copy."
                showPanel()
                if quitRequested {
                    quitRequested = false
                    NSApp.reply(toApplicationShouldTerminate: false)
                }
            }
        }
    }

    private func finish(_ alert: AppAlert) {
        countdown?.cancel()
        countdown = nil
        panel?.close()
        panel = nil
        candidate = nil
        restoring = false
        networkStatus.refreshNetworkInfo()
        isApplying = false
        seconds = 0
        if fromMenu { alertCenter.menuBarAlert = alert }
        else { alertCenter.alert = alert }
        if quitRequested { NSApp.reply(toApplicationShouldTerminate: true) }
    }
}

private struct RollbackPrompt: View {
    @ObservedObject var controller: ProfileApplyController

    var body: some View {
        VStack(spacing: 14) {
            Text(controller.message).font(.headline).fixedSize(horizontal: false, vertical: true)
            if controller.restoring {
                ProgressView().controlSize(.small)
            } else {
                if controller.seconds > 0 {
                    Text("Restoring previous settings in \(controller.seconds) seconds.").monospacedDigit()
                }
                HStack {
                    Button("Restore Previous Settings") { controller.restore() }
                    Button(controller.seconds > 0 ? "Keep Changes" : "Keep Current Settings") { controller.keep() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }
}
