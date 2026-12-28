import Combine
import ServiceManagement

@available(macOS 13, *)
@MainActor
public final class LoginItemController: ObservableObject {
    @Published public private(set) var status: SMAppService.Status
    @Published public private(set) var errorMessage: String?

    private let readStatus: () -> SMAppService.Status
    private let register: () throws -> Void
    private let unregister: () throws -> Void

    public convenience init() {
        let service = SMAppService.mainApp
        self.init(readStatus: { service.status },
                  register: { try service.register() },
                  unregister: { try service.unregister() })
    }

    init(readStatus: @escaping () -> SMAppService.Status,
         register: @escaping () throws -> Void,
         unregister: @escaping () throws -> Void) {
        self.readStatus = readStatus
        self.register = register
        self.unregister = unregister
        status = readStatus()
    }

    public func refresh() {
        let current = readStatus()
        if current != status {
            status = current
            errorMessage = nil
        }
    }

    public func setEnabled(_ enabled: Bool) {
        refresh()
        errorMessage = nil
        do {
            switch (status, enabled) {
            case (.notRegistered, true):
                try register()
            case (.enabled, false), (.requiresApproval, false):
                try unregister()
            default:
                return
            }
            refresh()
        } catch {
            refresh()
            errorMessage = error.localizedDescription
        }
    }
}
