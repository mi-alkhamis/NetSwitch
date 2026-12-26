import SwiftUI

@main
struct NetSwitchApp: App {
    @NSApplicationDelegateAdaptor(NetSwitchDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            PreferencesView()
                .environmentObject(delegate.state)
                .frame(width: 1200, height: 800)
        }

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
