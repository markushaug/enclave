import SwiftUI
import EnclaveSDK

/// Root view for the Preferences window.
///
/// Uses a NavigationSplitView sidebar + detail layout modelled on macOS System Settings.
/// Sections are: Overview (live status), Profiles, Sensors, General.
struct PreferencesView: View {

    @StateObject private var store: EnclaveStore
    @State private var selection: Section? = .overview

    init(store: EnclaveStore) {
        _store = StateObject(wrappedValue: store)
    }

    /// Sidebar sections in display order.
    ///
    /// Note: `.guardrails` is intentionally omitted for now — the guardrail
    /// engine and store still run, so trust-transition actions continue to
    /// fire, but the config surface is hidden. Re-add `.guardrails` here to
    /// restore the sidebar entry.
    enum Section: String, CaseIterable, Identifiable {
        case overview
        case profiles
        case places
        case trustCenter
        case sensors
        case general
        case about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview:    return "Overview"
            case .profiles:    return "Profiles"
            case .places:      return "Places"
            case .trustCenter: return "Trust Center"
            case .sensors:     return "Sensors"
            case .general:     return "General"
            case .about:       return "About"
            }
        }

        var symbol: String {
            switch self {
            case .overview:    return "gauge.with.dots.needle.67percent"
            case .profiles:    return "person.2"
            case .places:      return "mappin.and.ellipse"
            case .trustCenter: return "lock.shield.fill"
            case .sensors:     return "waveform.badge.magnifyingglass"
            case .general:     return "gearshape"
            case .about:       return "info.circle"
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
                Text("Enclave")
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
        case .overview:    OverviewView(store: store)
        case .profiles:    ProfilesTabView(store: store)
        case .places:      PlacesView(store: store)
        case .trustCenter: TrustCenterView(store: store)
        case .sensors:     SensorsTabView(store: store)
        case .general:     GeneralSettingsView()
        case .about:       AboutView()
        }
    }
}
