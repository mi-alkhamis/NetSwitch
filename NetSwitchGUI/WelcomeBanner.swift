import SwiftUI

struct WelcomeBanner: View {
    let createProfile: () -> Void
    let showTour: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                Text("Welcome to NetSwitch")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Save your IP and DNS settings as profiles for home, work, or any network you use.")
                Text("After you close this window, use the globe \(Image(systemName: "network")) in the menu bar to switch profiles or reopen NetSwitch.")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("After you close this window, use the globe in the menu bar to switch profiles or reopen NetSwitch.")

                HStack(spacing: 10) {
                    Button("Create First Profile", action: createProfile)
                        .buttonStyle(.borderedProminent)
                    Button("Take Tour", action: showTour)
                    Button("Got It", action: dismiss)
                        .buttonStyle(.bordered)
                }
                .padding(.top, 5)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Color.accentColor.opacity(0.12), Color.accentColor.opacity(0.03)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .strokeBorder(Color.accentColor.opacity(0.18))
        }
    }
}
