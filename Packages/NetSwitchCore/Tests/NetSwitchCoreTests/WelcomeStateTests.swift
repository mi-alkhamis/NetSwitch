import XCTest
@testable import NetSwitchCore

final class WelcomeStateTests: XCTestCase {
    private func isolatedDefaults() -> UserDefaults {
        let name = "NetSwitch.WelcomeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    @MainActor
    func testWindowOpensOnceButBannerCanBeResumed() async {
        let defaults = isolatedDefaults()
        let first = WelcomeState(defaults: defaults, existingInstallation: false)
        XCTAssertTrue(first.shouldOpenWindow(backgroundLaunch: false, recovering: false))
        first.windowPresented()
        let next = WelcomeState(defaults: defaults, existingInstallation: true)
        XCTAssertFalse(next.shouldOpenWindow(backgroundLaunch: false, recovering: false))
        XCTAssertTrue(next.showsBanner)
        next.finish()
        let upgrade = WelcomeState(defaults: defaults, existingInstallation: false)
        XCTAssertFalse(upgrade.showsBanner)
        XCTAssertFalse(upgrade.shouldOpenWindow(backgroundLaunch: false, recovering: false))
    }

    @MainActor
    func testBackgroundLaunchAndRecoveryDoNotConsumeFirstLaunch() async {
        let defaults = isolatedDefaults()
        let state = WelcomeState(defaults: defaults, existingInstallation: false)
        XCTAssertFalse(state.shouldOpenWindow(backgroundLaunch: true, recovering: false))
        XCTAssertFalse(state.shouldOpenWindow(backgroundLaunch: false, recovering: true))
        let next = WelcomeState(defaults: defaults, existingInstallation: false)
        XCTAssertTrue(next.shouldOpenWindow(backgroundLaunch: false, recovering: false))
    }

    @MainActor
    func testExistingUsersAndDeletedProfilesDoNotRestartOnboarding() async {
        let defaults = isolatedDefaults()
        let existing = WelcomeState(defaults: defaults, existingInstallation: true)
        XCTAssertFalse(existing.showsBanner)
        XCTAssertFalse(existing.shouldOpenWindow(backgroundLaunch: false, recovering: false))
        let empty = WelcomeState(defaults: defaults, existingInstallation: false)
        XCTAssertFalse(empty.showsBanner)
    }
}
