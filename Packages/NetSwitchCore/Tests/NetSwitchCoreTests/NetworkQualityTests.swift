import XCTest
@testable import NetSwitchCore

final class NetworkQualityTests: XCTestCase {
    private let report = """
    {"dl_throughput":4414667,"ul_throughput":25150298,"base_rtt":281.36,
     "responsiveness":164.01,"dl_bytes_transferred":3099726,"ul_bytes_transferred":6815744}
    """

    func testCapacityAndResponsivenessHaveSeparateUnits() throws {
        let result = try NetworkQuality.parse(Data(report.utf8))
        XCTAssertEqual(result.downloadMbps, 4.414667, accuracy: 0.000001)
        XCTAssertEqual(result.uploadMbps, 25.150298, accuracy: 0.000001)
        XCTAssertEqual(result.base_rtt, 281.36)
        XCTAssertEqual(result.responsiveness, 164.01)
        XCTAssertEqual(result.bytes, 9_915_470)
    }

    func testInvalidReportsCannotProduceResults() {
        for text in ["{}", "error", report.replacingOccurrences(of: "164.01", with: "0"),
                     report.replacingOccurrences(of: "3099726", with: "-1"),
                     report.replacingOccurrences(of: "6815744", with: String(Int.max))] {
            XCTAssertThrowsError(try NetworkQuality.parse(Data(text.utf8)))
        }
    }

    func testCancelledBeforeStart() async throws {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await NetworkQuality.measure()
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled test returned a result")
        } catch is CancellationError {}
    }
}
