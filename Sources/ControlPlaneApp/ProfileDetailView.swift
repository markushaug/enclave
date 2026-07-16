import SwiftUI
import ControlPlaneSDK

/// Detail panel for a single selected profile: metadata editor + Rules/Actions tabs.
struct ProfileDetailView: View {

    let profile: Profile
    @ObservedObject var store: ControlPlaneStore

    @State private var editName: String
    @State private var editThreshold: Double
    @State private var editExclusive: Bool
    @State private var editTrust: TrustLevel
    @State private var detailTab = 0

    init(profile: Profile, store: ControlPlaneStore) {
        self.profile = profile
        self.store = store
        _editName      = State(initialValue: profile.name)
        _editThreshold = State(initialValue: profile.confidenceThreshold)
        _editExclusive = State(initialValue: profile.exclusive)
        _editTrust     = State(initialValue: profile.trustLevel)
    }

    private var rules:   [Rule]          { store.rules(for: profile.id) }
    private var actions: [ProfileAction] { store.actions(for: profile.id) }
    private var isActive: Bool           { store.isActive(profile.id) }

    private var isDirty: Bool {
        editName != profile.name
        || editThreshold != profile.confidenceThreshold
        || editExclusive != profile.exclusive
        || editTrust != profile.trustLevel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            TabView(selection: $detailTab) {
                RulesListView(profile: profile, store: store)
                    .tabItem { Text("Rules (\(rules.count))") }
                    .tag(0)
                ActionsListView(profile: profile, store: store)
                    .tabItem { Text("Actions (\(actions.count))") }
                    .tag(1)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                TrustBadge(level: editTrust)
                    .font(.title3)

                TextField("Profile name", text: $editName)
                    .textFieldStyle(.plain)
                    .font(.title2.weight(.semibold))
                    .onSubmit { saveIfChanged() }

                Spacer()

                statusPill
            }

            HStack(spacing: 24) {
                Picker("Trust", selection: $editTrust) {
                    ForEach(TrustLevel.allCases, id: \.self) { level in
                        Label(level.displayName, systemImage: level.symbolName).tag(level)
                    }
                }
                .frame(maxWidth: 220)

                HStack(spacing: 6) {
                    Text("Threshold")
                        .foregroundStyle(.secondary)
                    Slider(value: $editThreshold, in: 0.1...5.0, step: 0.1)
                        .frame(maxWidth: 160)
                    Text(String(format: "%.1f", editThreshold))
                        .monospacedDigit()
                        .frame(width: 30, alignment: .leading)
                        .foregroundStyle(.secondary)
                }

                Toggle("Exclusive", isOn: $editExclusive)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Spacer()

                if isDirty {
                    Button("Save") { saveIfChanged() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
            .font(.callout)

            confidenceBar
        }
        .padding()
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isActive ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 8, height: 8)
            Text(isActive ? "Active" : "Inactive")
                .font(.caption)
                .foregroundStyle(isActive ? .primary : .secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 999, style: .continuous)
                .fill(Color.secondary.opacity(0.12))
        )
    }

    /// Current combined confidence vs the activation threshold, shown as a live bar.
    private var confidenceBar: some View {
        let current   = store.currentConfidence(for: profile.id)
        let threshold = editThreshold
        let fraction  = threshold > 0 ? min(current / threshold, 1.0) : 0

        let color: Color = isActive   ? .green
                         : fraction >= 0.5 ? .orange
                         : .secondary

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Confidence")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.2f / %.2f", current, threshold))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.secondary.opacity(0.15))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color)
                        .frame(width: max(2, geo.size.width * fraction))
                }
            }
            .frame(height: 6)
        }
        .help("Current confidence toward this profile's activation threshold")
    }

    private func saveIfChanged() {
        let trimmed = editName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        Task {
            await store.updateProfile(
                profile,
                name: trimmed,
                confidenceThreshold: editThreshold,
                exclusive: editExclusive,
                trustLevel: editTrust
            )
        }
    }
}

// MARK: - Trust badge

/// Small pill-shaped badge summarising a profile's trust level.
struct TrustBadge: View {
    let level: TrustLevel

    var body: some View {
        Label(level.displayName, systemImage: level.symbolName)
            .labelStyle(.iconOnly)
            .foregroundStyle(color)
            .help("Trust level: \(level.displayName)")
    }

    private var color: Color {
        switch level {
        case .trusted:   return .green
        case .untrusted: return .red
        case .unknown:   return .secondary
        }
    }
}
