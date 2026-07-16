import SwiftUI
import ControlPlaneSDK

/// Root view for the Preferences window.
///
/// Uses a NavigationSplitView sidebar + detail layout modelled on macOS System Settings.
/// Sections are: Overview (live status), Profiles, Sensors, General.
struct PreferencesView: View {

    @StateObject private var store: ControlPlaneStore
    @State private var selection: Section? = .overview

    init(store: ControlPlaneStore) {
        _store = StateObject(wrappedValue: store)
    }

    enum Section: String, CaseIterable, Identifiable {
        case overview
        case profiles
        case sensors
        case general

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: return "Overview"
            case .profiles: return "Profiles"
            case .sensors:  return "Sensors"
            case .general:  return "General"
            }
        }

        var symbol: String {
            switch self {
            case .overview: return "gauge.with.dots.needle.67percent"
            case .profiles: return "person.2"
            case .sensors:  return "waveform.badge.magnifyingglass"
            case .general:  return "gearshape"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 240)
        } detail: {
            detail
                .navigationSplitViewColumnWidth(min: 500, ideal: 700)
        }
        .frame(minWidth: 780, minHeight: 500)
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
        List(Section.allCases, selection: $selection) { section in
            Label(section.title, systemImage: section.symbol)
                .tag(section)
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            sidebarFooter
        }
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "airplane")
                    .foregroundStyle(.secondary)
                Text("ControlPlane")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("\(activeCount) active")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.thinMaterial)
    }

    private var activeCount: Int { store.activeProfiles.count }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        switch selection ?? .overview {
        case .overview: OverviewView(store: store)
        case .profiles: ProfilesTabView(store: store)
        case .sensors:  SensorsTabView(store: store)
        case .general:  GeneralSettingsView()
        }
    }
}
