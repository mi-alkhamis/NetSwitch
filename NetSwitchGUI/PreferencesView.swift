import SwiftUI
import NetSwitchCore

private enum SidebarDestination: Hashable {
    case status
    case speedTest
    case profile(UUID)
}

struct PreferencesView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var welcome: WelcomeState

    @State private var selection: SidebarDestination? = .status
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var showingNewProfileEditor = false
    @State private var showingTour = false
    @AppStorage(AppAppearance.key) private var appearance = AppAppearance.system
    @State private var showingRemoveProfileConfirmation = false
    @State private var profileToRemove: Profile?
    @FocusState private var searching: Bool
    @State private var searchText = ""
    @State private var localBanner: AppAlert?

    private var filteredProfiles: [Profile] {
        if searchText.isEmpty {
            return appState.profiles
        }
        return appState.profiles.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            NavigationSplitView(columnVisibility: $columns) {
                sidebar
                    .toolbar(removing: .sidebarToggle)
            } detail: {
                HStack(alignment: .top, spacing: 0) {
                    if columns == .detailOnly {
                        sidebarToggle
                            .padding(.leading, 16)
                            .padding(.top, 20)
                    }
                    detailView.frame(minWidth: 490)
                }
            }
            ProfileStorageNotice()
        }
        .background {
            Group {
                Button("Find Profile") {
                    columns = .all
                    Task { @MainActor in
                        await Task.yield()
                        searching = true
                    }
                }.keyboardShortcut("f")
                Button("New Profile") { showingNewProfileEditor = true }.keyboardShortcut("n")
                Button("Status") { selection = .status }.keyboardShortcut("1")
                Button("Speed Test") { selection = .speedTest }.keyboardShortcut("2")
            }
            .focusable(false)
            .frame(width: 0, height: 0)
            .clipped()
            .accessibilityHidden(true)
        }
        .onAppear {
            appState.refreshNetworkServices()
        }
        .onChange(of: appearance) { _, choice in choice.apply() }
        .sheet(isPresented: $showingTour) {
            WelcomeTour(onFinish: welcome.finish)
        }
        .sheet(isPresented: $showingNewProfileEditor) {
            NavigationStack {
                ProfileEditorView(profile: nil) { newProfile in
                    guard appState.addProfile(newProfile) else { return false }
                    welcome.finish()
                    searchText = ""
                    selection = .profile(newProfile.id)
                    return true
                }
            }
        }
        .confirmationDialog(
            "Remove \(profileToRemove?.name ?? "profile")?",
            isPresented: $showingRemoveProfileConfirmation,
            titleVisibility: .visible
        ) {
            Button("Remove Profile", role: .destructive) {
                guard let profile = profileToRemove else { return }
                appState.delete(profile)
                profileToRemove = nil
            }
            Button("Cancel", role: .cancel) { profileToRemove = nil }
        } message: {
            Text("This removes the profile from this Mac.")
        }
        .onChange(of: appState.alert?.id) { _, _ in
            guard let newValue = appState.alert else { return }
            guard !showingNewProfileEditor || newValue.kind != .error else { return }
            localBanner = newValue

            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                if localBanner?.id == newValue.id {
                    localBanner = nil
                }
            }
        }
        .onChange(of: appState.profiles.map(\.id)) { _, profileIDs in
            if case let .profile(id) = selection, !profileIDs.contains(id) {
                selection = .status
            }
        }
        .overlay(alignment: .top) {
            if let localBanner {
                HStack(spacing: 6) {
                    Image(systemName: localBanner.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(localBanner.kind == .success ? .green : .red)
                    Text(localBanner.message)
                        .font(.caption)
                        .lineLimit(2)
                }
                .padding(10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.easeInOut(duration: 0.2), value: localBanner.id)
            }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 8) {
                    sidebarToggle
                    searchField
                }

                VStack(alignment: .leading, spacing: 8) {
                    sidebarSectionTitle("OVERVIEW")
                    sidebarNavigationRow(
                        "Status",
                        systemImage: "chart.bar.fill",
                        destination: .status
                    )
                }

                VStack(alignment: .leading, spacing: 8) {
                    sidebarSectionTitle("TOOLS")
                    sidebarNavigationRow(
                        "Speed Test",
                        systemImage: "speedometer",
                        destination: .speedTest
                    )
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("PROFILES")
                            .font(.system(size: 13, weight: .bold))
                            .tracking(0.35)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            showingNewProfileEditor = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 22, height: 22)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("New Profile (⌘N)")
                        .accessibilityLabel("New Profile")
                        Text("\(appState.profiles.count)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 4)

                    if filteredProfiles.isEmpty {
                        Text(searchText.isEmpty ? "No profiles" : "No matching profiles")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(filteredProfiles) { profile in
                            profileSidebarRow(profile)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial)
        .scrollIndicators(.visible)
        .navigationTitle("NetSwitch")
        .safeAreaInset(edge: .bottom) {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            let versionLabel = Text("NetSwitch" + (version.map { " \($0)" } ?? "") + " Beta" + (build.map { " (\($0))" } ?? ""))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            let tourButton = Button("Welcome Tour") { showingTour = true }
                .buttonStyle(.link)
                .font(.caption)
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { choice in
                        Text(choice.rawValue.capitalized).tag(choice)
                    }
                }
                .controlSize(.small)
                LoginItemPreference()
                ViewThatFits(in: .horizontal) {
                    HStack {
                        versionLabel
                        Spacer(minLength: 4)
                        tourButton
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        tourButton
                        versionLabel
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .background(.regularMaterial)
        }
        .frame(minWidth: 218, idealWidth: 246, maxWidth: 310)
        .navigationSplitViewColumnWidth(min: 218, ideal: 246, max: 310)
    }

    private var sidebarToggle: some View {
        let hidden = columns == .detailOnly
        return Button {
            withAnimation { columns = hidden ? .all : .detailOnly }
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 30, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("s", modifiers: [.command, .control])
        .help(hidden ? "Show Sidebar" : "Hide Sidebar")
        .accessibilityLabel(hidden ? "Show Sidebar" : "Hide Sidebar")
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.secondary)
            TextField("Search profiles", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searching)
                .onSubmit {
                    if let first = filteredProfiles.first {
                        selection = .profile(first.id)
                        searching = false
                    }
                }
                .onExitCommand { searchText = ""; searching = false }
                .accessibilityLabel("Search profiles")
            if !searchText.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { searchText = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(Color.primary.opacity(0.055), in: Capsule())
    }

    private func sidebarSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .bold))
            .tracking(0.35)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }

    private func sidebarNavigationRow(
        _ title: String,
        systemImage: String,
        destination: SidebarDestination,
        badge: String? = nil
    ) -> some View {
        let isSelected = selection == destination

        return Button {
            selection = destination
        } label: {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28)
                Text(title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.3)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.1), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color.accentColor.opacity(0.2))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func profileSidebarRow(_ profile: Profile) -> some View {
        let destination = SidebarDestination.profile(profile.id)
        let isSelected = selection == destination
        let subtitle = profile.useDHCP ? "DHCP" : "\(profile.ipAddress)  •  Static"

        return Button {
            selection = destination
        } label: {
            HStack(spacing: 12) {
                Image(systemName: profile.useDHCP
                    ? "arrow.triangle.2.circlepath.circle.fill"
                    : "wifi")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.name)
                        .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color.accentColor.opacity(0.2))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            guard !appState.isApplying else { return }
            appState.apply(profile)
        })
        .contextMenu {
            Button("Remove Profile", systemImage: "trash", role: .destructive) {
                profileToRemove = profile
                showingRemoveProfileConfirmation = true
            }
        }
        .help("\(profile.name) · Double-click to apply")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Detail

    @ViewBuilder
    private var detailView: some View {
        switch selection {
        case .speedTest:
            SpeedTestView()
        case let .profile(id):
            if let profile = appState.profiles.first(where: { $0.id == id }) {
                ProfileDetailView(profile: profile)
            } else {
                ContentUnavailableView(
                    "Profile Not Found",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Choose another profile from the sidebar.")
                )
            }
        case .status, nil:
            StatusView(createProfile: { showingNewProfileEditor = true },
                       showTour: { showingTour = true })
        }
    }
}


struct ProfileStorageNotice: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        if appState.usesTemporaryStorage || appState.storageAlert != nil {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    if appState.usesTemporaryStorage {
                        Text("Temporary storage. Profile changes will be lost when you quit.")
                            .bold()
                    }
                    if let alert = appState.storageAlert {
                        Text(alert.title).bold()
                        Text(alert.message).textSelection(.enabled)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if appState.storageAlert != nil {
                    Button("Dismiss", systemImage: "xmark") { appState.storageAlert = nil }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                }
            }
            .font(.callout)
            .padding(10)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }
}
