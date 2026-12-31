import SwiftUI
import NetSwitchCore
import ServiceManagement
import Carbon.HIToolbox

enum AppAppearance: String, CaseIterable {
    case system, light, dark

    static let key = "netSwitch.appearance"

    static var saved: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
    }

    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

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

    private lazy var welcome = WelcomeState(existingInstallation: hasPreviousActivity)

    private var hasPreviousActivity: Bool {
        let defaults = UserDefaults.standard
        // Older builds had no welcome flag. Only migrate on the first run of this version.
        let login = SMAppService.mainApp.status
        return !state.profiles.isEmpty || state.storageAlert != nil ||
            defaults.object(forKey: "NSWindow Frame " + frameName) != nil ||
            defaults.object(forKey: "netSwitch.speedTestHistory.v1") != nil ||
            defaults.object(forKey: "netSwitch.speedTestServerID") != nil ||
            login == .enabled || login == .requiresApproval
    }

    func openManagementWindow() {
        let window = managementWindow ?? makeManagementWindow()
        managementWindow = window
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        welcome.windowPresented()
    }

    private func makeManagementWindow() -> NSWindow {
        let content = PreferencesView().environmentObject(state).environmentObject(welcome)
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
        AppAppearance.saved.apply()
        state.profileApply.recoverOnLaunch()
        let event = NSAppleEventManager.shared().currentAppleEvent
        let origin = event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
        let background = origin == keyAELaunchedAsLogInItem || origin == keyAELaunchedAsServiceItem ||
            notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool == false
        if welcome.shouldOpenWindow(backgroundLaunch: background, recovering: state.isApplying) {
            openManagementWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openManagementWindow()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        state.profileApply.requestQuit()
    }
}
