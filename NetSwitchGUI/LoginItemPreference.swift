import SwiftUI
import ServiceManagement
import NetSwitchCore

struct LoginItemPreference: View {
    @StateObject private var loginItem = LoginItemController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Launch at Login", isOn: Binding(
                get: { loginItem.status == .enabled },
                set: { enabled in
                    if enabled && loginItem.status == .requiresApproval {
                        SMAppService.openSystemSettingsLoginItems()
                    } else {
                        loginItem.setEnabled(enabled)
                    }
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(loginItem.status == .notFound)
            .help("Start NetSwitch in the menu bar when you sign in to your Mac.")

            if loginItem.status == .requiresApproval {
                Text("Allow NetSwitch in Login Items to start it when you sign in.")
                    .foregroundStyle(.secondary)
                Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                    .buttonStyle(.link)
                Button("Remove Login Item") { loginItem.setEnabled(false) }
                    .buttonStyle(.link)
            } else if loginItem.status == .notFound {
                Text("macOS couldn’t find the login item. Open NetSwitch from Applications.")
                    .foregroundStyle(.secondary)
            }
            if let message = loginItem.errorMessage {
                Text(message).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { loginItem.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { loginItem.refresh() }
        }
    }
}
