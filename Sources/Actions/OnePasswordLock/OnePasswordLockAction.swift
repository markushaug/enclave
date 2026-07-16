import Foundation
import ControlPlaneSDK

/// Locks 1Password vaults when a profile transitions.
///
/// Uses the 1Password CLI (`op`) if installed, otherwise falls back to the
/// desktop app's URL scheme (`onepassword://lock`). The CLI approach lets us
/// verify the outcome via exit code; the URL scheme is fire-and-forget.
///
/// Typical use: attach to a Trusted profile's `onDeactivate` trigger so leaving
/// the office / home network locks the vault automatically. Attach to an
/// Untrusted profile's `onActivate` trigger so entering a hostile environment
/// forces a lock.
///
/// This action has no user-configurable fields — locking is a single verb.
public final class OnePasswordLockAction: BaseAction {

    // MARK: - ControlPlanePlugin

    public override var pluginIdentifier: String  { "com.controlplane.action.onepassword.lock" }
    public override var pluginDisplayName: String { "Lock 1Password" }
    public override var pluginVersion: String     { "1.0.0" }

    // MARK: - ActionPlugin

    public override func execute(
        trigger: ActionTrigger,
        profile: Profile,
        config: [String: String]
    ) async throws {
        // Prefer the CLI when installed — it's verifiable and doesn't touch the GUI.
        for candidate in Self.cliCandidates {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                try await runProcess(executable: candidate, arguments: ["signout", "--all"])
                return
            }
        }
        // Fallback: URL scheme registered by the 1Password desktop app.
        try Self.openLockURL()
    }

    public override func configurationDescriptors() -> [ActionConfigDescriptor] {
        []
    }

    // MARK: - Applicability

    /// Applicable when either the 1Password CLI is present or the desktop app
    /// is installed. We do a cheap file-existence check for both to avoid TCC
    /// prompts at registration time.
    public override class func isApplicable() -> Bool {
        if cliCandidates.contains(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return true
        }
        return FileManager.default.fileExists(atPath: "/Applications/1Password 7 - Password Manager.app")
            || FileManager.default.fileExists(atPath: "/Applications/1Password.app")
    }

    // MARK: - Private

    /// Common install paths for the 1Password CLI, in preference order.
    private static let cliCandidates: [String] = [
        "/opt/homebrew/bin/op",
        "/usr/local/bin/op",
        "/usr/bin/op",
    ]

    private static func openLockURL() throws {
        guard let url = URL(string: "onepassword://lock") else {
            throw OnePasswordLockError.invalidURL
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-g", url.absoluteString]  // -g = don't foreground the app
        process.standardOutput = FileHandle.nullDevice
        process.standardError  = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw OnePasswordLockError.openFailed(status: process.terminationStatus)
        }
    }
}

public enum OnePasswordLockError: LocalizedError {
    case invalidURL
    case openFailed(status: Int32)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "OnePasswordLockAction: invalid onepassword:// URL"
        case .openFailed(let status):
            return "OnePasswordLockAction: /usr/bin/open exited with status \(status)"
        }
    }
}
