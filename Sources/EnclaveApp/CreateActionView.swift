import SwiftUI
import AppKit
import UniformTypeIdentifiers
import EnclaveSDK

/// Sheet for creating or editing an action on a profile.
///
/// Replaces raw string fields with native pickers wherever possible (Shortcuts,
/// Running Apps, Printers, Network Locations, On/Off toggles, file browsers).
struct CreateActionView: View {

    let profile: Profile
    @ObservedObject var store: EnclaveStore
    let existingAction: ProfileAction?
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var actionTypeID: String
    @State private var trigger: ActionTrigger
    @State private var configValues: [String: String]
    @State private var minTrustLevel: TrustLevel

    // Shell command action mode (`inline` command vs `file` script path)
    @State private var shellMode: ShellInputMode = .inline

    private enum ShellInputMode: String, CaseIterable {
        case inline
        case file
    }

    // System discovery caches (populated asynchronously on demand)
    @State private var shortcuts: [(name: String, uuid: String)] = []
    @State private var loadingShortcuts = false
    @State private var networkLocations: [String] = []

    private var isEditing: Bool { existingAction != nil }

    init(
        profile: Profile,
        store: EnclaveStore,
        existingAction: ProfileAction? = nil,
        onSave: @escaping () -> Void
    ) {
        self.profile        = profile
        self.store          = store
        self.existingAction = existingAction
        self.onSave         = onSave

        if let a = existingAction {
            _actionTypeID  = State(initialValue: a.actionPluginID)
            _trigger       = State(initialValue: a.trigger)
            _configValues  = State(initialValue: a.config)
            _minTrustLevel = State(initialValue: a.minTrustLevel)
            let hasScriptFile = !(a.config["scriptPath"] ?? "").isEmpty && (a.config["command"] ?? "").isEmpty
            _shellMode     = State(initialValue: hasScriptFile ? .file : .inline)
        } else {
            _actionTypeID  = State(initialValue: "")
            _trigger       = State(initialValue: .onActivate)
            _configValues  = State(initialValue: [:])
            _minTrustLevel = State(initialValue: .untrusted)
            _shellMode     = State(initialValue: .inline)
        }
    }

    private var selectedType: ActionTypeInfo? {
        store.actionTypes.first { $0.id == actionTypeID }
    }

    private var canSave: Bool {
        guard let t = selectedType else { return false }
        if t.id == "com.mhds.enclave.action.shellscript" {
            let cmd = (configValues["command"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let path = (configValues["scriptPath"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return shellMode == .inline ? !cmd.isEmpty : !path.isEmpty
        }
        return t.configDescriptors
            .filter { $0.required }
            .allSatisfy { desc in
                let v = configValues[desc.key] ?? ""
                return !v.trimmingCharacters(in: .whitespaces).isEmpty
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isEditing ? "Edit Action" : "New Action")
                .font(.title3.weight(.semibold))

            Form {
                Section("Action") {
                    Picker("Type", selection: $actionTypeID) {
                        Text("Choose…").tag("")
                        ForEach(store.actionTypes.sorted(by: { $0.displayName < $1.displayName })) { t in
                            Text(t.displayName).tag(t.id)
                        }
                    }
                    .onChange(of: actionTypeID) { oldVal, newVal in
                        guard oldVal != newVal else { return }
                        seedDefaultsForSelectedType()
                        loadAuxDataIfNeeded(for: newVal)
                    }

                    Picker("When", selection: $trigger) {
                        Text("On Activate").tag(ActionTrigger.onActivate)
                        Text("On Deactivate").tag(ActionTrigger.onDeactivate)
                    }
                    .pickerStyle(.segmented)
                }

                if let t = selectedType, (!t.configDescriptors.isEmpty || t.id == "com.mhds.enclave.action.shellscript") {
                    Section("Configuration") {
                        specializedOrGenericConfig(for: t)
                    }
                }

                Section("Security") {
                    Toggle("Only run in Trusted environments", isOn: Binding(
                        get: { minTrustLevel == .trusted },
                        set: { minTrustLevel = $0 ? .trusted : .untrusted }
                    ))
                    Text("Skips this action unless a Trusted profile is active.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isEditing ? "Save" : "Add Action") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 490, height: 470)
        .onAppear {
            if !isEditing && actionTypeID.isEmpty,
               let first = store.actionTypes.sorted(by: { $0.displayName < $1.displayName }).first {
                actionTypeID = first.id
                seedDefaultsForSelectedType()
            }
            loadAuxDataIfNeeded(for: actionTypeID)
        }
    }

    private func seedDefaultsForSelectedType() {
        var next: [String: String] = [:]
        if let t = selectedType {
            for desc in t.configDescriptors {
                if let def = desc.defaultValue { next[desc.key] = def }
            }
        }
        switch actionTypeID {
        case "com.mhds.enclave.action.togglewifi",
             "com.mhds.enclave.action.preventdisplaysleep",
             "com.mhds.enclave.action.preventsystemsleep":
            if next["state"] == nil { next["state"] = "on" }
        case "com.mhds.enclave.action.desktopbackground":
            if next["screen"] == nil { next["screen"] = "all" }
        default:
            break
        }
        configValues = next
    }

    // MARK: - Specialized Native Pickers

    @ViewBuilder
    private func specializedOrGenericConfig(for type: ActionTypeInfo) -> some View {
        switch type.id {
        case "com.mhds.enclave.action.notify":
            LabeledContent("Title") {
                TextField("{{profile}} is now active", text: binding(for: "title", default: "{{profile}} is now active"))
                    .textFieldStyle(.roundedBorder)
            }
            LabeledContent("Message") {
                TextField("Optional body (supports {{profile}}, {{trust}}, {{trigger}})", text: binding(for: "body"))
                    .textFieldStyle(.roundedBorder)
            }
            Toggle("Play notification sound", isOn: Binding(
                get: { (configValues["sound"] ?? "default") != "none" },
                set: { configValues["sound"] = $0 ? "default" : "none" }
            ))
        case "com.mhds.enclave.action.shellscript":
            shellCommandConfigFields
        case "com.mhds.enclave.action.shortcut":
            shortcutConfigFields
        case "com.mhds.enclave.action.togglewifi":
            Picker("Wi-Fi Power", selection: binding(for: "state", default: "on")) {
                Text("Turn On").tag("on")
                Text("Turn Off").tag("off")
            }
            .pickerStyle(.segmented)
        case "com.mhds.enclave.action.preventdisplaysleep",
             "com.mhds.enclave.action.preventsystemsleep":
            Picker("Mode", selection: binding(for: "state", default: "on")) {
                Text("Prevent Sleep").tag("on")
                Text("Allow Normal Sleep").tag("off")
            }
            .pickerStyle(.segmented)
        case "com.mhds.enclave.action.quitapplication":
            quitAppConfigFields
        case "com.mhds.enclave.action.desktopbackground":
            ForEach(type.configDescriptors.filter { $0.key == "imagePath" }, id: \.key) { desc in
                configField(desc)
            }
            Picker("Displays", selection: binding(for: "screen", default: "all")) {
                Text("All Displays").tag("all")
                Text("Main Display Only").tag("main")
            }
            .pickerStyle(.segmented)
        case "com.mhds.enclave.action.defaultprinter":
            printerConfigFields
        case "com.mhds.enclave.action.networklocation":
            networkLocationConfigFields
        default:
            ForEach(type.configDescriptors, id: \.key) { desc in
                configField(desc)
            }
        }
    }

    @ViewBuilder
    private var shellCommandConfigFields: some View {
        Picker("Source", selection: $shellMode) {
            Text("Inline Command").tag(ShellInputMode.inline)
            Text("Script File").tag(ShellInputMode.file)
        }
        .pickerStyle(.segmented)
        .onChange(of: shellMode) { _, mode in
            if mode == .inline {
                configValues.removeValue(forKey: "scriptPath")
                configValues.removeValue(forKey: "arguments")
            } else {
                configValues.removeValue(forKey: "command")
            }
        }

        if shellMode == .inline {
            VStack(alignment: .leading, spacing: 6) {
                Text("Shell Command (`/bin/zsh -lc`)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                TextEditor(text: binding(for: "command"))
                    .font(.system(.callout, design: .monospaced))
                    .disableAutocorrection(true)
                    .frame(minHeight: 74, maxHeight: 110)
                    .padding(4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.primary.opacity(0.15), lineWidth: 1)
                    )

                Text("Example: `ssh-add -D` or `tailscale down`. Env vars: `$ENCLAVE_PROFILE_NAME`, `$ENCLAVE_PROFILE_TRUST`, `$ENCLAVE_TRIGGER`.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else {
            if let t = selectedType {
                ForEach(t.configDescriptors.filter { $0.key != "command" }, id: \.key) { desc in
                    configField(desc)
                }
            }
        }
    }

    @ViewBuilder
    private var shortcutConfigFields: some View {
        if loadingShortcuts {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading Shortcuts…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else if !shortcuts.isEmpty {
            Picker("Shortcut", selection: Binding(
                get: { configValues["shortcutID"] ?? "" },
                set: { newID in
                    configValues["shortcutID"] = newID
                    if let match = shortcuts.first(where: { $0.uuid == newID }) {
                        configValues["shortcutName"] = match.name
                    }
                }
            )) {
                Text("Choose a Shortcut…").tag("")
                ForEach(shortcuts, id: \.uuid) { item in
                    Text(item.name).tag(item.uuid)
                }
            }
        } else {
            LabeledContent("Shortcut UUID") {
                TextField("Shortcut UUID", text: binding(for: "shortcutID"))
                    .textFieldStyle(.roundedBorder)
            }
            LabeledContent("Display Name") {
                TextField("Optional name", text: binding(for: "shortcutName"))
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    @ViewBuilder
    private var quitAppConfigFields: some View {
        let running = NSWorkspace.shared.runningApplications
            .compactMap { app -> (name: String, bundleID: String)? in
                guard app.activationPolicy == .regular,
                      let name = app.localizedName,
                      let bid = app.bundleIdentifier else { return nil }
                return (name, bid)
            }
            .sorted { $0.name < $1.name }

        if !running.isEmpty {
            Picker("Running App", selection: binding(for: "bundleIdentifier")) {
                Text("Choose…").tag("")
                ForEach(running, id: \.bundleID) { app in
                    Text(app.name).tag(app.bundleID)
                }
            }
        }

        LabeledContent("Bundle ID") {
            TextField("com.apple.Safari", text: binding(for: "bundleIdentifier"))
                .textFieldStyle(.roundedBorder)
        }

        Toggle("Force quit immediately", isOn: Binding(
            get: { configValues["force"] == "true" },
            set: { configValues["force"] = $0 ? "true" : "false" }
        ))
    }

    @ViewBuilder
    private var printerConfigFields: some View {
        let printers = NSPrinter.printerNames.sorted()
        if !printers.isEmpty {
            Picker("Printer", selection: binding(for: "printerName")) {
                Text("Choose…").tag("")
                ForEach(printers, id: \.self) { p in
                    Text(p).tag(p)
                }
            }
        }
        LabeledContent("Printer Name") {
            TextField("CUPS printer name", text: binding(for: "printerName"))
                .textFieldStyle(.roundedBorder)
        }
    }

    @ViewBuilder
    private var networkLocationConfigFields: some View {
        if !networkLocations.isEmpty {
            Picker("Location", selection: binding(for: "locationName")) {
                Text("Choose…").tag("")
                ForEach(networkLocations, id: \.self) { loc in
                    Text(loc).tag(loc)
                }
            }
        }
        LabeledContent("Location Name") {
            TextField("Automatic", text: binding(for: "locationName"))
                .textFieldStyle(.roundedBorder)
        }
    }

    private func binding(for key: String, default fallback: String = "") -> Binding<String> {
        Binding(
            get: { configValues[key] ?? fallback },
            set: { configValues[key] = $0 }
        )
    }

    // MARK: - Generic Config Field

    @ViewBuilder
    private func configField(_ desc: ActionConfigDescriptor) -> some View {
        LabeledContent(desc.label) {
            VStack(alignment: .leading, spacing: 4) {
                if let panelConfig = pathPanelConfig(for: desc.key) {
                    HStack(spacing: 6) {
                        TextField(
                            desc.defaultValue ?? "/path/to/file",
                            text: binding(for: desc.key)
                        )
                        .textFieldStyle(.roundedBorder)

                        Button("Browse…") {
                            browse(config: panelConfig, key: desc.key)
                        }
                        .controlSize(.small)
                    }
                } else {
                    TextField(
                        desc.defaultValue ?? (desc.required ? "Required" : "Optional"),
                        text: binding(for: desc.key)
                    )
                    .textFieldStyle(.roundedBorder)
                }

                if !desc.description.isEmpty {
                    Text(desc.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Auxiliary System Loaders

    private func loadAuxDataIfNeeded(for typeID: String) {
        if typeID == "com.mhds.enclave.action.shortcut" && shortcuts.isEmpty {
            loadingShortcuts = true
            Task.detached {
                let loaded = Self.fetchSystemShortcuts()
                await MainActor.run {
                    self.shortcuts = loaded
                    self.loadingShortcuts = false
                }
            }
        } else if typeID == "com.mhds.enclave.action.networklocation" && networkLocations.isEmpty {
            Task.detached {
                let locs = Self.fetchNetworkLocations()
                await MainActor.run {
                    self.networkLocations = locs
                }
            }
        }
    }

    nonisolated private static func fetchSystemShortcuts() -> [(name: String, uuid: String)] {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/shortcuts"),
              let out = runSimpleTool("/usr/bin/shortcuts", ["list", "--show-identifiers"]) else {
            return []
        }
        return out
            .components(separatedBy: .newlines)
            .compactMap { line -> (String, String)? in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasSuffix(")"),
                      let openParen = trimmed.lastIndex(of: "(") else { return nil }
                let uuid = String(trimmed[trimmed.index(after: openParen)..<trimmed.index(before: trimmed.endIndex)])
                let name = trimmed[..<openParen].trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, !uuid.isEmpty else { return nil }
                return (name, uuid)
            }
            .sorted { $0.0 < $1.0 }
    }

    nonisolated private static func fetchNetworkLocations() -> [String] {
        guard FileManager.default.isExecutableFile(atPath: "/usr/sbin/networksetup"),
              let out = runSimpleTool("/usr/sbin/networksetup", ["-listlocations"]) else {
            return []
        }
        return out
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .sorted()
    }

    nonisolated private static func runSimpleTool(_ path: String, _ args: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return nil }
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Path panel configuration

    private func pathPanelConfig(for key: String) -> PathPanelConfig? {
        switch actionTypeID {
        case "com.mhds.enclave.action.open" where key == "path":
            return PathPanelConfig(
                title: "Choose a file or application to open",
                canChooseFiles: true,
                canChooseDirectories: true,
                allowedTypes: nil
            )
        case "com.mhds.enclave.action.openandhide" where key == "path":
            return PathPanelConfig(
                title: "Choose an application to open and hide",
                canChooseFiles: false,
                canChooseDirectories: true,
                allowedTypes: [.applicationBundle]
            )
        case "com.mhds.enclave.action.shellscript" where key == "scriptPath":
            return PathPanelConfig(
                title: "Choose a shell script",
                canChooseFiles: true,
                canChooseDirectories: false,
                allowedTypes: [.shellScript, .unixExecutable, .plainText]
            )
        case "com.mhds.enclave.action.desktopbackground" where key == "imagePath":
            return PathPanelConfig(
                title: "Choose a background image",
                canChooseFiles: true,
                canChooseDirectories: false,
                allowedTypes: [.image]
            )
        case "com.mhds.enclave.action.unmountvolume" where key == "volumePath":
            return PathPanelConfig(
                title: "Choose a volume to unmount",
                canChooseFiles: false,
                canChooseDirectories: true,
                allowedTypes: nil,
                directoryURL: URL(fileURLWithPath: "/Volumes")
            )
        default:
            return nil
        }
    }

    private func browse(config: PathPanelConfig, key: String) {
        let panel = NSOpenPanel()
        panel.title = config.title
        panel.canChooseFiles = config.canChooseFiles
        panel.canChooseDirectories = config.canChooseDirectories
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        if let types = config.allowedTypes {
            panel.allowedContentTypes = types
        }
        if let dir = config.directoryURL {
            panel.directoryURL = dir
        }
        if panel.runModal() == .OK, let url = panel.url {
            configValues[key] = url.path
        }
    }

    // MARK: - Save

    private func save() {
        let cleanedConfig = configValues.filter {
            !$0.value.trimmingCharacters(in: .whitespaces).isEmpty
        }
        Task {
            if let existing = existingAction {
                await store.updateProfileAction(
                    existing,
                    actionPluginID: actionTypeID,
                    trigger: trigger,
                    config: cleanedConfig,
                    minTrustLevel: minTrustLevel
                )
            } else {
                await store.createProfileAction(
                    profileID: profile.id,
                    actionPluginID: actionTypeID,
                    trigger: trigger,
                    config: cleanedConfig,
                    minTrustLevel: minTrustLevel
                )
            }
            onSave()
            dismiss()
        }
    }
}

private struct PathPanelConfig {
    let title: String
    let canChooseFiles: Bool
    let canChooseDirectories: Bool
    let allowedTypes: [UTType]?
    var directoryURL: URL? = nil
}
