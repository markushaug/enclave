import SwiftUI
import EnclaveSDK

/// Root view for the Enclave window.
///
/// Uses an explicit `columnVisibility = .all` with `.balanced` split view style
/// so the primary left navigation sidebar never collapses when opening the app
/// or switching to multi-column tabs like Profiles or Sensors.
struct PreferencesView: View {

    @ObservedObject var store: EnclaveStore
    @ObservedObject var navigation: EnclaveNavigation
    @ObservedObject private var updater = UpdateChecker.shared

    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    enum Section: String, CaseIterable, Identifiable {
        case overview
        case profiles
        case notifications
        case places
        case sensors
        case general
        case about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview:      return "Overview"
            case .profiles:      return "Profiles"
            case .notifications: return "Notifications"
            case .places:        return "Places"
            case .sensors:       return "Sensors"
            case .general:       return "General"
            case .about:         return "About"
            }
        }

        var symbol: String {
            switch self {
            case .overview:      return "shield.lefthalf.filled"
            case .profiles:      return "square.stack.3d.up"
            case .notifications: return "bell.badge"
            case .places:        return "mappin.and.ellipse"
            case .sensors:       return "waveform"
            case .general:       return "gearshape"
            case .about:         return "info.circle"
            }
        }

        static let primarySections: [Section] = [.overview, .profiles, .notifications, .places]
        static let systemSections:  [Section] = [.sensors, .general, .about]
    }

    private var activeSection: Section {
        navigation.selection ?? .overview
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: 176, ideal: 192, max: 224)
        } detail: {
            VStack(spacing: 0) {
                if let update = updater.availableUpdate, !updater.isBannerDismissed {
                    updateBanner(update)
                    Divider()
                }
                detail
            }
            .navigationTitle("Enclave — \(activeSection.title)")
            .navigationSplitViewColumnWidth(min: 620, ideal: 920)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 880, minHeight: 560)
        .onAppear {
            columnVisibility = .all
        }
        .task { await store.refresh() }
        .alert("Error", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK") { store.errorMessage = nil }
        } message: {
            if let msg = store.errorMessage { Text(msg) }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $navigation.selection) {
            SwiftUI.Section {
                ForEach(Section.primarySections) { section in
                    Label(section.title, systemImage: section.symbol)
                        .tag(section)
                }
            }

            SwiftUI.Section("System") {
                ForEach(Section.systemSections) { section in
                    Label(section.title, systemImage: section.symbol)
                        .tag(section)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            sidebarFooter
        }
    }

    private var sidebarFooter: some View {
        let isTrusted = store.effectiveTrust == .trusted
        let activeCount = store.activeProfiles.count

        return Button {
            navigation.selection = .overview
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Divider()
                HStack(spacing: 7) {
                    Image(systemName: isTrusted ? "shield.fill" : "shield")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(isTrusted ? Color.green : Color.secondary)
                    Text(store.effectiveTrust.displayName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isTrusted ? .primary : .secondary)
                    Spacer()
                    if activeCount > 0 {
                        Text("\(activeCount) active")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .background(.thinMaterial)
        .help("Current environment trust — click for Overview")
    }

    // MARK: - Update Banner

    private func updateBanner(_ update: AppUpdateInfo) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(Color.accentColor)
            Text("Enclave v\(update.version) is available")
                .font(.callout.weight(.medium))
            Spacer()
            Button("Release Notes") {
                NSWorkspace.shared.open(update.releaseURL)
            }
            .controlSize(.small)
            Button("Install Update") {
                updater.downloadAndInstall(update)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            Button {
                updater.isBannerDismissed = true
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.08))
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        switch activeSection {
        case .overview:      OverviewView(store: store, navigation: navigation)
        case .profiles:      ProfilesTabView(store: store, navigation: navigation)
        case .notifications: NotificationsView(store: store)
        case .places:        PlacesView(store: store)
        case .sensors:       SensorsTabView(store: store)
        case .general:       GeneralSettingsView(store: store)
        case .about:         AboutView()
        }
    }
}
