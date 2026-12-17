import Foundation

/// Installs and keeps `~/.local/bin/enclavectl` in sync with the bundled CLI binary.
///
/// Called at app launch (`installIfNeeded()`) and available on demand from General Settings.
enum EnclavectlInstaller {

    static let installDir  = URL(fileURLWithPath: NSHomeDirectory())
                                 .appendingPathComponent(".local/bin").path
    static let installPath = (installDir as NSString)
                                 .appendingPathComponent("enclavectl")

    static var isInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: installPath)
    }

    static var bundledPath: String? {
        Bundle.main.path(forAuxiliaryExecutable: "enclavectl")
    }

    static func installIfNeeded() {
        guard let bundled = bundledPath else {
            log("enclavectl not found in app bundle — skipping auto-install", EnclaveLogger.setup)
            return
        }

        let fm = FileManager.default
        let alreadyExists = fm.fileExists(atPath: installPath)
        if alreadyExists, fm.contentsEqual(atPath: bundled, andPath: installPath) {
            log("enclavectl already up to date at \(installPath)", EnclaveLogger.setup)
            return
        }

        switch install(notifyOnFirstInstall: !alreadyExists) {
        case .success(let path):
            log("enclavectl synced to \(path)", EnclaveLogger.setup)
        case .failure(let error):
            logError("enclavectl auto-install failed: \(error)", EnclaveLogger.setup)
        }
    }

    @discardableResult
    static func install(notifyOnFirstInstall: Bool = false) -> Result<String, Error> {
        guard let bundled = bundledPath else {
            return .failure(NSError(
                domain: "EnclavectlInstaller",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "enclavectl binary is not embedded in this app bundle. Build via `make run` to bundle it."]
            ))
        }

        let fm = FileManager.default
        do {
            try fm.createDirectory(
                atPath: installDir,
                withIntermediateDirectories: true,
                attributes: nil
            )
            if fm.fileExists(atPath: installPath) {
                try fm.removeItem(atPath: installPath)
            }
            try fm.copyItem(atPath: bundled, toPath: installPath)
            codesign(path: installPath)
            if notifyOnFirstInstall {
                Notifier.send(
                    title: "enclavectl installed",
                    body: "Command-line tool is available at ~/.local/bin/enclavectl"
                )
            }
            return .success(installPath)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Private

    private static func codesign(path: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        proc.arguments = ["--force", "--sign", "-", path]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError  = FileHandle.nullDevice
        try? proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            log("enclavectl codesign exited \(proc.terminationStatus) — binary may still work", EnclaveLogger.setup)
        }
    }
}
