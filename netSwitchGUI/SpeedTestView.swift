import SwiftUI
import NetSwitchCore

struct SpeedTestView: View {
    @EnvironmentObject private var appState: AppState
    @State private var model = SpeedTestModel()
    @State private var showingClearHistoryConfirmation = false

    private var activeNetworkName: String {
        let info = appState.networkInfo
        return info.isConnected ? info.connectionName : "No active network"
    }

    private var activeInterfaceName: String {
        let name = appState.networkInfo.service
        return name.isEmpty ? "None" : name
    }

    private var connectionDescription: String {
        let info = appState.networkInfo
        guard info.isConnected else { return "Not connected" }
        guard let wifi = info.wifi else { return "Connected · \(info.service)" }
        let band = wifi.band.isEmpty ? "" : " (\(wifi.band))"
        return "Wi-Fi\(band) · \(info.connectionName)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if let message = model.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                }
                observatory
                routeFingerprint
                historySection

                if model.method == .quick {
                    Text("Find Servers contacts LibreSpeed and probes up to six servers. Start Test transfers about 12 MB with the selected server and checks your public IP with Cloudflare. These providers can see your IP address. Results are saved on this Mac.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .frame(maxWidth: 1280, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onDisappear { model.stop() }
        .confirmationDialog("Clear all saved speed tests?", isPresented: $showingClearHistoryConfirmation, titleVisibility: .visible) {
            Button("Clear All History", role: .destructive, action: model.clearHistory)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes all saved speed test results from this Mac.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Speed Test").font(.largeTitle.bold())
                Spacer()
                Link(destination: URL(string: "https://fast.com/")!) {
                    Label("FAST.com", systemImage: "arrow.up.right.square")
                }
                .accessibilityLabel("Open FAST.com in browser and start test")
                .help("Open Netflix’s speed test in your browser. The test starts automatically.")
                .disabled(model.isRunning || model.isLoadingServers)
            }
            HStack {
                Picker("Test method", selection: Binding(get: { model.method }, set: model.selectMethod)) {
                    ForEach(SpeedTestModel.Method.allCases, id: \.self) { method in
                        Text(method.rawValue).tag(method)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                .disabled(model.isRunning || model.isLoadingServers)
                Spacer()
                Button(action: toggleTest) {
                    Label(model.isRunning ? "Stop Test" : "Start Test", systemImage: model.isRunning ? "stop.fill" : "play.fill")
                        .frame(minWidth: 118)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .help(model.isRunning ? "Stop Test (⌘Return)" : "Start Test (⌘Return)")
                .disabled(model.isLoadingServers || (model.method == .quick && model.selectedSpeedTestServer == nil))
                .tint(model.isRunning ? .red : .accentColor)
            }

            if model.method == .apple {
                Label("Measures speed and responsiveness under load for up to 20 seconds. Uses Apple’s servers and may transfer substantial data.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                serverControls
            }
            if model.isRunning {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(model.progress).foregroundStyle(.secondary)
                }
            } else if let id = model.selectedHistoryID, let item = model.result, id == item.id {
                Label("Saved result · \(item.serverName) · \(item.testedAt.formatted())", systemImage: "clock")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var serverControls: some View {
        HStack(spacing: 10) {
            Label("TEST SERVER", systemImage: "server.rack")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.55)
                .foregroundStyle(.secondary)
            Menu {
                Button {
                    model.selectServer(SpeedTestModel.automaticServerID)
                } label: {
                    Label(
                        "Best available · \(model.recommendedServer?.server.location ?? "Cloudflare by default")",
                        systemImage: model.preferredServerID == SpeedTestModel.automaticServerID ? "checkmark.circle.fill" : "sparkles"
                    )
                }
                Divider()
                ForEach(model.speedTestServers) { server in
                    Button {
                        model.selectServer(server.id)
                    } label: {
                        if model.preferredServerID == server.id {
                            Label(server.name, systemImage: "checkmark")
                        } else {
                            Text(server.name)
                        }
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    Text(model.selectedSpeedTestServer?.name ?? "Choose a server")
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor.opacity(0.15)))
            }
            .menuStyle(.borderlessButton)
            .disabled(model.isRunning || model.isLoadingServers)
            .help("Choose a speed test server")

            Button(model.isLoadingServers ? "Cancel" : "Find Servers") {
                if model.isLoadingServers { model.stop() } else { model.findServers() }
            }
            .disabled(model.isRunning)
            .help("Load the LibreSpeed directory and compare latency across up to six servers.")
            if model.isLoadingServers {
                ProgressView().controlSize(.small)
            }
            Spacer(minLength: 0)
        }
    }

    private var showsQuality: Bool {
        if let result = model.result { return result.responsiveness != nil }
        return model.method == .apple
    }

    private var observatory: some View {
        GeometryReader { geometry in
            let globeWidth = min(260, geometry.size.width * 0.3)
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 24) {
                    throughputPanel(
                        title: "Download",
                        value: throughputValue(samples: model.downloadSamples, finalValue: model.result?.downloadMbps),
                        samples: model.downloadSamples,
                        color: Color.blue,
                        symbol: "arrow.down.circle"
                    )
                    precisionMetric(title: showsQuality ? "Idle latency" : "Ping", value: model.currentLatency?.pingMilliseconds ?? model.result?.pingMilliseconds, color: .green, symbol: "point.3.connected.trianglepath.dotted")
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if geometry.size.width >= 670 {
                    NetworkObservatoryGlobe(
                        isTesting: model.isRunning,
                        hasResult: model.result != nil,
                        progress: model.progress,
                        samples: isUploading ? model.uploadSamples : model.downloadSamples,
                        historyTimestamp: model.selectedHistoryID == nil ? nil : model.result?.testedAt
                    )
                    .frame(width: globeWidth, height: 270)
                    .accessibilityLabel(model.isRunning ? "Network test in progress" : "Network test globe")
                }

                VStack(alignment: .leading, spacing: 24) {
                    throughputPanel(
                        title: "Upload",
                        value: throughputValue(samples: model.uploadSamples, finalValue: model.result?.uploadMbps),
                        samples: model.uploadSamples,
                        color: Color.purple,
                        symbol: "arrow.up.circle"
                    )
                    if showsQuality {
                        precisionMetric(title: "Responsiveness", value: model.result?.responsiveness, color: .teal, symbol: "waveform.path", unit: "RPM")
                            .help("Round trips per minute under load. Higher is better.")
                    } else {
                        precisionMetric(title: "Jitter", value: model.currentLatency?.jitterMilliseconds ?? model.result?.jitterMilliseconds, color: .teal, symbol: "waveform.path")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(nsColor: .textBackgroundColor), Color(nsColor: .controlBackgroundColor)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.accentColor.opacity(0.14), lineWidth: 1)
                    }
                    .shadow(color: Color.blue.opacity(0.045), radius: 18, y: 8)
            }
        }
        .frame(height: 310)
    }

    private var isUploading: Bool {
        model.isRunning && model.progress.localizedCaseInsensitiveContains("upload")
    }

    private func throughputValue(samples: [Double], finalValue: Double?) -> Double {
        if model.isRunning { return samples.last ?? 0 }
        return finalValue ?? 0
    }

    private func throughputPanel(title: String, value: Double, samples: [Double], color: Color, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 36, height: 36)
                    .background(color.opacity(0.09), in: Circle())
                    .overlay(Circle().stroke(color.opacity(0.16), lineWidth: 1))
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.82))
            }
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(value > 0 ? String(format: "%.2f", value) : "—")
                    .font(.system(size: 37, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .contentTransition(.numericText())
                Text("Mbps")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            if !showsQuality {
                ZStack {
                    Capsule().fill(color.opacity(0.11)).frame(height: 5)
                    ThroughputTrace(samples: samples)
                        .stroke(
                            LinearGradient(colors: [color.opacity(0.45), color, .teal.opacity(0.8)], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                        )
                }
                .frame(height: 32)
                .animation(.easeOut(duration: 0.25), value: samples.count)
                Text(samples.last.map { String(format: "∿  %.2f Mbps", $0) } ?? "∿  — Mbps")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func precisionMetric(title: String, value: Double?, color: Color, symbol: String, unit: String = "ms") -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.09), in: Circle())
                .overlay(Circle().stroke(color.opacity(0.16), lineWidth: 1))
            VStack(alignment: .leading, spacing: 4) {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(value.map { String(format: "%.1f", $0) } ?? "—")
                        .font(.system(size: 25, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .contentTransition(.numericText())
                    Text(unit).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var routeFingerprint: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 0) {
            if showsQuality {
                fingerprintCell("DATA TRANSFERRED", value: model.result.map {
                    ByteCountFormatter.string(fromByteCount: Int64($0.dataUsed), countStyle: .decimal)
                } ?? "—", detail: nil, symbol: "arrow.up.arrow.down")
            } else {
                fingerprintCell("PUBLIC IP ADDRESS", value: displayedPublicIPAddress, detail: nil, symbol: "globe")
            }
            fingerprintCell(
                "SERVER",
                value: displayedServerName,
                detail: displayedRequestID.map { "Request ID · \($0)" },
                symbol: "server.rack"
            )
            fingerprintCell("SERVER LOCATION", value: displayedServerLocation ?? (showsQuality ? "Automatic" : model.selectedSpeedTestServer?.location ?? "—"), detail: nil, symbol: "mappin.and.ellipse")
            fingerprintCell("CONNECTION", value: model.selectedHistoryID == nil ? connectionDescription : (model.result?.networkName ?? "—"), detail: "Interface · \(model.selectedHistoryID == nil ? activeInterfaceName : (model.result?.networkName ?? "—"))", symbol: model.selectedHistoryID == nil ? appState.connectionIcon : "network")
        }
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.accentColor.opacity(0.13)))
    }

    private var displayedPublicIPAddress: String {
        if model.selectedHistoryID != nil { return model.result?.publicIPAddress ?? "—" }
        return model.currentPublicIP ?? model.result?.publicIPAddress ?? "—"
    }

    private var displayedServerName: String {
        if showsQuality { return SpeedTestModel.Method.apple.rawValue }
        if model.selectedHistoryID != nil { return model.result?.serverName ?? "—" }
        return model.currentLatency?.serverName ?? model.result?.serverName ?? (model.selectedSpeedTestServer?.name ?? "Choose a server")
    }

    private var displayedServerLocation: String? {
        if model.selectedHistoryID != nil { return model.result?.serverLocation }
        return model.currentLatency?.serverLocation ?? model.result?.serverLocation
    }

    private var displayedRequestID: String? {
        if model.selectedHistoryID != nil { return model.result?.serverRequestID }
        return model.currentLatency?.serverRequestID ?? model.result?.serverRequestID
    }

    private func fingerprintCell(_ title: String, value: String, detail: String?, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(value)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(detail)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("PREVIOUS TESTS")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(model.history.count)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                Button("Clear All") { showingClearHistoryConfirmation = true }
                    .buttonStyle(.borderless)
                    .disabled(model.history.isEmpty)
            }
            LazyVStack(spacing: 0) {
                if model.history.isEmpty {
                    Text("Completed tests will be saved here on this Mac.")
                        .foregroundStyle(.secondary)
                        .padding(20)
                }
                ForEach(model.history) { item in
                    HStack(spacing: 10) {
                        Button { model.showHistoryItem(item) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(item.serverName).fontWeight(.medium).lineLimit(1).help(item.serverName)
                                    Spacer()
                                    Text(item.testedAt.formatted(date: .abbreviated, time: .shortened))
                                        .foregroundStyle(.secondary).fixedSize()
                                }
                                HStack(spacing: 14) {
                                    Label(String(format: "%.1f Mbps", item.downloadMbps), systemImage: "arrow.down")
                                        .foregroundStyle(.blue)
                                    Label(String(format: "%.1f Mbps", item.uploadMbps), systemImage: "arrow.up")
                                        .foregroundStyle(.purple)
                                    Text(item.responsiveness.map { String(format: "%.0f RPM", $0) }
                                        ?? String(format: "%.1f ms", item.pingMilliseconds))
                                }
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                                Text([item.networkName, item.profileName, item.publicIPAddress]
                                    .filter { $0 != "—" }.joined(separator: "  ·  "))
                                    .font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                                    .help("\(item.networkName) · \(item.profileName) · \(item.publicIPAddress)")
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isRunning || model.isLoadingServers)
                        .help("Show saved measurement")
                        Button("Delete Result", systemImage: "trash", role: .destructive) {
                            model.deleteHistoryItem(item)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                    .padding(14)
                    .background(model.selectedHistoryID == item.id ? Color.accentColor.opacity(0.12) : .clear)
                    if item.id != model.history.last?.id { Divider() }
                }
            }
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func toggleTest() {
        if model.isRunning {
            model.stop()
        } else {
            model.runTest(profileName: appState.activeProfile?.name ?? "No active profile",
                          networkName: activeNetworkName)
        }
    }
}

private struct ThroughputTrace: Shape {
    var samples: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard !samples.isEmpty else {
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
        let values = Array(samples.suffix(24))
        let maxValue = max(values.max() ?? 1, 1)
        for (index, value) in values.enumerated() {
            let x = rect.minX + rect.width * CGFloat(index) / CGFloat(max(values.count - 1, 1))
            let y = rect.maxY - rect.height * CGFloat(value / maxValue)
            let point = CGPoint(x: x, y: min(max(y, rect.minY + 2), rect.maxY - 2))
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

private struct NetworkObservatoryGlobe: View {
    let isTesting: Bool
    let hasResult: Bool
    let progress: String
    let samples: [Double]
    let historyTimestamp: Date?

    private var isTransferring: Bool {
        progress.localizedCaseInsensitiveContains("download") || progress.localizedCaseInsensitiveContains("upload")
    }

    var body: some View {
        VStack(spacing: 8) {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isTesting || !isTransferring)) { timeline in
                Image("SpeedTestGlobe")
                    .resizable()
                    .scaledToFit()
                    .overlay {
                        if isTesting && isTransferring {
                            Canvas { context, size in
                                drawTransferPackets(
                                    in: &context,
                                    size: size,
                                    time: timeline.date.timeIntervalSinceReferenceDate
                                )
                            }
                        }
                    }
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text(isTesting ? progress : (historyTimestamp.map { "Saved result · \($0.formatted(date: .abbreviated, time: .shortened))" } ?? (hasResult ? "Measurement complete" : "Ready to measure")))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(height: 18)
            ThroughputTrace(samples: samples)
                .stroke(
                    LinearGradient(colors: [.blue.opacity(0.2), .blue, .purple, .teal], startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                )
                .frame(height: 20)
                .padding(.horizontal, 34)
        }
    }

    private func drawTransferPackets(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        // Keep the transfer animation tied to actual download/upload phases.
        let routes: [(CGPoint, CGPoint, CGPoint)] = [
            (CGPoint(x: 0.38, y: 0.79), CGPoint(x: 0.50, y: 0.45), CGPoint(x: 0.73, y: 0.46)),
            (CGPoint(x: 0.24, y: 0.40), CGPoint(x: 0.34, y: 0.66), CGPoint(x: 0.48, y: 0.66)),
            (CGPoint(x: 0.51, y: 0.35), CGPoint(x: 0.63, y: 0.39), CGPoint(x: 0.73, y: 0.46))
        ]

        for (index, route) in routes.enumerated() {
            let (start, control, end) = route
            let phase = (time * 0.66 + Double(index) / Double(routes.count)).truncatingRemainder(dividingBy: 1)
            let t = CGFloat(phase)
            let inverse = 1 - t
            let point = CGPoint(
                x: size.width * (inverse * inverse * start.x + 2 * inverse * t * control.x + t * t * end.x),
                y: size.height * (inverse * inverse * start.y + 2 * inverse * t * control.y + t * t * end.y)
            )
            let glowRect = CGRect(x: point.x - 13, y: point.y - 13, width: 26, height: 26)
            context.fill(
                Path(ellipseIn: glowRect),
                with: .radialGradient(
                    Gradient(colors: [Color.cyan.opacity(0.75), Color.blue.opacity(0.26), .clear]),
                    center: point,
                    startRadius: 0,
                    endRadius: 13
                )
            )
            let core = Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6))
            context.fill(core, with: .color(.white))
            context.stroke(core, with: .color(Color.cyan.opacity(0.95)), lineWidth: 1)
        }
    }
}
