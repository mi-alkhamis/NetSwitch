import SwiftUI

@main
struct NetSwitchApp: App {
    @NSApplicationDelegateAdaptor(NetSwitchDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            PreferencesView()
                .environmentObject(delegate.state)
                .frame(minWidth: 760, idealWidth: 1100, maxWidth: .infinity,
                       minHeight: 500, idealHeight: 740, maxHeight: .infinity)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1100, height: 740)

        MenuBarExtra("NetSwitch", systemImage: "network") {
            MenuBarView()
                .environmentObject(delegate.state)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class NetSwitchDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        state.profileApply.recoverOnLaunch()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        state.profileApply.requestQuit()
    }
}
