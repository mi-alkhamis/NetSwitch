import XCTest
@testable import NetSwitchCore

final class NetworkRollbackTests: XCTestCase {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let now = Date(timeIntervalSince1970: 1000)
    private var session: RollbackSession!
    private var before: NetworkSnapshot!
    private var after: NetworkSnapshot!

    override func setUpWithError() throws {
        before = try NetworkSnapshot(serviceID: "A", ipv4: ["ConfigMethod": "DHCP", "DHCPClientID": "office"],
                                     dns: ["SearchDomains": ["office.example"]], dnsEnabled: false)
        after = try NetworkSnapshot(serviceID: "A", ipv4: ["ConfigMethod": "Manual", "Addresses": ["10.0.0.2"]],
                                    dns: ["ServerAddresses": ["1.1.1.1"]], dnsEnabled: true)
        session = RollbackSession(file: file)
        try session.prepare(before: before, after: after, now: now)
    }

    override func tearDownWithError() throws {
        if session?.needsRecovery == true { try session.finish() }
    }

    func testKeepDisarmsRecovery() throws {
        try session.finish()
        XCTAssertFalse(RollbackSession(file: file).needsRecovery)
    }

    func testTimeoutRestoresPreviousValues() throws {
        XCTAssertEqual(session.secondsLeft(at: now), 30)
        XCTAssertEqual(session.secondsLeft(at: now.addingTimeInterval(29.8)), 1)
        XCTAssertEqual(session.secondsLeft(at: now.addingTimeInterval(30)), 0)
        var current = after!
        try session.recover(read: { current }, write: { current = $0 })
        XCTAssertEqual(current, before)
        XCTAssertFalse(session.needsRecovery)
    }

    func testQuitAndRelaunchRecoverFromDisk() throws {
        session = RollbackSession(file: file)
        XCTAssertTrue(session.needsRecovery)
        var current = after!
        try session.recover(read: { current }, write: { current = $0 })
        XCTAssertEqual(current, before)
        XCTAssertFalse(current.dnsEnabled)
        XCTAssertFalse(session.needsRecovery)
    }

    func testExternalEditPreventsRestore() throws {
        let changed = try NetworkSnapshot(serviceID: "A", ipv4: nil, dns: nil, dnsEnabled: true)
        XCTAssertThrowsError(try session.recover(read: { changed }, write: { _ in XCTFail() }))
        XCTAssertTrue(session.needsRecovery)
    }

    func testAuthorizationAndActivationFailuresAllowRetry() throws {
        var current = after!
        XCTAssertThrowsError(try session.recover(read: { current }, write: { _ in
            throw NetworkClientError.authorizationDenied
        }))
        XCTAssertTrue(session.needsRecovery)
        XCTAssertThrowsError(try session.recover(read: { current }, write: {
            current = $0
            throw NetworkClientError.preferencesApplyFailed
        }))
        XCTAssertTrue(session.needsRecovery)
        try session.recover(read: { current }, write: { current = $0 })
        XCTAssertFalse(session.needsRecovery)
    }

    func testReadbackMismatchRetainsBackup() {
        XCTAssertThrowsError(try session.recover(read: { self.after }, write: { _ in }))
        XCTAssertTrue(session.needsRecovery)
    }
}
