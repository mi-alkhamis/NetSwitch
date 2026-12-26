import Combine
import Foundation
import NetSwitchCore
import AppKit
import SystemConfiguration

private let networkChanged = Notification.Name("NetSwitch.networkChanged")

@MainActor
final class NetworkStatusController: ObservableObject {
    @Published private(set) var networkInfo = NetworkInfo(service: AppState.defaultService)
    @Published private(set) var networkServices: [String] = [AppState.defaultService]
    @Published private(set) var isRefreshing = false
    @Published private(set) var wifiSignal = 0
    @Published private(set) var wifiEncryption = ""
    @Published private(set) var wifiChannel = 0
    @Published private(set) var wifiBand = ""

    private let alertCenter: AppAlertCenter
    private var store: SCDynamicStore?
    private var observations = Set<AnyCancellable>()
    private var refreshPending = false

    init(alertCenter: AppAlertCenter) {
        self.alertCenter = alertCenter
        let changes = NotificationCenter.default.publisher(for: networkChanged)
        let wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
        changes.merge(with: wake)
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshNetworkServices()
                self?.refreshNetworkInfo()
            }
            .store(in: &observations)

        let patterns = ["State:/Network/Global/IPv4", "Setup:/Network/Global/IPv4",
                        "(State|Setup):/Network/Service/[^/]+/(IPv4|DNS|DHCP)",
                        "State:/Network/Interface/[^/]+/(Link|AirPort)"]
        if let monitor = SCDynamicStoreCreate(nil, "NetSwitch Status" as CFString, { _, _, _ in
            NotificationCenter.default.post(name: networkChanged, object: nil)
        }, nil),
           SCDynamicStoreSetNotificationKeys(monitor, nil, patterns as CFArray),
           SCDynamicStoreSetDispatchQueue(monitor, .main) {
            store = monitor
        } else {
            Timer.publish(every: 15, on: .main, in: .common).autoconnect()
                .sink { [weak self] _ in self?.refreshNetworkInfo() }
                .store(in: &observations)
        }
        refreshNetworkInfo()
    }

    var wifiName: String { networkInfo.ssid }

    func refreshNetworkServices() {
        Task {
            let services = await Task.detached(priority: .utility) {
                (try? NetworkClient.services()) ?? []
            }.value
            networkServices = services.isEmpty ? [AppState.defaultService] : services
        }
    }

    func refreshNetworkInfo() {
        if isRefreshing {
            refreshPending = true
            return
        }
        isRefreshing = true
        Task {
            defer { isRefreshing = false }
            repeat {
                refreshPending = false
                await readPrimaryService()
            } while refreshPending
        }
    }

    // Applying a profile to a secondary adapter must not replace the displayed route.
    func readForVerification(service: String) async -> NetworkInfo? {
        await Task.detached(priority: .userInitiated) {
            try? NetworkClient.info(for: service)
        }.value
    }

    private func readPrimaryService() async {
        do {
            let fallback = AppState.defaultService
            let (info, wifi) = try await Task.detached(priority: .userInitiated) {
                let service = NetworkClient.primaryServiceName() ?? fallback
                return (try NetworkClient.info(for: service), NetworkClient.wifiStatus())
            }.value
            guard !refreshPending else { return }
            networkInfo = info
            wifiSignal = wifi.signalStrength
            wifiEncryption = wifi.encryption
            wifiChannel = wifi.channel
            wifiBand = wifi.band
        } catch {
            networkInfo = NetworkInfo(service: AppState.defaultService)
            alertCenter.alert = AppAlert(
                kind: .error,
                title: "Could Not Refresh Network Status",
                message: error.localizedDescription
            )
        }
    }
}
