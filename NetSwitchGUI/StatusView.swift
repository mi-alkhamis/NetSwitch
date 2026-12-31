import SwiftUI
import AppKit
import Combine
import NetSwitchCore

struct StatusView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var welcome: WelcomeState
    @State private var lastUpdated: Date?
    let createProfile: () -> Void
    let showTour: () -> Void

    private var isConnected: Bool {
        appState.networkInfo.isConnected
    }

    private var securityName: String {
        appState.wifiEncryption.isEmpty ? "-" : appState.wifiEncryption
    }

    private var signalDescription: String {
        appState.wifiSignal == 0 ? "-" : "\(appState.wifiSignal) dBm"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if welcome.showsBanner && appState.profiles.isEmpty {
                    WelcomeBanner(createProfile: createProfile, showTour: showTour, dismiss: welcome.finish)
                }
                pageHeader
                connectionCard
                ipv4Section
                dnsSection
                footer
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 20)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle("")
        .onReceive(appState.networkInfoPublisher.dropFirst()) { _ in
            lastUpdated = Date()
        }
        .onAppear { appState.refreshNetworkInfo() }
    }

    private var pageHeader: some View {
        HStack(alignment: .center) {
            Text("Status")
                .font(.system(size: 26, weight: .bold))
            Spacer()
            Button { appState.refreshNetworkInfo() } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 42, height: 42)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().stroke(Color.primary.opacity(0.09)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("r")
            .accessibilityLabel("Refresh network information")
            .disabled(appState.isRefreshing)
            .help("Refresh network information")
        }
    }

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionLabel("CONNECTION")
            HStack(spacing: 12) {
                Image(systemName: appState.connectionIcon)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
                    .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(appState.networkInfo.connectionName)
                        .font(.title2.weight(.semibold))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if isConnected && appState.networkInfo.service != appState.networkInfo.connectionName {
                        Text(appState.networkInfo.service).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 2)
                Label(isConnected ? "Connected" : "Offline", systemImage: "circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isConnected ? Color.green : .secondary)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background((isConnected ? Color.green : .secondary).opacity(0.1), in: Capsule())
                    .fixedSize()
            }
            if appState.networkInfo.wifi != nil {
                if appState.networkInfo.ssid.isEmpty && WiFiAuthorization.shared.canRequestAccess {
                    HStack(spacing: 10) {
                        Text("macOS needs Location access to show your Wi-Fi name.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("Show Wi-Fi Name", action: appState.requestWiFiAuthorization)
                            .fixedSize()
                    }
                }
                Divider()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 12)], alignment: .leading, spacing: 16) {
                    metric("Security", value: "\(securityName) · \(appState.wifiSecurityStrength)", image: "lock.fill", valueColor: appState.wifiSecurityColor)
                    metric("Band", value: appState.wifiBand.isEmpty ? "-" : appState.wifiBand, image: "dot.radiowaves.left.and.right")
                    metric("Channel", value: appState.wifiChannel > 0 ? "\(appState.wifiChannel)" : "-", image: "antenna.radiowaves.left.and.right")
                    HStack(spacing: 10) {
                        SignalBars(dbm: appState.wifiSignal)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Signal").foregroundStyle(.secondary)
                            Text(signalDescription).font(.body.monospacedDigit().weight(.medium))
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    private var ipv4Section: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("IPV4 CONFIGURATION")
            VStack(spacing: 0) {
                informationRow("IP Address", value: appState.networkInfo.ipAddress, image: "desktopcomputer")
                rowDivider
                informationRow("Subnet Mask", value: appState.networkInfo.subnetMask, image: "point.3.connected.trianglepath.dotted")
                rowDivider
                informationRow("Gateway", value: appState.networkInfo.gateway, image: "wifi.router")
                rowDivider
                HStack(spacing: 16) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 19, weight: .medium)).foregroundStyle(.secondary).frame(width: 28)
                    Text("Configuration").foregroundStyle(.secondary)
                    Spacer()
                    Text(appState.activeProfile?.name ?? "-")
                        .help(appState.activeProfile?.name ?? "-")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(minWidth: 140, maxWidth: 320, alignment: .leading)
                }
                .padding(.horizontal, 20).frame(height: 52)
            }
            .padding(.horizontal, 6)
            .background(cardBackground)
        }
    }

    private var dnsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionLabel("DNS SERVERS")
                Spacer()
                Text(appState.networkInfo.dnsServers.isEmpty ? "-" : "\(appState.networkInfo.dnsServers.count) servers")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                if appState.networkInfo.dnsServers.isEmpty {
                    dnsRow(index: 1, server: "-", copyValue: nil)
                } else {
                    ForEach(Array(appState.networkInfo.dnsServers.enumerated()), id: \.offset) { index, server in
                        dnsRow(index: index + 1, server: server, copyValue: server)
                        if index < appState.networkInfo.dnsServers.count - 1 { rowDivider }
                    }
                }
            }
            .padding(.horizontal, 6)
            .background(cardBackground)
        }
    }

    private var lastUpdatedText: String {
        guard let lastUpdated else { return "Unknown" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: lastUpdated)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock").foregroundStyle(.secondary)
            Text("Last updated: \(lastUpdatedText)").font(.system(size: 13)).foregroundStyle(.secondary)
            Spacer()
            Button { copyAllDetails() } label: {
                Label("Copy All Details", systemImage: "doc.on.doc")
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 12).padding(.vertical, 9)
            }
            .buttonStyle(.bordered)
            .help("Copy all network details")
        }
        .padding(.top, 2)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(Color(nsColor: .textBackgroundColor).opacity(0.92))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.accentColor.opacity(0.12), lineWidth: 1))
    }

    private func metric(_ title: String, value: String, image: String, valueColor: Color = .primary) -> some View {
        HStack(spacing: 10) {
            Image(systemName: image).font(.system(size: 17, weight: .semibold)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 14)).foregroundStyle(.secondary)
                Text(value).font(.system(size: 15, weight: .medium)).foregroundStyle(valueColor).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func informationRow(_ title: String, value: String, image: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: image).font(.system(size: 19, weight: .medium)).foregroundStyle(.secondary).frame(width: 28)
            Text(title).font(.system(size: 15))
            Spacer()
            Text(displayValue(value)).font(.system(size: 15, weight: .medium, design: .monospaced)).lineLimit(1)
                .frame(minWidth: 140, maxWidth: 320, alignment: .leading)
            copyButton(value, title: title)
        }
        .padding(.horizontal, 20).frame(height: 52)
    }

    private func dnsRow(index: Int, server: String, copyValue: String?) -> some View {
        HStack(spacing: 16) {
            Text(String(format: "%02d", index))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .background(Color.secondary.opacity(0.1), in: Circle())
            Text(server).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).font(.system(size: 15, weight: .medium, design: .monospaced))
            Spacer()
            if let copyValue { copyButton(copyValue, title: "DNS server") }
        }
        .padding(.horizontal, 20).frame(minHeight: 56)
    }

    private var rowDivider: some View {
        Rectangle().fill(Color.accentColor.opacity(0.12)).frame(height: 1).padding(.leading, 20)
    }

    private func copyButton(_ value: String, title: String) -> some View {
        Button {
            copyToClipboard(value)
            appState.alert = AppAlert(kind: .success, title: "Copied: \(title)", message: "\(title) was copied to the clipboard.")
        } label: {
            Image(systemName: "doc.on.doc").foregroundStyle(.secondary).frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .disabled(value.isEmpty || value == "-" || value == "—")
        .help("Copy")
    }

    private func displayValue(_ value: String) -> String {
        value.isEmpty || value == "—" ? "-" : value
    }

    private func copyAllDetails() {
        let dns = appState.networkInfo.dnsServers.isEmpty ? ["-"] : appState.networkInfo.dnsServers
        var details = [
            "Network: \(appState.networkInfo.connectionName)",
            "Status: \(isConnected ? "Connected" : "Disconnected")",
        ]
        if appState.networkInfo.wifi != nil {
            details += [
                "Security: \(securityName)",
                "Band: \(appState.wifiBand.isEmpty ? "-" : appState.wifiBand)",
                "Channel: \(appState.wifiChannel > 0 ? "\(appState.wifiChannel)" : "-")",
                "Signal: \(signalDescription)",
            ]
        }
        details += [
            "IP Address: \(displayValue(appState.networkInfo.ipAddress))",
            "Subnet Mask: \(displayValue(appState.networkInfo.subnetMask))",
            "Gateway: \(displayValue(appState.networkInfo.gateway))",
            "DNS: \(dns.joined(separator: ", "))",
            "Configuration: \(appState.activeProfile?.name ?? "-")",
            "Last updated: \(lastUpdatedText)"
        ]
        copyToClipboard(details.joined(separator: "\n"))
        appState.alert = AppAlert(
            kind: .success,
            title: "Details Copied",
            message: "Network details were copied to the clipboard."
        )
    }

    private func copyToClipboard(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}

private struct SignalBars: View {
    let dbm: Int

    private var bars: Int {
        guard dbm != 0 else { return 0 }
        switch dbm {
        case Int.min ..< -85: return 1
        case -85 ..< -75: return 2
        case -75 ..< -65: return 3
        default: return 4
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<4, id: \.self) { index in
                Capsule().fill(index < bars ? Color.accentColor : Color.secondary.opacity(0.2))
                    .frame(width: 5, height: CGFloat(7 + index * 4))
            }
        }
        .frame(height: 22)
        .accessibilityLabel("Signal strength: \(bars) of 4 bars")
    }
}
