import Foundation

public struct DNSBenchmarkResult: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let address: String
    public let averageLatencyMilliseconds: Double?
    public let successfulQueries: Int

    public init(id: String, name: String, address: String, averageLatencyMilliseconds: Double?, successfulQueries: Int) {
        self.id = id
        self.name = name
        self.address = address
        self.averageLatencyMilliseconds = averageLatencyMilliseconds
        self.successfulQueries = successfulQueries
    }
}

public enum DNSBenchmarkClient {
    private struct Resolver {
        let id: String
        let name: String
        let address: String
        let endpoint: URL
    }

    private static let resolvers = [
        Resolver(id: "cloudflare", name: "Cloudflare", address: "1.1.1.1", endpoint: URL(string: "https://cloudflare-dns.com/dns-query")!),
        Resolver(id: "google", name: "Google", address: "8.8.8.8", endpoint: URL(string: "https://dns.google/dns-query")!),
        Resolver(id: "quad9", name: "Quad9", address: "9.9.9.9", endpoint: URL(string: "https://dns.quad9.net/dns-query")!)
    ]

    public static func run(queryCount: Int = 3) async -> [DNSBenchmarkResult] {
        let count = max(queryCount, 1)
        var results: [DNSBenchmarkResult] = []

        for resolver in resolvers {
            var timings: [Double] = []
            for _ in 0..<count {
                if Task.isCancelled { return [] }
                if let milliseconds = try? await query(resolver) {
                    timings.append(milliseconds)
                }
            }
            if Task.isCancelled { return [] }
            let average = timings.isEmpty ? nil : timings.reduce(0, +) / Double(timings.count)
            results.append(DNSBenchmarkResult(
                id: resolver.id,
                name: resolver.name,
                address: resolver.address,
                averageLatencyMilliseconds: average,
                successfulQueries: timings.count
            ))
        }

        return results.sorted {
            switch ($0.averageLatencyMilliseconds, $1.averageLatencyMilliseconds) {
            case let (left?, right?): left < right
            case (_?, nil): true
            case (nil, _?): false
            case (nil, nil): $0.name < $1.name
            }
        }
    }

    private static func query(_ resolver: Resolver) async throws -> Double {
        let requestID = UInt16.random(in: .min ... .max)
        let packet = makeQueryPacket(id: requestID)
        var request = URLRequest(url: resolver.endpoint, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.httpBody = packet
        request.setValue("application/dns-message", forHTTPHeaderField: "Content-Type")
        request.setValue("application/dns-message", forHTTPHeaderField: "Accept")

        let start = Date()
        let (responseData, response) = try await URLSession.shared.data(for: request)
        let elapsed = Date().timeIntervalSince(start) * 1_000

        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              http.mimeType?.lowercased() == "application/dns-message",
              responseData.count >= 12,
              responseData[0] == packet[0], responseData[1] == packet[1],
              responseData[2] & 0x80 != 0,
              responseData[3] & 0x0f == 0,
              responseData[6] != 0 || responseData[7] != 0 else {
            throw NetworkMeasurementError.invalidDNSResponse
        }
        return elapsed
    }

    private static func makeQueryPacket(id: UInt16) -> Data {
        var packet = Data()
        packet.append(UInt8(id >> 8))
        packet.append(UInt8(id & 0xff))
        packet.append(contentsOf: [0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
        for label in "example.com".split(separator: ".") {
            packet.append(UInt8(label.utf8.count))
            packet.append(contentsOf: label.utf8)
        }
        packet.append(contentsOf: [0x00, 0x00, 0x01, 0x00, 0x01])
        return packet
    }
}
