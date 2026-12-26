import Foundation
import Network

public struct SpeedTestServer: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let server: String
    public let dlURL: String
    public let ulURL: String
    public let pingURL: String
    public let getIpURL: String

    public var isCloudflare: Bool { id == Self.cloudflareID }

    public var location: String {
        guard !isCloudflare else { return "Automatic Cloudflare edge" }
        return name.components(separatedBy: " (").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? name
    }

    public static let cloudflareID = "cloudflare-auto"
    public static let cloudflare = SpeedTestServer(
        id: cloudflareID,
        name: "Cloudflare (automatic)",
        server: "https://speed.cloudflare.com/",
        dlURL: "__down",
        ulURL: "__up",
        pingURL: "__down",
        getIpURL: "cdn-cgi/trace"
    )

    public init(id: String, name: String, server: String, dlURL: String, ulURL: String, pingURL: String, getIpURL: String) {
        self.id = id
        self.name = name
        self.server = server
        self.dlURL = dlURL
        self.ulURL = ulURL
        self.pingURL = pingURL
        self.getIpURL = getIpURL
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, server, dlURL, ulURL, pingURL, getIpURL
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let stringID = try? values.decode(String.self, forKey: .id) {
            id = stringID
        } else {
            id = String(try values.decode(Int.self, forKey: .id))
        }
        name = try values.decode(String.self, forKey: .name)
        server = try values.decode(String.self, forKey: .server)
        dlURL = try values.decode(String.self, forKey: .dlURL)
        ulURL = try values.decode(String.self, forKey: .ulURL)
        pingURL = try values.decode(String.self, forKey: .pingURL)
        getIpURL = try values.decode(String.self, forKey: .getIpURL)
    }

    func endpoint(_ path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        let rawBaseString = server.hasPrefix("//") ? "https:\(server)" : server
        let baseString = rawBaseString.hasSuffix("/") ? rawBaseString : rawBaseString + "/"
        guard !path.isEmpty, let baseURL = URL(string: baseString), baseURL.host?.isEmpty == false, baseURL.scheme?.lowercased() == "https",
              let url = URL(string: path, relativeTo: baseURL)?.absoluteURL,
              url.scheme?.lowercased() == "https", url.host == baseURL.host, url.port == baseURL.port,
              url.user == nil, url.password == nil,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            throw NetworkMeasurementError.speedTestRejected
        }
        components.queryItems = (components.queryItems ?? []) + queryItems
        guard let endpoint = components.url else { throw NetworkMeasurementError.speedTestRejected }
        return endpoint
    }
}

public struct SpeedTestMeasurement: Equatable, Sendable {
    public let megabitsPerSecond: Double
    public let transferredBytes: Int

    public init(megabitsPerSecond: Double, transferredBytes: Int) {
        self.megabitsPerSecond = megabitsPerSecond
        self.transferredBytes = transferredBytes
    }
}

public struct SpeedTestLatency: Equatable, Sendable {
    public let pingMilliseconds: Double
    public let jitterMilliseconds: Double
    public let serverName: String
    public let serverLocation: String
    public let serverRequestID: String?

    public init(pingMilliseconds: Double, jitterMilliseconds: Double, serverName: String, serverLocation: String, serverRequestID: String? = nil) {
        self.pingMilliseconds = pingMilliseconds
        self.jitterMilliseconds = jitterMilliseconds
        self.serverName = serverName
        self.serverLocation = serverLocation
        self.serverRequestID = serverRequestID
    }
}

public struct SpeedTestServerRecommendation: Sendable {
    public let server: SpeedTestServer
    public let latency: SpeedTestLatency

    public init(server: SpeedTestServer, latency: SpeedTestLatency) {
        self.server = server
        self.latency = latency
    }
}

public struct SpeedTestClient: Sendable {
    private let transport: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public init(session: URLSession = SpeedTestClient.session) {
        transport = { try await session.data(for: $0) }
    }

    init(transport: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)) {
        self.transport = transport
    }

    public static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 30
        config.urlCache = nil
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()

    private func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            do {
                return try await transport(request)
            } catch let error as URLError where error.code == .secureConnectionFailed && request.httpMethod == "GET" {
                // Retry a transient handshake failure once, with the same HTTPS trust policy.
                try await Task.sleep(nanoseconds: 300_000_000)
                return try await transport(request)
            }
        } catch let error as URLError {
            try Task.checkCancellation()
            switch error.code {
            case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
                 .clientCertificateRejected, .clientCertificateRequired:
                let host = error.failingURL?.host ?? request.url?.host ?? "the server"
                throw NetworkMeasurementError.tlsFailed(host: host, code: error.errorCode)
            default:
                throw error
            }
        }
    }

    private func fetch(_ request: URLRequest, limit: Int) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        let (data, response) = try await send(request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              data.count <= limit else { throw NetworkMeasurementError.speedTestRejected }
        return (data, http)
    }

    private static let downloadBytes = 10_000_000
    private static let uploadBytes = 2_000_000
    private static let serverListURL = URL(string: "https://librespeed.org/backend-servers/servers.php")!

    public func availableServers() async throws -> [SpeedTestServer] {
        let request = URLRequest(url: Self.serverListURL, timeoutInterval: 8)
        let (data, _) = try await fetch(request, limit: 512_000)
        guard let servers = try? JSONDecoder().decode([SpeedTestServer].self, from: data) else {
            throw NetworkMeasurementError.discoveryFailed
        }
        var ids: Set<String> = [SpeedTestServer.cloudflareID, "auto"]
        let valid = servers.filter { server in
            !server.id.isEmpty && !server.name.isEmpty &&
            [server.pingURL, server.dlURL, server.ulURL].allSatisfy { (try? server.endpoint($0)) != nil }
                && ids.insert(server.id).inserted
        }
        guard !valid.isEmpty else { throw NetworkMeasurementError.discoveryFailed }
        return [.cloudflare] + valid.prefix(100)
    }

    public func recommendServer(from servers: [SpeedTestServer]) async -> SpeedTestServerRecommendation? {
        await withTaskGroup(of: SpeedTestServerRecommendation?.self) { group in
            for server in servers.prefix(6) {
                guard !Task.isCancelled else { break }
                group.addTask {
                    guard let latency = try? await self.measurePingAndJitter(server: server, sampleCount: 1) else { return nil }
                    return SpeedTestServerRecommendation(server: server, latency: latency)
                }
            }
            var best: SpeedTestServerRecommendation?
            for await candidate in group {
                guard let candidate else { continue }
                if best == nil || candidate.latency.pingMilliseconds < best!.latency.pingMilliseconds {
                    best = candidate
                }
            }
            return best
        }
    }

    public func publicIPAddress() async throws -> String {
        let url = try SpeedTestServer.cloudflare.endpoint(SpeedTestServer.cloudflare.getIpURL)
        let (data, _) = try await fetch(URLRequest(url: url, timeoutInterval: 6), limit: 32_768)
        guard let line = String(data: data, encoding: .utf8)?.split(whereSeparator: \.isNewline)
            .first(where: { $0.hasPrefix("ip=") }) else {
            throw NetworkMeasurementError.publicIPUnavailable
        }
        let address = String(line.dropFirst(3))
        guard IPv4Address(address) != nil || IPv6Address(address) != nil else {
            throw NetworkMeasurementError.publicIPUnavailable
        }
        return address
    }

    public func measurePingAndJitter(
        server: SpeedTestServer = .cloudflare,
        sampleCount: Int = 6
    ) async throws -> SpeedTestLatency {
        if server.isCloudflare { return try await measureCloudflarePingAndJitter(sampleCount: sampleCount) }

        var samples: [Double] = []
        for _ in 0..<min(max(sampleCount, 1), 10) {
            try Task.checkCancellation()
            let requestURL = try server.endpoint(
                server.pingURL,
                queryItems: [URLQueryItem(name: "r", value: UUID().uuidString)]
            )
            var request = URLRequest(url: requestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
            request.httpMethod = "GET"
            let start = Date()
            _ = try await fetch(request, limit: 32_768)
            let elapsed = Date().timeIntervalSince(start) * 1_000
            samples.append(elapsed)
        }
        let ping = samples.reduce(0, +) / Double(samples.count)
        let differences = zip(samples, samples.dropFirst()).map { abs($0 - $1) }
        let jitter = differences.reduce(0, +) / Double(max(differences.count, 1))
        return SpeedTestLatency(
            pingMilliseconds: ping,
            jitterMilliseconds: jitter,
            serverName: server.name,
            serverLocation: server.location
        )
    }

    private func measureCloudflarePingAndJitter(sampleCount: Int) async throws -> SpeedTestLatency {
        var samples: [Double] = []
        var serverLocation = "Unknown"
        var serverID: String?
        let measuredSampleCount = min(max(sampleCount, 1), 10)

        for sampleIndex in 0...measuredSampleCount {
            try Task.checkCancellation()
            var components = URLComponents(string: "https://speed.cloudflare.com/__down")!
            components.queryItems = [
                URLQueryItem(name: "bytes", value: "0"),
                URLQueryItem(name: "cb", value: UUID().uuidString)
            ]
            var request = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
            request.httpMethod = "GET"
            let start = Date()
            let (_, http) = try await fetch(request, limit: 32_768)
            let elapsed = Date().timeIntervalSince(start) * 1_000
            if sampleIndex > 0 { samples.append(elapsed) }
            if let ray = http.value(forHTTPHeaderField: "cf-ray"),
               let location = ray.split(separator: "-").last {
                serverLocation = String(location)
                serverID = ray
            }
        }

        let ping = samples.reduce(0, +) / Double(samples.count)
        let differences = zip(samples, samples.dropFirst()).map { abs($0 - $1) }
        let jitter = differences.reduce(0, +) / Double(max(differences.count, 1))
        return SpeedTestLatency(
            pingMilliseconds: ping,
            jitterMilliseconds: jitter,
            serverName: "speed.cloudflare.com",
            serverLocation: serverLocation,
            serverRequestID: serverID
        )
    }

    public func measureDownload(
        server: SpeedTestServer = .cloudflare,
        onSample: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws -> SpeedTestMeasurement {
        try await measureChunks(totalBytes: Self.downloadBytes, chunkBytes: 1_000_000, direction: .download, server: server, onSample: onSample)
    }

    public func measureUpload(
        server: SpeedTestServer = .cloudflare,
        onSample: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws -> SpeedTestMeasurement {
        try await measureChunks(totalBytes: Self.uploadBytes, chunkBytes: 500_000, direction: .upload, server: server, onSample: onSample)
    }

    private enum TransferDirection { case download, upload }

    private func measureChunks(
        totalBytes: Int,
        chunkBytes: Int,
        direction: TransferDirection,
        server: SpeedTestServer,
        onSample: @escaping @MainActor @Sendable (Double) -> Void
    ) async throws -> SpeedTestMeasurement {
        var transferredBytes = 0
        var measuredDuration = 0.0
        let chunkCount = Int(ceil(Double(totalBytes) / Double(chunkBytes)))

        for _ in 0..<chunkCount {
            try Task.checkCancellation()
            let byteCount = min(chunkBytes, totalBytes - transferredBytes)
            let path = direction == .download ? server.dlURL : server.ulURL
            let queryItems: [URLQueryItem]
            if server.isCloudflare {
                queryItems = [
                    URLQueryItem(name: "bytes", value: String(byteCount)),
                    URLQueryItem(name: "cb", value: UUID().uuidString)
                ]
            } else if direction == .download {
                queryItems = [
                    URLQueryItem(name: "ckSize", value: String(max(1, Int(ceil(Double(byteCount) / 1_000_000))))),
                    URLQueryItem(name: "r", value: UUID().uuidString)
                ]
            } else {
                queryItems = [URLQueryItem(name: "r", value: UUID().uuidString)]
            }

            var request = URLRequest(
                url: try server.endpoint(path, queryItems: queryItems),
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: 20
            )
            request.httpMethod = direction == .download ? "GET" : "POST"
            if direction == .upload {
                request.httpBody = Data(repeating: 0x4E, count: byteCount)
                if server.isCloudflare {
                    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                }
            }

            let start = Date()
            let (responseData, _) = try await fetch(request, limit: direction == .download ? 1_100_000 : 32_768)
            let duration = max(Date().timeIntervalSince(start), 0.001)
            if direction == .download && responseData.count != byteCount && (server.isCloudflare || responseData.count != 1_048_576) {
                throw NetworkMeasurementError.speedTestRejected
            }
            let actualBytes = direction == .upload ? byteCount : responseData.count
            guard actualBytes > 0 else { throw NetworkMeasurementError.speedTestRejected }
            transferredBytes += actualBytes
            measuredDuration += duration
            await onSample(Double(actualBytes) * 8 / duration / 1_000_000)
        }

        return SpeedTestMeasurement(
            megabitsPerSecond: Double(transferredBytes) * 8 / max(measuredDuration, 0.001) / 1_000_000,
            transferredBytes: transferredBytes
        )
    }
}

public enum NetworkMeasurementError: LocalizedError {
    case tlsFailed(host: String, code: Int)
    case discoveryFailed
    case speedTestRejected
    case invalidDNSResponse
    case publicIPUnavailable

    public var errorDescription: String? {
        switch self {
        case let .tlsFailed(host, code):
            "Could not establish a secure connection to \(host) (TLS \(code))."
        case .discoveryFailed: "Could not load additional servers. Try again or select Cloudflare."
        case .speedTestRejected: "The speed test service did not accept the request. Please try again."
        case .invalidDNSResponse: "A DNS provider returned an invalid response."
        case .publicIPUnavailable: "The public IP address could not be read from the speed test service."
        }
    }
}
