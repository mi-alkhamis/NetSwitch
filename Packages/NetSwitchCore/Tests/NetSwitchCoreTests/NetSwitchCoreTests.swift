import XCTest
@testable import NetSwitchCore

final class NetSwitchCoreTests: XCTestCase {

    // MARK: - ProfileValidator

    func testValidDHCPProfilePasses() throws {
        let profile = Profile(name: "Home", useDHCP: true)
        try ProfileValidator.validate(profile)
    }

    func testValidStaticProfilePasses() throws {
        let profile = Profile(
            name: "Office", useDHCP: false,
            ipAddress: "10.0.1.50", subnetMask: "255.255.255.0", gateway: "10.0.1.1"
        )
        try ProfileValidator.validate(profile)
    }

    func testEmptyNameFails() {
        var profile = Profile(name: "Home", useDHCP: true)
        profile.name = ""
        XCTAssertThrowsError(try ProfileValidator.validate(profile))
    }

    func testEmptyServiceFails() {
        var profile = Profile(name: "Home", useDHCP: true)
        profile.service = ""
        XCTAssertThrowsError(try ProfileValidator.validate(profile))
    }

    func testStaticMissingIPFails() {
        let profile = Profile(name: "Home", useDHCP: false, ipAddress: "", subnetMask: "255.255.255.0", gateway: "10.0.1.1")
        XCTAssertThrowsError(try ProfileValidator.validate(profile))
    }

    func testStaticMissingSubnetFails() {
        let profile = Profile(name: "Home", useDHCP: false, ipAddress: "10.0.1.50", subnetMask: "", gateway: "10.0.1.1")
        XCTAssertThrowsError(try ProfileValidator.validate(profile))
    }

    func testStaticMissingGatewayFails() {
        let profile = Profile(name: "Home", useDHCP: false, ipAddress: "10.0.1.50", subnetMask: "255.255.255.0", gateway: "")
        XCTAssertThrowsError(try ProfileValidator.validate(profile))
    }

    func testInvalidIPFails() {
        var profile = Profile(name: "Home", useDHCP: true)
        profile.ipAddress = "not-an-ip"
        XCTAssertThrowsError(try ProfileValidator.validate(profile))
    }

    func testInvalidDNSFails() {
        var profile = Profile(name: "Home", useDHCP: true, dnsServers: ["8.8.8.8", "bad"])
        XCTAssertThrowsError(try ProfileValidator.validate(profile))
    }

    func testValidDNSPasses() throws {
        var profile = Profile(name: "Home", useDHCP: true)
        profile.dnsServers = ["8.8.8.8", "1.1.1.1"]
        try ProfileValidator.validate(profile)
    }

    func testIPv4Validation() {
        XCTAssertTrue(ProfileValidator.isIPv4("8.8.8.8"))
        XCTAssertTrue(ProfileValidator.isIPv4("1.1.1.1"))
        XCTAssertTrue(ProfileValidator.isIPv4("10.0.1.50"))
        XCTAssertFalse(ProfileValidator.isIPv4("not-an-ip"))
        XCTAssertFalse(ProfileValidator.isIPv4("256.0.0.1"))
        XCTAssertFalse(ProfileValidator.isIPv4(""))
        XCTAssertFalse(ProfileValidator.isIPv4("::1"))
        XCTAssertFalse(ProfileValidator.isIPv4("010.0.0.1"))
        XCTAssertFalse(ProfileValidator.isIPv4("1.2.3.+4"))
    }

    func testSubnetMaskValidation() {
        XCTAssertTrue(ProfileValidator.isSubnetMask("255.255.255.0"))
        XCTAssertTrue(ProfileValidator.isSubnetMask("255.255.255.252"))
        XCTAssertFalse(ProfileValidator.isSubnetMask("255.0.255.0"))
        XCTAssertFalse(ProfileValidator.isSubnetMask("0.0.0.0"))
    }

    func testStaticProfileRejectsGatewayOutsideSubnet() {
        let profile = Profile(
            name: "Office", useDHCP: false,
            ipAddress: "10.0.1.50", subnetMask: "255.255.255.0", gateway: "10.0.2.1"
        )
        XCTAssertThrowsError(try ProfileValidator.validate(profile))
    }

    func testStaticProfileRejectsNoncontiguousSubnetMask() {
        let profile = Profile(
            name: "Office", useDHCP: false,
            ipAddress: "10.0.1.50", subnetMask: "255.0.255.0", gateway: "10.0.1.1"
        )
        XCTAssertThrowsError(try ProfileValidator.validate(profile))
    }

    // MARK: - ProfileStore

    private var scratch: URL!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("NetSwitchCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let scratch {
            try? FileManager.default.removeItem(at: scratch)
        }
        scratch = nil
    }

    private func storeURL() -> URL { scratch.appendingPathComponent("profiles.json") }
    private func makeStore() throws -> ProfileStore { try ProfileStore(fileURL: storeURL()) }

    func testStorePersistsAndFindsCaseInsensitively() throws {
        let store = try makeStore()
        try store.add(Profile(name: "Home", dnsServers: ["1.1.1.1"]))
        XCTAssertEqual(store.find(name: "home")?.dnsServers, ["1.1.1.1"])
    }

    func testStoreRoundTripsThroughDisk() throws {
        let fileURL = storeURL()
        let store = try ProfileStore(fileURL: fileURL)
        try store.add(
            Profile(
                name: "Office", service: "Ethernet", useDHCP: false,
                ipAddress: "10.0.1.50", subnetMask: "255.255.255.0", gateway: "10.0.1.1",
                dnsServers: ["9.9.9.9"]
            )
        )
        let reopened = try ProfileStore(fileURL: fileURL)
        XCTAssertEqual(reopened.profiles, store.profiles)
        XCTAssertEqual(reopened.profiles.first?.service, "Ethernet")
    }

    func testDeleteByIDRemovesOnlyTheTargetedProfile() throws {
        let store = try makeStore()
        let home = Profile(name: "Home", dnsServers: ["1.1.1.1"])
        let homeOffice = Profile(name: "Home Office", dnsServers: ["8.8.8.8"])
        try store.add(home)
        try store.add(homeOffice)
        try store.delete(id: homeOffice.id)
        XCTAssertEqual(store.profiles.map(\.id), [home.id])
    }

    func testDeleteByIDRejectsUnknownIdentifier() throws {
        let store = try makeStore()
        try store.add(Profile(name: "Home"))
        XCTAssertThrowsError(try store.delete(id: UUID()))
        XCTAssertEqual(store.profiles.count, 1)
    }

    func testDeleteByNameStillWorks() throws {
        let store = try makeStore()
        try store.add(Profile(name: "Home"))
        try store.add(Profile(name: "Office"))
        try store.delete(name: "home")
        XCTAssertEqual(store.profiles.map(\.name), ["Office"])
    }

    func testDuplicateNamesRejectedOnAdd() throws {
        let store = try makeStore()
        try store.add(Profile(name: "Home"))
        XCTAssertThrowsError(try store.add(Profile(name: "home")))
    }

    func testDuplicateNamesRejectedOnUpdate() throws {
        let store = try makeStore()
        try store.add(Profile(name: "Home"))
        var office = Profile(name: "Office")
        try store.add(office)
        office.name = "HOME"
        XCTAssertThrowsError(try store.update(office))
    }

    func testInMemoryStoreKeepsProfiles() throws {
        let store = ProfileStore.inMemory()
        XCTAssertFalse(store.isPersistent)
        try store.add(Profile(name: "Home"))
        try store.load()
        XCTAssertEqual(store.profiles.map(\.name), ["Home"])
    }

    func testStoreRejectsCorruptProfileFileWithoutOverwritingIt() throws {
        let fileURL = storeURL()
        let corruptData = Data("{not valid json".utf8)
        try corruptData.write(to: fileURL)

        XCTAssertThrowsError(try ProfileStore(fileURL: fileURL))
        XCTAssertEqual(try Data(contentsOf: fileURL), corruptData)
    }

    // MARK: - NetworkClient (reading, no privilege required)

    func testServicesCanBeRead() throws {
        let services = try NetworkClient.services()
        XCTAssertTrue(services.allSatisfy { !$0.isEmpty })
    }

    func testCurrentSSIDCanBeReadWithoutWiFiConnection() throws {
        let ssid = try NetworkClient.currentSSID(for: "Wi-Fi")
        XCTAssertTrue(ssid.isEmpty || !ssid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func testWiFiStatusReturnsStructure() {
        let status = NetworkClient.wifiStatus()
        // May be empty if no Wi-Fi interface, but must not crash.
        XCTAssertNotNil(status)
    }

    func testInfoReturnsNetworkInfo() throws {
        let services = try NetworkClient.services()
        guard let service = services.first else {
            throw XCTSkip("No network service is available on this machine.")
        }

        let info = try NetworkClient.info(for: service)
        XCTAssertEqual(info.service, service)
        XCTAssertFalse(info.dnsServers.contains { $0.isEmpty })
    }

    func testInfoForMissingServiceReturnsEmptyNetworkInfo() throws {
        let service = "NetSwitch test service that does not exist"
        let info = try NetworkClient.info(for: service)
        XCTAssertEqual(info.service, service)
        XCTAssertEqual(info.ipAddress, "—")
        XCTAssertEqual(info.subnetMask, "—")
        XCTAssertEqual(info.gateway, "—")
        XCTAssertTrue(info.dnsServers.isEmpty)
    }
}
