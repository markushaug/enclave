import SwiftUI
import EnclaveSDK

/// Lists the actions attached to a profile, with controls to add / edit / test / remove / toggle.
struct ActionsListView: View {

    let profile: Profile
    @ObservedObject var store: EnclaveStore

    @State private var selectedActionIDs   = Set<UUID>()
    @State private var showingCreateAction = false
    @State private var editingAction: ProfileAction? = nil

    private var actions: [ProfileAction] { store.actions(for: profile.id) }

    private var singleSelection: ProfileAction? {
        guard selectedActionIDs.count == 1,
              let id = selectedActionIDs.first
        else { return nil }
        return actions.first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            if actions.isEmpty {
                emptyState
            } else {
                actionTable
            }
            Divider()
            toolbar
        }
        .sheet(isPresented: $showingCreateAction) {
            CreateActionView(profile: profile, store: store) {}
        }
        .sheet(item: $editingAction) { action in
            CreateActionView(profile: profile, store: store, existingAction: action) {}
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "bolt.shield")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
            Text("No actions yet")
                .font(.headline)
                .foregroundStyle(.secondary)
            Button("Add Action") { showingCreateAction = true }
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Table

    private var actionTable: some View {
        Table(actions, selection: $selectedActionIDs) {
            TableColumn("") { action in
                Toggle("", isOn: Binding(
                    get: { action.enabled },
                    set: { enabled in Task { await store.setProfileActionEnabled(action, enabled: enabled) } }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
            }
            .width(24)

            TableColumn("Action") { action in
                HStack(spacing: 6) {
                    Text(store.actionType(for: action.actionPluginID)?.displayName ?? action.actionPluginID)
                        .lineLimit(1)
                    if action.minTrustLevel == .trusted {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                            .help("Only runs in Trusted environments")
                    }
                }
            }
            .width(min: 140, ideal: 175, max: 230)

            TableColumn("When") { action in
                Text(action.trigger == .onActivate ? "On Activate" : "On Deactivate")
                    .font(.callout)
                    .foregroundStyle(action.trigger == .onActivate ? .green : .orange)
            }
            .width(108)

            TableColumn("Details") { action in
                Text(friendlyConfigSummary(action))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            if ids.count == 1, let action = actions.first(where: { ids.contains($0.id) }) {
                Button("Run Now") {
                    Task { await store.runProfileAction(action) }
                }
                Button("Edit Action…") {
                    editingAction = action
                }
                Divider()
            }
            Button("Delete", role: .destructive) {
                let toDelete = actions.filter { ids.contains($0.id) }
                Task {
                    for a in toDelete { await store.deleteProfileAction(a) }
                    selectedActionIDs.removeAll()
                }
            }
        }
        .background(
            TableDoubleClickHandler {
                guard let action = singleSelection else { return }
                editingAction = action
            }
        )
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 0) {
            Button(action: { showingCreateAction = true }) {
                Image(systemName: "plus").frame(width: 28, height: 24)
            }
            .buttonStyle(.borderless)
            .help("Add action")

            Button(action: {
                let toDelete = actions.filter { selectedActionIDs.contains($0.id) }
                Task {
                    for a in toDelete { await store.deleteProfileAction(a) }
                    selectedActionIDs.removeAll()
                }
            }) {
                Image(systemName: "minus").frame(width: 28, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(selectedActionIDs.isEmpty)
            .help("Remove selected actions")

            Button(action: {
                guard let action = singleSelection else { return }
                editingAction = action
            }) {
                Image(systemName: "pencil").frame(width: 28, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(singleSelection == nil)
            .help("Edit selected action")

            Button(action: {
                guard let action = singleSelection else { return }
                Task { await store.runProfileAction(action) }
            }) {
                Image(systemName: "play.fill").frame(width: 28, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(singleSelection == nil)
            .help("Run selected action now")

            Spacer()

            Text("\(actions.count) action\(actions.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.trailing, 8)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 4)
    }

    // MARK: - Friendly Config Summary

    private func friendlyConfigSummary(_ action: ProfileAction) -> String {
        let cfg = action.config
        switch action.actionPluginID {
        case "com.mhds.enclave.action.notify":
            let t = cfg["title"] ?? "Notification"
            if let b = cfg["body"], !b.isEmpty { return "\(t) — \(b)" }
            return t
        case "com.mhds.enclave.action.shortcut":
            if let name = cfg["shortcutName"], !name.isEmpty { return name }
            return cfg["shortcutID"] ?? "—"
        case "com.mhds.enclave.action.togglewifi":
            return (cfg["state"]?.lowercased() == "off") ? "Turn Wi-Fi Off" : "Turn Wi-Fi On"
        case "com.mhds.enclave.action.preventdisplaysleep",
             "com.mhds.enclave.action.preventsystemsleep":
            return (cfg["state"]?.lowercased() == "off") ? "Allow Sleep" : "Prevent Sleep"
        case "com.mhds.enclave.action.quitapplication":
            let bid = cfg["bundleIdentifier"] ?? "—"
            return (cfg["force"] == "true") ? "\(bid) (force)" : bid
        case "com.mhds.enclave.action.open",
             "com.mhds.enclave.action.openandhide":
            if let path = cfg["path"] { return (path as NSString).lastPathComponent }
        case "com.mhds.enclave.action.shellscript":
            if let cmd = cfg["command"], !cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let firstLine = cmd.components(separatedBy: .newlines).first ?? cmd
                return "$ \(firstLine)"
            }
            if let path = cfg["scriptPath"] {
                let base = (path as NSString).lastPathComponent
                if let args = cfg["arguments"], !args.isEmpty { return "\(base) \(args)" }
                return base
            }
        case "com.mhds.enclave.action.openurl":
            return cfg["url"] ?? "—"
        case "com.mhds.enclave.action.mountvolume":
            return cfg["serverURL"] ?? "—"
        case "com.mhds.enclave.action.unmountvolume":
            return cfg["volumePath"] ?? "—"
        case "com.mhds.enclave.action.defaultprinter":
            return cfg["printerName"] ?? "—"
        case "com.mhds.enclave.action.networklocation":
            return cfg["locationName"] ?? "—"
        case "com.mhds.enclave.action.desktopbackground":
            if let path = cfg["imagePath"] { return (path as NSString).lastPathComponent }
        case "com.mhds.enclave.action.speak":
            if let text = cfg["text"] { return "\"\(text)\"" }
        default:
            break
        }
        if cfg.isEmpty { return "—" }
        return cfg
            .sorted { $0.key < $1.key }
            .map { "\($0.key): \($0.value)" }
            .joined(separator: "  ")
    }
}
