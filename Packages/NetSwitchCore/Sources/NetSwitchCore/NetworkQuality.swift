import Foundation

/// Computer-readable output from the macOS networkQuality tool.
public struct NetworkQuality: Decodable, Sendable {
    private let dl_throughput: Double
    private let ul_throughput: Double
    private let dl_bytes_transferred: Int
    private let ul_bytes_transferred: Int
    public let responsiveness: Double
    public let base_rtt: Double
    public var downloadMbps: Double { dl_throughput / 1_000_000 }
    public var uploadMbps: Double { ul_throughput / 1_000_000 }
    public var bytes: Int { dl_bytes_transferred + ul_bytes_transferred }

    enum Failure: LocalizedError {
        case incomplete
        var errorDescription: String? {
            "Apple Network Quality could not complete the test. Check your connection or try Quick Test."
        }
    }

    static func parse(_ data: Data) throws -> Self {
        guard let result = try? JSONDecoder().decode(Self.self, from: data),
              result.downloadMbps > 0, result.uploadMbps > 0,
              result.base_rtt >= 0, result.responsiveness > 0,
              result.dl_bytes_transferred >= 0, result.ul_bytes_transferred >= 0,
              result.dl_bytes_transferred <= Int.max - result.ul_bytes_transferred
        else { throw Failure.incomplete }
        return result
    }

    public static func measure() async throws -> Self {
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
        process.arguments = ["-c", "-M", "20"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        return try await withTaskCancellationHandler {
            let data = try output.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            try Task.checkCancellation()
            guard process.terminationStatus == 0 else { throw Failure.incomplete }
            return try parse(data)
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
