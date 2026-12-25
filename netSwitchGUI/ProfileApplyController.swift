import Combine
import Foundation
import NetSwitchCore

@MainActor
final class ProfileApplyController: ObservableObject {
    @Published private(set) var isApplying = false
    @Published private(set) var lastAppliedProfile: Profile?

    private let networkStatus: NetworkStatusController
    private let alertCenter: AppAlertCenter

    init(networkStatus: NetworkStatusController, alertCenter: AppAlertCenter) {
        self.networkStatus = networkStatus
        self.alertCenter = alertCenter
    }

    func apply(_ profile: Profile) { performApply(profile, menuBar: false) }
    func applyFromMenuBar(_ profile: Profile) { performApply(profile, menuBar: true) }

    private func performApply(_ profile: Profile, menuBar: Bool) {
        guard !isApplying else { return }
        isApplying = true

        Task {
            do {
                let verified = try await ProfileVerification.applyAndVerify(profile) {
                    try await Task.detached(priority: .userInitiated) {
                        try NetworkClient.apply(profile)
                    }.value
                    lastAppliedProfile = nil
                } refresh: {
                    await networkStatus.refreshNetworkInfoAndWait(for: profile.service)
                }

                isApplying = false
                if verified {
                    lastAppliedProfile = profile
                    setAlert(AppAlert(
                        kind: .success,
                        title: "Profile Applied",
                        message: "\"\(profile.name)\" was applied and verified on \(profile.service)."
                    ), menuBar: menuBar)
                } else {
                    setAlert(AppAlert(
                        kind: .error,
                        title: "Profile Verification Timed Out",
                        message: "NetSwitch submitted \"\(profile.name)\" to \(profile.service), but could not confirm that the network is using those settings. Check the connection before relying on this profile."
                    ), menuBar: menuBar)
                }
            } catch {
                isApplying = false
                setAlert(AppAlert(
                    kind: .error,
                    title: "Could Not Apply Profile",
                    message: error.localizedDescription
                ), menuBar: menuBar)
            }
        }
    }

    private func setAlert(_ alert: AppAlert, menuBar: Bool) {
        if menuBar { alertCenter.menuBarAlert = alert }
        else { alertCenter.alert = alert }
    }

}
