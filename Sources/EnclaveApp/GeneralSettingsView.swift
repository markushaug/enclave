import SwiftUI
import AppKit
import ServiceManagement
import EnclaveSDK

struct GeneralSettingsView: View {
    @ObservedObject var store: EnclaveStore

    @AppStorage("com.mhds.enclave.logLevel") private var logLevelRaw: Int = EnclaveLogLevel.off.rawValue

    @State private var launchAtLogin: Bool = LoginItemManager.isEnabled
    @State private var launchAtLoginError: String?

    @State private var cliInstalled: Bool = EnclavectlInstaller.isInstalled
    @State private var cliStatusMessage: String?
    @State private var configSyncMessage: String?

    private var logLevel: Binding<EnclaveLogLevel> {
        Binding(
            get: { EnclaveLogLevel(rawValue: logLevelRaw) ?? .off },
            set: { logLevelRaw = $0.rawValue }
        )
    }

    var body: some View {
        Form {
            Section("Configuration as Code (YAML)") {
                LabeledContent("Folder") {
                    Text(abbreviateHome(store.configDirectoryURL.path))
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                HStack(spacing: 10) {
                    Button {
                        let url = store.configDirectoryURL
                        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Open in Finder", systemImage: "folder")
                    }

                    Button {
                        Task {
                            await store.reloadConfigFromDisk()
                            configSyncMessage = "Reloaded YAML files from disk."
                        }
                    } label: {
                        Label("Reload YAML", systemImage: "arrow.clockwise")
                    }

                    Button {
                        Task {
                            await store.exportConfigToDisk()
                            configSyncMessage = "Exported all profiles, places, and notifications to YAML."
                        }
                    } label: {
                        Label("Export All", systemImage: "square.and.arrow.up")
                    }
                }

                Text("Each profile is saved as `profiles/<name>.yaml` alongside `places.yaml` and `notifications.yaml`. External edits hot-reload automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let msg = configSyncMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            Section("Startup") {
                Toggle("Launch Enclave at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in setLaunchAtLogin(newValue) }
                ))
                .disabled(!LoginItemManager.isSupported)

                if !LoginItemManager.isSupported {
                    Text("Move Enclave.app to /Applications to enable Launch at Login.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let error = launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Command-Line Tool") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("enclavectl")
                            .font(.body.weight(.medium))
                        Text(cliInstalled
                             ? "Installed at ~/.local/bin/enclavectl"
                             : "Not yet installed in ~/.local/bin")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(cliInstalled ? "Reinstall" : "Install") {
                        installCLI()
                    }
                    .disabled(EnclavectlInstaller.bundledPath == nil)
                }

                if let msg = cliStatusMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Diagnostics") {
                Picker("Unified Log level", selection: logLevel) {
                    ForEach(EnclaveLogLevel.allCases, id: \.self) { level in
                        Text(level.label).tag(level)
                    }
                }
                .pickerStyle(.menu)

                HStack {
                    Text("Subsystem: com.mhds.enclave.app")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Console") {
                        _ = NSWorkspace.shared.open(
                            URL(fileURLWithPath: "/System/Applications/Utilities/Console.app")
                        )
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            launchAtLogin = LoginItemManager.isEnabled
            cliInstalled  = EnclavectlInstaller.isInstalled
        }
    }

    @MainActor
    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemManager.setEnabled(enabled)
            launchAtLogin = LoginItemManager.isEnabled
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = "Couldn't update login item: \(error.localizedDescription)"
            launchAtLogin = LoginItemManager.isEnabled
        }
    }

    private func installCLI() {
        switch EnclavectlInstaller.install(notifyOnFirstInstall: false) {
        case .success(let path):
            cliInstalled = EnclavectlInstaller.isInstalled
            cliStatusMessage = "Updated \(path)"
        case .failure(let error):
            cliStatusMessage = error.localizedDescription
        }
    }

    private func abbreviateHome(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
