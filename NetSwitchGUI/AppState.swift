import Combine
import SwiftUI
import Foundation
import NetSwitchCore

@MainActor
final class AppState: ObservableObject {
    static let defaultService = "Wi-Fi"

    private let profilesController: ProfilesController
    private let networkStatus: NetworkStatusController
    let profileApply: ProfileApplyController
    private let alertCenter: AppAlertCenter
    private var childSubscriptions = Set<AnyCancellable>()

    @Published var storageAlert: AppAlert?
    let usesTemporaryStorage: Bool

    init() {
        let startup = ProfileStoreBootstrapper.bootstrap()
        let alerts = AppAlertCenter()
        let profiles = ProfilesController(store: startup.store, alertCenter: alerts)
        let network = NetworkStatusController()
        let apply = ProfileApplyController(
            networkStatus: network,
            alertCenter: alerts
        )

        profilesController = profiles
        networkStatus = network
        profileApply = apply
        alertCenter = alerts

        usesTemporaryStorage = !startup.store.isPersistent
        storageAlert = startup.alert

        observe(profiles)
        observe(network)
        observe(apply)
        observe(alerts)
    }

    private func observe<Child: ObservableObject>(_ child: Child) {
        child.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &childSubscriptions)
    }

    var profiles: [Profile] { profilesController.profiles }
    var selectedProfileID: UUID? {
        get { profilesController.selectedProfileID }
        set { profilesController.selectedProfileID = newValue }
    }
    var selectedProfile: Profile? { profilesController.selectedProfile }

    var networkInfo: NetworkInfo { networkStatus.networkInfo }
    var networkInfoPublisher: AnyPublisher<NetworkInfo, Never> {
        networkStatus.$networkInfo.eraseToAnyPublisher()
    }
    var networkServices: [String] { networkStatus.networkServices }
    var isRefreshing: Bool { networkStatus.isRefreshing }
    var wifiSignal: Int { networkInfo.wifi?.signalStrength ?? 0 }
    var wifiEncryption: String { networkInfo.wifi?.encryption ?? "" }
    var wifiSecurityStrength: String {
        switch wifiEncryption {
        case "WPA3", "WPA3 Enterprise": return "Strong"
        case "WPA2", "WPA2 Enterprise", "WPA3 Transition": return "Fair"
        case "Open", "WEP", "Dynamic WEP", "WPA", "WPA Enterprise": return "Poor"
        default: return "Unknown"
        }
    }
    var wifiSecurityColor: Color {
        switch wifiSecurityStrength {
        case "Strong": return .green
        case "Fair": return .orange
        case "Poor": return .red
        default: return .secondary
        }
    }
    var wifiChannel: Int { networkInfo.wifi?.channel ?? 0 }
    var wifiBand: String { networkInfo.wifi?.band ?? "" }
    var connectionIcon: String {
        guard networkInfo.isConnected else { return "network.slash" }
        return networkInfo.wifi == nil ? "network" : "wifi"
    }

    var isApplying: Bool { profileApply.isApplying }
    var activeProfile: Profile? {
        guard !isApplying else { return nil }
        return networkInfo.activeProfile(in: profiles, preferredID: profileApply.confirmedProfileID)
    }


    var alert: AppAlert? {
        get { alertCenter.alert }
        set { alertCenter.alert = newValue }
    }
    var menuBarAlert: AppAlert? {
        get { alertCenter.menuBarAlert }
        set { alertCenter.menuBarAlert = newValue }
    }

    @discardableResult
    func addProfile(_ profile: Profile) -> Bool { profilesController.add(profile) }
    @discardableResult
    func updateProfile(_ profile: Profile) -> Bool { profilesController.update(profile) }
    func deleteSelectedProfile() { profilesController.deleteSelectedProfile() }
    func delete(_ profile: Profile) { profilesController.delete(profile) }

    func requestWiFiAuthorization() {
        networkStatus.refreshNetworkServices()
        WiFiAuthorization.shared.requestAuthorization { [weak self] in
            self?.refreshNetworkInfo()
        }
    }

    func refreshNetworkServices() { networkStatus.refreshNetworkServices() }
    func refreshNetworkInfo() {
        networkStatus.refreshNetworkInfo()
    }

    func apply(_ profile: Profile) { profileApply.apply(profile) }
    func applyFromMenuBar(_ profile: Profile) { profileApply.applyFromMenuBar(profile) }
}

