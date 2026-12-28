import SwiftUI

@main
struct NetSwitchApp: App {
    @NSApplicationDelegateAdaptor(NetSwitchDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("NetSwitch", systemImage: "network") {
            MenuBarView(openManagementWindow: delegate.openManagementWindow)
                .environmentObject(delegate.state)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class NetSwitchDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let state = AppState()
    private var managementWindow: NSWindow?
    private let frameName = "NetSwitchManagement"

    func openManagementWindow() {
        let window = managementWindow ?? makeManagementWindow()
        managementWindow = window
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeManagementWindow() -> NSWindow {
        let content = PreferencesView().environmentObject(state)
        let host = NSHostingView(rootView: content)
        // The scroll views can be taller than the screen. AppKit owns the minimum size.
        host.sizingOptions = []

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        window.title = "NetSwitch"
        window.isReleasedWhenClosed = false
        let container = NSView(frame: window.contentLayoutRect)
        window.contentView = container
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        window.contentMinSize = NSSize(width: 760, height: 500)
        window.setContentSize(NSSize(width: 1100, height: 740))
        window.center()
        window.setFrameUsingName(frameName)
        window.delegate = self
        return window
    }

    func windowWillClose(_ notification: Notification) {
        managementWindow?.saveFrame(usingName: frameName)
        managementWindow = nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        state.profileApply.recoverOnLaunch()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        state.profileApply.requestQuit()
    }
}
