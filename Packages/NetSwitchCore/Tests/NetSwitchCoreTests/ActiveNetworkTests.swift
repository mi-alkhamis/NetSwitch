import XCTest
@testable import NetSwitchCore

final class ActiveNetworkTests: XCTestCase {
    private let wired = NetworkInfo(service: "Dock", ipAddress: "10.0.0.2",
                                    gateway: "10.0.0.1", dnsServers: ["10.0.0.53"])
    private var wireless: NetworkInfo {
        var info = NetworkInfo(service: "Office Radio", ssid: "Guest", ipAddress: "192.168.1.2",
                               gateway: "192.168.1.1", dnsServers: ["192.168.1.53"])
        info.wifi = WiFiStatus(ssid: info.ssid, signalStrength: -60, encryption: "WPA3")
        return info
    }

    private func select(_ primary: String?, _ services: [NetworkInfo]) -> NetworkInfo {
        NetworkClient.selectActive(primaryID: primary, services: services, id: { $0.service }, read: { $0 })
    }

    func testEthernetAlone() {
        let info = select("Dock", [wired])
        XCTAssertTrue(info.isConnected)
        XCTAssertEqual(info.connectionName, "Dock")
        XCTAssertNil(info.wifi)
    }

    func testRenamedWiFiServiceUsesVisibleSSID() {
        let info = select("Office Radio", [wireless])
        XCTAssertEqual(info.connectionName, "Guest")
        XCTAssertEqual(info.wifi?.encryption, "WPA3")
    }

    func testHiddenSSIDAndDeniedLocationKeepServiceConnected() {
        for name in ["", "  "] {
            var info = wireless
            info.ssid = name
            info.wifi = WiFiStatus(ssid: name)
            XCTAssertTrue(info.isConnected)
            XCTAssertEqual(info.connectionName, "Office Radio")
        }
    }

    func testPrimaryRouteKeepsAddressGatewayDNSAndRadioTogether() {
        XCTAssertEqual(select("Dock", [wireless, wired]), wired)
        XCTAssertEqual(select("Office Radio", [wired, wireless]), wireless)
    }

    func testDisabledWiFiFallsBackToLocalEthernetWithoutGateway() {
        var local = wired
        local.gateway = "—"
        let disabled = NetworkInfo(service: "Office Radio")
        XCTAssertEqual(select("Office Radio", [disabled, local]), local)
        XCTAssertEqual(select(nil, [disabled, local]), local)
    }

    func testOfflineClearsStaleRadioAndDNS() {
        for address in ["—", "", "0.0.0.0", "169.254.1.3", "127.0.0.1"] {
            var stale = wireless
            stale.ipAddress = address
            let info = select(nil, [stale])
            XCTAssertFalse(info.isConnected)
            XCTAssertEqual(info, NetworkInfo(service: ""))
        }
        XCTAssertFalse(select(nil, []).isConnected)
    }
}
