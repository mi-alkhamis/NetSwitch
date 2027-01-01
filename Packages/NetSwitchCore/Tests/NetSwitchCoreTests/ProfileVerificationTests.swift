import XCTest
@testable import NetSwitchCore

final class ProfileVerificationTests: XCTestCase {
    private let profile = Profile(name: "Auto")
    private var leased: NetworkInfo {
        var info = NetworkInfo(service: "Wi-Fi", ipAddress: "10.0.0.2",
                               subnetMask: "255.255.255.0", gateway: "10.0.0.1")
        info.configuredMethod = "DHCP"
        info.configuredDNS = []
        info.readDNS(setup: nil, state: ["ServerAddresses": ["10.0.0.1"]])
        info.leaseStart = .distantPast
        return info
    }

    func testActiveProfileReflectsEditsDeletionAndExternalChanges() {
        var saved = profile
        let info = leased
        XCTAssertEqual(info.activeProfile(in: [saved]), saved)
        saved.name = "Renamed"
        XCTAssertEqual(info.activeProfile(in: [saved]), saved)
        XCTAssertNil(info.activeProfile(in: [], preferredID: saved.id))
        saved.dnsServers = ["1.1.1.1"]
        XCTAssertNil(info.activeProfile(in: [saved], preferredID: saved.id))
        var changed = info
        changed.configuredDNS = saved.dnsServers
        changed.setupDNS = saved.dnsServers
        XCTAssertEqual(changed.activeProfile(in: [profile, saved], preferredID: profile.id), saved)
    }

    func testMatchingProfilesNeedAnExplicitTieBreaker() {
        let duplicate = Profile(name: "Same settings")
        let profiles = [profile, duplicate]
        XCTAssertNil(leased.activeProfile(in: profiles))
        XCTAssertEqual(leased.activeProfile(in: profiles, preferredID: duplicate.id), duplicate)
        XCTAssertNil(leased.activeProfile(in: profiles, preferredID: UUID()))
    }

    func testServiceSwitchAndDelayedLeaseChangeActiveProfile() {
        let ethernet = Profile(name: "Wired", service: "Ethernet")
        let profiles = [profile, ethernet]
        var info = leased
        XCTAssertEqual(info.activeProfile(in: profiles), profile)
        info.service = "Ethernet"
        info.leaseStart = nil
        XCTAssertNil(info.activeProfile(in: profiles))
        info.leaseStart = .distantPast
        XCTAssertEqual(info.activeProfile(in: profiles, preferredID: profile.id), ethernet)
    }

    func testDHCPRequiresMatchingServiceModeAndCurrentLease() {
        var info = leased
        XCTAssertTrue(info.matches(profile))
        info.service = "Ethernet"
        XCTAssertFalse(info.matches(profile))
        info = leased
        info.configuredMethod = "Manual"
        XCTAssertFalse(info.matches(profile))
        info = leased
        info.leaseExpiration = .distantPast
        XCTAssertFalse(info.matches(profile))
        info = leased
        info.leaseStart = nil
        XCTAssertFalse(info.matches(profile))
        info = leased
        info.ipAddress = "169.254.1.2"
        XCTAssertFalse(info.matches(profile))
    }

    func testAutomaticDNSRequiresClearedOverride() {
        var info = leased
        XCTAssertTrue(info.matches(profile))
        info.configuredDNS = ["10.0.0.1"]
        XCTAssertFalse(info.matches(profile))
        info.configuredDNS = nil
        XCTAssertFalse(info.matches(profile))
    }

    func testCustomDNSRequiresOrderedConfiguredAndAppliedServers() {
        var custom = profile
        custom.dnsServers = ["1.1.1.1", "8.8.8.8"]
        var info = leased
        info.configuredDNS = custom.dnsServers
        info.dnsServers = custom.dnsServers
        info.setupDNS = nil
        XCTAssertFalse(info.matches(custom))
        info.setupDNS = Array(custom.dnsServers.reversed())
        XCTAssertFalse(info.matches(custom))
        info.setupDNS = custom.dnsServers
        XCTAssertTrue(info.matches(custom))
        info.configuredDNS = []
        XCTAssertFalse(info.matches(custom))
    }

    func testStaticCustomDNSUsesSetupEvenWithOldOrMissingState() {
        var info = leased
        info.configuredMethod = "Manual"
        let servers = ["8.8.8.8", "4.2.2.4"]
        let manual = Profile(name: "Home", useDHCP: false, ipAddress: info.ipAddress,
                             subnetMask: info.subnetMask, gateway: info.gateway, dnsServers: servers)
        info.configuredDNS = servers
        for state in [nil, ["ServerAddresses": ["10.0.0.1"]]] {
            info.readDNS(setup: ["ServerAddresses": servers], state: state)
            XCTAssertTrue(info.matches(manual))
            XCTAssertEqual(info.dnsServers, servers)
        }
        info.readDNS(setup: nil, state: ["ServerAddresses": servers])
        XCTAssertEqual(info.verificationMismatch(manual), "applied DNS settings")
    }

    func testAutomaticDNSWaitsForOverrideToClear() {
        var info = leased
        XCTAssertEqual(info.dnsServers, ["10.0.0.1"])
        info.readDNS(setup: ["ServerAddresses": ["8.8.8.8"]], state: nil)
        XCTAssertFalse(info.matches(profile))
        info.readDNS(setup: nil, state: nil)
        XCTAssertTrue(info.matches(profile))
    }

    func testManualRequiresModeAndLiveValues() {
        var info = leased
        let manual = Profile(name: "Office", useDHCP: false, ipAddress: info.ipAddress,
                             subnetMask: info.subnetMask, gateway: info.gateway)
        XCTAssertFalse(info.matches(manual))
        info.configuredMethod = "Manual"
        XCTAssertTrue(info.matches(manual))
        info.gateway = "10.0.0.3"
        XCTAssertFalse(info.matches(manual))
    }

    @MainActor
    func testDelayedLeaseAndTimeout() async throws {
        var reads = 0
        let success = try await ProfileVerification.applyAndVerify(profile, apply: {}, wait: {}) {
            reads += 1
            return reads == 3 ? self.leased : nil
        }
        XCTAssertTrue(success)
        XCTAssertEqual(reads, 3)
        reads = 0
        let timeout = try await ProfileVerification.applyAndVerify(profile, apply: {}, wait: {}) {
            reads += 1
            return NetworkInfo(service: "Wi-Fi")
        }
        XCTAssertFalse(timeout)
        XCTAssertEqual(reads, 8)
    }

    @MainActor
    func testAuthorizationCancellationSkipsVerification() async throws {
        do {
            _ = try await ProfileVerification.applyAndVerify(profile, apply: {
                throw NetworkClientError.authorizationDenied
            }, wait: { XCTFail() }, refresh: { XCTFail(); return nil })
            XCTFail("Expected authorization error")
        } catch NetworkClientError.authorizationDenied {}
    }
}
