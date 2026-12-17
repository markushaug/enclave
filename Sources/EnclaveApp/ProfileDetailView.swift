import SwiftUI
import EnclaveSDK

/// Responsive detail panel for a single selected profile:
/// auto-saving header + Visual Boolean Conditions / Actions / YAML Code tabs.
struct ProfileDetailView: View {

    let profile: Profile
    @ObservedObject var store: EnclaveStore

    private enum DetailPane: Int {
        case conditions = 0
        case actions    = 1
        case yaml       = 2
    }

    @State private var editName: String
    @State private var editExclusive: Bool
    @State private var editTrust: TrustLevel
    @State private var activePane: DetailPane = .conditions
    @State private var yamlFileURL: URL

    init(profile: Profile, store: EnclaveStore) {
        self.profile = profile
        self.store = store
        _editName      = State(initialValue: profile.name)
        _editExclusive = State(initialValue: profile.exclusive)
        _editTrust     = State(initialValue: profile.trustLevel)
        let defaultURL = store.configDirectoryURL
            .appendingPathComponent("profiles/\(ConfigCodeCodec.slugify(profile.name)).yaml")
        _yamlFileURL   = State(initialValue: defaultURL)
    }

    private var conditionTree: ConditionGroup  { store.conditionTree(for: profile) }
    private var leafCount:     Int             { conditionTree.allLeaves().count }
    private var actions:       [ProfileAction] { store.actions(for: profile.id) }
    private var isActive:      Bool            { store.isActive(profile.id) }
    private var isPinned:      Bool            { store.isPinned(profile.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            paneContent
        }
        .task(id: profile.name) {
            yamlFileURL = await store.profileFileURL(for: profile)
        }
        .onChange(of: profile.name) { _, newName in
            if editName != newName { editName = newName }
        }
        .onChange(of: profile.trustLevel) { _, newTrust in
            if editTrust != newTrust { editTrust = newTrust }
        }
        .onChange(of: profile.exclusive) { _, newExcl in
            if editExclusive != newExcl { editExclusive = newExcl }
        }
        .onDisappear { commitMetadataIfNeeded() }
    }

    // MARK: - Responsive Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                TrustBadge(level: editTrust)
                    .font(.title3)

                TextField("Profile name", text: $editName)
                    .textFieldStyle(.plain)
                    .font(.title2.weight(.semibold))
                    .onSubmit { commitMetadataIfNeeded() }

                Spacer(minLength: 8)

                statusPill

                Button {
                    Task { await store.togglePin(profile) }
                } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .help(isPinned ? "Unpin profile (return to boolean conditions)" : "Pin profile active")
            }

            // Adapts gracefully between wide single-row and compact stacked layout
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 14) {
                    trustPicker
                    exclusiveToggle
                    Spacer(minLength: 12)
                    panePicker
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 14) {
                        trustPicker
                        exclusiveToggle
                        Spacer()
                    }
                    panePicker
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var trustPicker: some View {
        Picker("", selection: $editTrust) {
            ForEach(TrustLevel.allCases, id: \.self) { level in
                Text(level.displayName).tag(level)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .onChange(of: editTrust) { _, _ in commitMetadata() }
    }

    private var exclusiveToggle: some View {
        Toggle("Exclusive", isOn: $editExclusive)
            .toggleStyle(.checkbox)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize()
            .help("Suppresses other active profiles when this profile matches")
            .onChange(of: editExclusive) { _, _ in commitMetadata() }
    }

    private var panePicker: some View {
        Picker("", selection: $activePane) {
            Text("Conditions (\(leafCount))").tag(DetailPane.conditions)
            Text("Actions (\(actions.count))").tag(DetailPane.actions)
            Text("YAML").tag(DetailPane.yaml)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder
    private var paneContent: some View {
        switch activePane {
        case .conditions:
            BooleanConditionsEditorView(
                rootGroup: conditionTree,
                store: store
            ) { updatedTree in
                Task {
                    await store.updateProfileConditionTree(profile, tree: updatedTree)
                }
            }

        case .actions:
            ActionsListView(profile: profile, store: store)

        case .yaml:
            YAMLCodeEditorView(
                title: profile.name,
                fileURL: yamlFileURL,
                canonicalYAML: store.profileYAML(for: profile),
                validate: { text in
                    do {
                        _ = try ConfigCodeCodec.decodeProfile(text)
                        return nil
                    } catch {
                        return error.localizedDescription
                    }
                },
                onApply: { text in
                    let saved = try await store.applyProfileYAML(text, for: profile)
                    yamlFileURL = await store.profileFileURL(for: saved)
                }
            )
        }
    }

    private var statusPill: some View {
        let dotColor: Color = isPinned ? .accentColor : (isActive ? .green : .secondary.opacity(0.4))
        let label = isPinned ? "Pinned" : (isActive ? "Active" : "Inactive")

        return HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(isActive ? .primary : .secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(Color.secondary.opacity(0.11))
        )
        .fixedSize()
    }

    // MARK: - Persistence

    private func commitMetadataIfNeeded() {
        let trimmed = editName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            editName = profile.name
            return
        }
        if trimmed != profile.name
            || editExclusive != profile.exclusive
            || editTrust != profile.trustLevel {
            commitMetadata()
        }
    }

    private func commitMetadata() {
        let trimmed = editName.trimmingCharacters(in: .whitespaces)
        let validName = trimmed.isEmpty ? profile.name : trimmed
        Task {
            await store.updateProfile(
                profile,
                name: validName,
                exclusive: editExclusive,
                trustLevel: editTrust
            )
            yamlFileURL = await store.profileFileURL(for: profile)
        }
    }
}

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
        case .untrusted: return .secondary
        }
    }
}
