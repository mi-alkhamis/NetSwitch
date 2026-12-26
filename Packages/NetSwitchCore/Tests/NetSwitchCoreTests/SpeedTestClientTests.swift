import XCTest
@testable import NetSwitchCore

final class SpeedTestClientTests: XCTestCase {
    private func client(_ body: Data, status: Int = 200) -> SpeedTestClient {
        SpeedTestClient { request in
            XCTAssertTrue((1...20).contains(request.timeoutInterval))
            return (body, HTTPURLResponse(url: request.url!, statusCode: status,
                                          httpVersion: nil, headerFields: nil)!)
        }
    }

    func testInvalidDirectoryAndStatusAreRejected() async {
        for mock in [client(Data("invalid".utf8)), client(Data("[]".utf8)), client(Data(), status: 503)] {
            do {
                _ = try await mock.availableServers()
                XCTFail("Expected directory error")
            } catch { XCTAssertTrue(error is NetworkMeasurementError) }
        }
    }

    func testDiscoveryValidatesAllEndpointsAndDeduplicates() async throws {
        func server(_ id: String, upload: String) -> SpeedTestServer {
            SpeedTestServer(id: id, name: "Test", server: "//example.invalid", dlURL: "down",
                            ulURL: upload, pingURL: "ping", getIpURL: "ip")
        }
        let good = server("1", upload: "up")
        let data = try JSONEncoder().encode([good, good, server("2", upload: "https://other.invalid/up")])
        let servers = try await client(data).availableServers()
        XCTAssertEqual(servers, [.cloudflare, good])
    }

    func testPublicAddressValidation() async throws {
        for ip in ["192.0.2.1", "2001:db8::1"] {
            let data = Data("h=speed.cloudflare.com\nip=\(ip)\n".utf8)
            let address = try await client(data).publicIPAddress()
            XCTAssertEqual(address, ip)
        }
        do {
            _ = try await client(Data("ip=bad".utf8)).publicIPAddress()
            XCTFail("Expected invalid IP rejection")
        } catch NetworkMeasurementError.publicIPUnavailable {}
    }

    func testIncompleteDownloadRejected() async throws {
        do {
            _ = try await client(Data("error".utf8)).measureDownload()
            XCTFail("Expected short response rejection")
        } catch NetworkMeasurementError.speedTestRejected {}
    }

    func testTimeoutPropagates() async throws {
        let mock = SpeedTestClient { request in
            XCTAssertEqual(request.timeoutInterval, 8)
            throw URLError(.timedOut)
        }
        do {
            _ = try await mock.availableServers()
            XCTFail("Expected timeout")
        } catch let error as URLError { XCTAssertEqual(error.code, .timedOut) }
    }

    func testCancellationDuringTransferStopsFurtherChunks() async throws {
        let started = expectation(description: "First request")
        started.assertForOverFulfill = true
        let mock = SpeedTestClient { _ in
            started.fulfill()
            try await Task.sleep(nanoseconds: 5_000_000_000)
            throw URLError(.timedOut)
        }
        let task = Task { try await mock.measureUpload() }
        await fulfillment(of: [started], timeout: 2)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
    }

    func testRecommendationOnlyProbesSixServers() async {
        let requests = expectation(description: "Six probes")
        requests.expectedFulfillmentCount = 6
        requests.assertForOverFulfill = true
        let mock = SpeedTestClient { request in
            requests.fulfill()
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200,
                                             httpVersion: nil, headerFields: nil)!)
        }
        let servers = (1...30).map {
            SpeedTestServer(id: String($0), name: "Test", server: "//example.invalid",
                            dlURL: "down", ulURL: "up", pingURL: "ping", getIpURL: "ip")
        }
        let best = await mock.recommendServer(from: servers)
        XCTAssertNotNil(best)
        await fulfillment(of: [requests], timeout: 1)
    }

    private actor Attempts {
        private(set) var count = 0
        func next() -> Int {
            count += 1
            return count
        }
    }

    func testTransientTLSFailureRetriesGETOnceOverHTTPS() async throws {
        let attempts = Attempts()
        let mock = SpeedTestClient { request in
            XCTAssertEqual(request.url?.scheme, "https")
            if await attempts.next() == 1 { throw URLError(.secureConnectionFailed) }
            return (Data("ip=192.0.2.1".utf8),
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let ip = try await mock.publicIPAddress()
        XCTAssertEqual(ip, "192.0.2.1")
        let count = await attempts.count
        XCTAssertEqual(count, 2)
    }

    func testPersistentTLSFailureNamesServerAndStops() async throws {
        let attempts = Attempts()
        let mock = SpeedTestClient { _ in
            _ = await attempts.next()
            throw URLError(.secureConnectionFailed)
        }
        do {
            _ = try await mock.availableServers()
            XCTFail("Expected TLS failure")
        } catch let NetworkMeasurementError.tlsFailed(host, code) {
            XCTAssertEqual(host, "librespeed.org")
            XCTAssertEqual(code, -1200)
        }
        let count = await attempts.count
        XCTAssertEqual(count, 2)
    }

    func testUntrustedCertificateAndUploadAreNeverRetried() async throws {
        for failure in [URLError.Code.serverCertificateUntrusted, .secureConnectionFailed] {
            let attempts = Attempts()
            let mock = SpeedTestClient { _ in
                _ = await attempts.next()
                throw URLError(failure)
            }
            do {
                if failure == .serverCertificateUntrusted {
                    _ = try await mock.measureDownload()
                } else {
                    _ = try await mock.measureUpload()
                }
                XCTFail("Expected TLS failure")
            } catch let NetworkMeasurementError.tlsFailed(host, code) {
                XCTAssertEqual(host, "speed.cloudflare.com")
                XCTAssertEqual(code, failure.rawValue)
            }
            let count = await attempts.count
            XCTAssertEqual(count, 1)
        }
    }
}
