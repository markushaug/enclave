import Foundation
import EnclaveSDK

/// Runs either an inline shell command (`/bin/zsh -lc <command>`) or a script file on disk.
///
/// Injects `ENCLAVE_PROFILE_ID`, `ENCLAVE_PROFILE_NAME`, `ENCLAVE_PROFILE_TRUST`,
/// and `ENCLAVE_TRIGGER`, and ensures `/opt/homebrew/bin` and `~/.local/bin` are on `PATH`.
/// YAML shorthand: `type: shell` with `command: "..."` (or `scriptPath: "/path/to/script.sh"`).
public final class ShellScriptAction: BaseAction {

    public override var pluginIdentifier: String  { "com.mhds.enclave.action.shellscript" }
    public override var pluginDisplayName: String { "Run Shell Command" }
    public override var pluginVersion: String     { "1.1.0" }

    public override func execute(
        trigger: ActionTrigger,
        profile: Profile,
        config: [String: String]
    ) async throws {
        let existingPath = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let homeBin = (NSHomeDirectory() as NSString).appendingPathComponent(".local/bin")
        let enrichedPath = "/opt/homebrew/bin:/usr/local/bin:\(homeBin):\(existingPath)"

        let env: [String: String] = [
            "PATH":                  enrichedPath,
            "ENCLAVE_PROFILE_ID":    profile.id.uuidString,
            "ENCLAVE_PROFILE_NAME":  profile.name,
            "ENCLAVE_PROFILE_TRUST": profile.trustLevel.rawValue,
            "ENCLAVE_TRIGGER":       trigger.rawValue,
        ]

        if let inlineCommand = config["command"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !inlineCommand.isEmpty {
            try await runProcess(
                executable: "/bin/zsh",
                arguments: ["-lc", inlineCommand],
                environment: env
            )
            return
        }

        guard let rawPath = config["scriptPath"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawPath.isEmpty else {
            throw ShellScriptActionError.missingCommandOrScript
        }
        let scriptPath = (rawPath as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: scriptPath) else {
            throw ShellScriptActionError.scriptNotFound(path: scriptPath)
        }

        let args: [String]
        if let argString = config["arguments"], !argString.isEmpty {
            args = argString.split(whereSeparator: \.isWhitespace).map(String.init)
        } else {
            args = []
        }

        if FileManager.default.isExecutableFile(atPath: scriptPath) {
            try await runProcess(executable: scriptPath, arguments: args, environment: env)
        } else {
            // Convenience: run non-chmodded .sh scripts through /bin/zsh automatically
            try await runProcess(executable: "/bin/zsh", arguments: [scriptPath] + args, environment: env)
        }
    }

    public override func configurationDescriptors() -> [ActionConfigDescriptor] {
        [
            ActionConfigDescriptor(
                key: "command",
                label: "Shell Command",
                description: "Inline zsh command to run (e.g. `ssh-add -D` or `tailscale up`).",
                required: false
            ),
            ActionConfigDescriptor(
                key: "scriptPath",
                label: "Script File",
                description: "Path to a shell script file (used when no inline command is set).",
                required: false
            ),
            ActionConfigDescriptor(
                key: "arguments",
                label: "Arguments",
                description: "Optional arguments passed when running a script file.",
                required: false
            ),
        ]
    }
}

public enum ShellScriptActionError: LocalizedError {
    case missingCommandOrScript
    case scriptNotFound(path: String)

    public var errorDescription: String? {
        switch self {
        case .missingCommandOrScript:
            return "Run Shell Command: provide either an inline command or a script file path."
        case .scriptNotFound(let path):
            return "Run Shell Command: script not found at \(path)"
        }
    }
}
