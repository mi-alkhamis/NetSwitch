import Combine
import NetSwitchCore
import Foundation

@MainActor
final class ProfilesController: ObservableObject {
    @Published private(set) var profiles: [Profile]
    @Published var selectedProfileID: UUID?

    private let store: ProfileStore
    private let alertCenter: AppAlertCenter?

    init(store: ProfileStore, alertCenter: AppAlertCenter? = nil) {
        self.store = store
        self.alertCenter = alertCenter
        profiles = store.profiles
        selectedProfileID = store.profiles.first?.id
    }

    var selectedProfile: Profile? {
        profiles.first { $0.id == selectedProfileID }
    }

    @discardableResult
    func add(_ profile: Profile) -> Bool {
        do {
            try store.add(profile)
            profiles = store.profiles
            selectedProfileID = profile.id
            alertCenter?.alert = AppAlert(
                kind: .success,
                title: store.isPersistent ? "Profile Saved" : "Temporary Profile Added",
                message: store.isPersistent
                    ? "\"\(profile.name)\" is ready to apply."
                    : "\"\(profile.name)\" is available until you quit NetSwitch."
            )
            return true
        } catch {
            showError(title: "Could Not Save Profile", error: error)
            return false
        }
    }

    @discardableResult
    func update(_ profile: Profile) -> Bool {
        do {
            try store.update(profile)
            profiles = store.profiles
            selectedProfileID = profile.id
            alertCenter?.alert = AppAlert(
                kind: .success,
                title: "Profile Updated",
                message: store.isPersistent
                    ? "\"\(profile.name)\" was updated."
                    : "Changes to \(profile.name) will be lost when you quit NetSwitch."
            )
            return true
        } catch {
            showError(title: "Could Not Update Profile", error: error)
            return false
        }
    }

    func deleteSelectedProfile() {
        guard let profile = selectedProfile else { return }
        delete(profile)
    }

    func delete(_ profile: Profile) {
        do {
            try store.delete(id: profile.id)
            profiles = store.profiles
            if selectedProfileID == profile.id { selectedProfileID = profiles.first?.id }
            alertCenter?.alert = AppAlert(
                kind: .success,
                title: "Profile Deleted",
                message: "\"\(profile.name)\" was removed."
            )
        } catch { showError(title: "Could Not Delete Profile", error: error) }
    }

    private func showError(title: String, error: Error) {
        alertCenter?.alert = AppAlert(
            kind: .error,
            title: title,
            message: error.localizedDescription
        )
    }
}
