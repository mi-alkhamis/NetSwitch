import XCTest
@testable import NetSwitchCore

final class NetworkConfigurationTests: XCTestCase {
    func testStaticAndDHCPPreserveClientIDAndUnrelatedKeys() {
        let original: [String: Any] = [
            "ConfigMethod": "DHCP", "DHCPClientID": "office", "Other": ["flag": true]
        ]
        let manual = Profile(name: "Office", useDHCP: false, ipAddress: "10.0.0.42",
                             subnetMask: "255.255.255.0", gateway: "10.0.0.1")
        let settings = NetworkClient.ipv4Configuration(original, for: manual)
        var expected = original
        expected["ConfigMethod"] = "Manual"
        expected["Addresses"] = ["10.0.0.42"]
        expected["SubnetMasks"] = ["255.255.255.0"]
        expected["Router"] = "10.0.0.1"
        XCTAssertEqual(settings as NSDictionary, expected as NSDictionary)
        let restored = NetworkClient.ipv4Configuration(settings, for: Profile(name: "Auto"))
        XCTAssertEqual(restored as NSDictionary, original as NSDictionary)
    }

    func testDNSReplacementAndClearingPreserveSearchSettings() {
        let automatic: [String: Any] = ["SearchDomains": ["office.example"], "SearchOrder": 100]
        var original = automatic
        original["ServerAddresses"] = ["192.0.2.1"]
        let servers = ["192.0.2.3", "192.0.2.2"]
        let updated = NetworkClient.dnsConfiguration(original, servers: servers)
        var expected = automatic
        expected["ServerAddresses"] = servers
        XCTAssertEqual(updated as NSDictionary, expected as NSDictionary)
        XCTAssertEqual(NetworkClient.dnsConfiguration(updated, servers: []) as NSDictionary,
                       automatic as NSDictionary)
        XCTAssertTrue(NetworkClient.dnsConfiguration([:], servers: []).isEmpty)
    }

    func testFailedCommitSkipsActivation() {
        XCTAssertThrowsError(try NetworkClient.commitChanges(commit: { false }, apply: {
            XCTFail("Activation must wait for a successful commit")
            return true
        })) { error in
            guard case NetworkClientError.preferencesCommitFailed = error else { return XCTFail("\(error)") }
        }
    }

    func testActivationFailureAfterCommitHasDistinctError() {
        var committed = false
        XCTAssertThrowsError(try NetworkClient.commitChanges(commit: {
            committed = true
            return true
        }, apply: {
            XCTAssertTrue(committed)
            return false
        })) { error in
            guard case NetworkClientError.preferencesApplyFailed = error else { return XCTFail("\(error)") }
        }
    }
}
