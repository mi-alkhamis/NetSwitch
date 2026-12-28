import Foundation
import Observation
import NetSwitchCore

struct SpeedTestDisplayResult: Identifiable, Codable {
    let id: UUID
    let downloadMbps: Double
    let uploadMbps: Double
    let pingMilliseconds: Double
    let jitterMilliseconds: Double?
    var responsiveness: Double? = nil
    let serverName: String
    let serverLocation: String
    let serverRequestID: String?
    let publicIPAddress: String
    let dataUsed: Int
    let testedAt: Date
    let profileName: String
    let networkName: String
}

@MainActor
@Observable
final class SpeedTestModel {
    private static let historyStorageKey = "netSwitch.speedTestHistory.v1"
    private static let serverKey = "netSwitch.speedTestServerID"
    private static let maximumHistoryCount = 100
    static let automaticServerID = "auto"

    enum Method: String, CaseIterable {
        case quick = "Quick Test"
        case apple = "Apple Network Quality"
    }

    private(set) var method: Method = .quick
    private let measureQuality: @Sendable () async throws -> NetworkQuality
    private let client: SpeedTestClient
    private let defaults: UserDefaults
    private var task: Task<Void, Never>?
    private(set) var preferredServerID: String
    private(set) var history: [SpeedTestDisplayResult]
    private(set) var isRunning = false
    private(set) var progress = ""
    private(set) var result: SpeedTestDisplayResult?
    private(set) var selectedHistoryID: UUID?
    private(set) var errorMessage: String?
    private(set) var downloadSamples: [Double] = []
    private(set) var uploadSamples: [Double] = []
    private(set) var currentLatency: SpeedTestLatency?
    private(set) var currentPublicIP: String?
    private(set) var speedTestServers: [SpeedTestServer] = [.cloudflare]
    private(set) var recommendedServer: SpeedTestServerRecommendation?
    private(set) var isLoadingServers = false

    init(client: SpeedTestClient = SpeedTestClient(), defaults: UserDefaults = .standard,
         measureQuality: @escaping @Sendable () async throws -> NetworkQuality = { try await NetworkQuality.measure() }) {
        self.measureQuality = measureQuality
        self.client = client
        self.defaults = defaults
        preferredServerID = defaults.string(forKey: Self.serverKey) ?? Self.automaticServerID
        if let data = defaults.data(forKey: Self.historyStorageKey),
           let saved = try? JSONDecoder().decode([SpeedTestDisplayResult].self, from: data) {
            history = Array(saved.prefix(Self.maximumHistoryCount))
        } else {
            history = []
        }
    }

    var selectedSpeedTestServer: SpeedTestServer? {
        if preferredServerID == Self.automaticServerID {
            return recommendedServer?.server ?? .cloudflare
        }
        return speedTestServers.first { $0.id == preferredServerID }
    }

    func selectMethod(_ method: Method) {
        guard task == nil else { return }
        self.method = method
        resetDisplay()
    }

    func selectServer(_ id: String) {
        guard task == nil else { return }
        preferredServerID = id
        defaults.set(id, forKey: Self.serverKey)
        resetDisplay()
    }

    func findServers() {
        guard task == nil else { return }
        isLoadingServers = true
        resetDisplay()
        task = Task {
            defer { finish() }
            do {
                let servers = try await client.availableServers()
                try Task.checkCancellation()
                let recommendation = await client.recommendServer(from: servers)
                try Task.checkCancellation()
                speedTestServers = servers
                recommendedServer = recommendation
                if selectedSpeedTestServer == nil {
                    errorMessage = "Your previous server is unavailable. Choose a server from the list."
                }
            } catch {
                guard !Task.isCancelled else { return }
                if case NetworkMeasurementError.tlsFailed = error {
                    errorMessage = "Server discovery failed. \(error.localizedDescription) Select Cloudflare to test without discovery."
                } else {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func resetDisplay() {
        selectedHistoryID = nil
        result = nil
        errorMessage = nil
        currentPublicIP = nil
        currentLatency = nil
        downloadSamples = []
        uploadSamples = []
        progress = ""
    }

    func stop() {
        task?.cancel()
    }

    private func finish() {
        if Task.isCancelled { resetDisplay() }
        isRunning = false
        isLoadingServers = false
        task = nil
    }

    func runTest(profileName: String, networkName: String) {
        guard task == nil else { return }
        if method == .apple {
            runQualityTest(profileName: profileName, networkName: networkName)
            return
        }
        guard let testServer = selectedSpeedTestServer else { return }
        resetDisplay()
        isRunning = true
        progress = "Checking public IP…"
        task = Task {
            defer { finish() }
            do {
                let address = try? await client.publicIPAddress()
                try Task.checkCancellation()
                currentPublicIP = address
                progress = "Measuring ping and jitter…"
                let latency = try await client.measurePingAndJitter(server: testServer)
                try Task.checkCancellation()
                currentLatency = latency

                progress = "Measuring download speed…"
                let download = try await client.measureDownload(server: testServer) { sample in
                    guard !Task.isCancelled else { return }
                    self.downloadSamples.append(sample)
                }

                progress = "Measuring upload speed…"
                let upload = try await client.measureUpload(server: testServer) { sample in
                    guard !Task.isCancelled else { return }
                    self.uploadSamples.append(sample)
                }

                try Task.checkCancellation()
                let completedResult = SpeedTestDisplayResult(
                    id: UUID(),
                    downloadMbps: download.megabitsPerSecond,
                    uploadMbps: upload.megabitsPerSecond,
                    pingMilliseconds: latency.pingMilliseconds,
                    jitterMilliseconds: latency.jitterMilliseconds,
                    serverName: latency.serverName,
                    serverLocation: latency.serverLocation,
                    serverRequestID: latency.serverRequestID,
                    publicIPAddress: currentPublicIP ?? "Unavailable",
                    dataUsed: download.transferredBytes + upload.transferredBytes,
                    testedAt: Date(),
                    profileName: profileName,
                    networkName: networkName
                )
                record(completedResult)
            } catch {
                let phase = progress
                resetDisplay()
                guard !Task.isCancelled else { return }
                if case NetworkMeasurementError.tlsFailed = error {
                    let suggestion = testServer.isCloudflare
                        ? "Use Find Servers to choose another server."
                        : "Select Cloudflare or another server and try again."
                    errorMessage = "\(phase) \(error.localizedDescription) \(suggestion)"
                } else {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func runQualityTest(profileName: String, networkName: String) {
        resetDisplay()
        isRunning = true
        progress = "Measuring capacity and responsiveness…"
        task = Task {
            defer { finish() }
            do {
                let quality = try await measureQuality()
                try Task.checkCancellation()
                record(SpeedTestDisplayResult(
                    id: UUID(), downloadMbps: quality.downloadMbps, uploadMbps: quality.uploadMbps,
                    pingMilliseconds: quality.base_rtt, jitterMilliseconds: nil,
                    responsiveness: quality.responsiveness, serverName: Method.apple.rawValue,
                    serverLocation: "Automatic", serverRequestID: nil, publicIPAddress: "—",
                    dataUsed: quality.bytes, testedAt: Date(), profileName: profileName, networkName: networkName
                ))
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }

    private func record(_ completedResult: SpeedTestDisplayResult) {
        result = completedResult
        history.insert(completedResult, at: 0)
        history = Array(history.prefix(Self.maximumHistoryCount))
        saveHistory()
        progress = "Test complete"
    }

    private func saveHistory() {
        if history.isEmpty {
            defaults.removeObject(forKey: Self.historyStorageKey)
        } else if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: Self.historyStorageKey)
        }
    }

    func showHistoryItem(_ item: SpeedTestDisplayResult) {
        guard task == nil else { return }
        resetDisplay()
        result = item
        selectedHistoryID = item.id
    }

    func deleteHistoryItem(_ item: SpeedTestDisplayResult) {
        history.removeAll { $0.id == item.id }
        if result?.id == item.id { resetDisplay() }
        saveHistory()
    }

    func clearHistory() {
        stop()
        history.removeAll()
        resetDisplay()
        saveHistory()
    }
}
