import SwiftUI

struct WelcomeTour: View {
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    let onFinish: () -> Void

    private struct Step {
        let symbol: String
        let title: String
        let detail: String
    }

    private static let steps = [
        Step(symbol: "network", title: "Welcome to NetSwitch",
             detail: "Close the main window and NetSwitch stays in your menu bar. Click the globe to switch profiles or choose Open NetSwitch to come back here."),
        Step(symbol: "chart.bar.fill", title: "Check your connection",
             detail: "Open Status to see your IP address, gateway and DNS servers. To see your Wi-Fi name, you can allow Location access. Profiles work without it."),
        Step(symbol: "plus.rectangle.on.folder", title: "Save a network profile",
             detail: "Click + beside Profiles or press ⌘N. Name the profile, choose an adapter and select DHCP or a static IP. Saving a profile leaves your current settings in place."),
        Step(symbol: "arrow.triangle.2.circlepath", title: "Switch profiles safely",
             detail: "Select a profile and click Apply. Check your connection before choosing Keep Changes. If you don’t confirm in time, NetSwitch tries to restore your previous settings.")
    ]

    var body: some View {
        let step = Self.steps[index]
        let last = index == Self.steps.count - 1
        VStack(spacing: 18) {
            HStack {
                Text("Welcome Tour").font(.headline)
                Spacer()
                Text("\(index + 1) of \(Self.steps.count)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(index + 1), total: Double(Self.steps.count))
                .accessibilityLabel("Tour progress")
            Image(systemName: step.symbol)
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 72, height: 72)
                .background(Color.accentColor.opacity(0.1), in: Circle())
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text(step.title)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(step.detail)
                    .foregroundStyle(.secondary)
                    .lineLimit(4, reservesSpace: true)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            HStack {
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if index > 0 {
                    Button("Back") { index -= 1 }
                }
                Button(last ? "Done" : "Next") {
                    if last {
                        onFinish()
                        dismiss()
                    } else {
                        index += 1
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
