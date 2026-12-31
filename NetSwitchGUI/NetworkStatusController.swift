import Combine
import Foundation
import NetSwitchCore
import AppKit
import SystemConfiguration

private let networkChanged = Notification.Name("NetSwitch.networkChanged")

@MainActor
final class NetworkStatusController: ObservableObject {
    @Published private(set) var networkInfo = NetworkInfo(service: "")
    @Published private(set) var networkServices: [String] = [AppState.defaultService]
    @Published private(set) var isRefreshing = false
    private var store: SCDynamicStore?
    private var observations = Set<AnyCancellable>()
    private var refreshPending = false

    init() {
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
        let info = await Task.detached(priority: .userInitiated) {
            NetworkClient.activeInfo()
        }.value
        guard !refreshPending else { return }
        networkInfo = info
    }
}
