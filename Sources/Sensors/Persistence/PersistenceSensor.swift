import Foundation
import EnclaveSDK

/// Event-driven (`kqueue`) persistence watchdog inspired by Objective-See's BlockBlock.
///
/// Monitors standard user-space readable persistence locations:
///   - `~/Library/LaunchAgents`
///   - `/Library/LaunchAgents`
///   - `/Library/LaunchDaemons`
///   - `~/.ssh/authorized_keys` (via `~/.ssh`)
///
/// Records a baseline of known filenames on first run. When a new LaunchAgent/Daemon
/// plist appears (or `authorized_keys` changes size/mtime), emits `anomaly = true`
/// and `newItems` without requiring root or EndpointSecurity entitlements.
public final class PersistenceSensor: BaseSensor, @unchecked Sendable {

    public override var pluginIdentifier: String  { "com.mhds.enclave.sensors.persistence" }
    public override var pluginDisplayName: String { "Persistence Watch" }
    public override var pluginVersion: String     { "1.0.0" }

    public static let baselineDefaultsKey = "com.mhds.enclave.sensors.persistence.baseline"

    public override class func isApplicable() -> Bool { true }

    private let stateLock = NSLock()
    private var directoryWatchers: [DispatchSourceFileSystemObject] = []
    private let watcherQueue = DispatchQueue(label: "com.mhds.enclave.persistence", qos: .utility)

    private var watchedDirectories: [URL] {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        return [
            home.appendingPathComponent("Library/LaunchAgents", isDirectory: true),
            URL(fileURLWithPath: "/Library/LaunchAgents", isDirectory: true),
            URL(fileURLWithPath: "/Library/LaunchDaemons", isDirectory: true),
            home.appendingPathComponent(".ssh", isDirectory: true),
        ]
    }

    public override func start() async {
        // Ensure ~/Library/LaunchAgents exists so we can attach a directory descriptor immediately
        let userAgents = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        try? FileManager.default.createDirectory(at: userAgents, withIntermediateDirectories: true)

        setupWatchers()
        evaluateAndPublish()
    }

    public override func stop() async {
        teardownWatchers()
        publishInactive()
    }

    public override func refresh() async {
        evaluateAndPublish()
    }

    /// Snapshots current persistence items as the trusted baseline.
    public static func acceptCurrentAsBaseline() {
        let items = scanCurrentInventory()
        UserDefaults.standard.set(Array(items).sorted(), forKey: baselineDefaultsKey)
    }

    // MARK: - kqueue Directory Watchers

    private func setupWatchers() {
        teardownWatchers()
        var sources: [DispatchSourceFileSystemObject] = []

        for dirURL in watchedDirectories {
            let fd = open(dirURL.path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete, .attrib],
                queue: watcherQueue
            )
            source.setEventHandler { [weak self] in
                self?.evaluateAndPublish()
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
            sources.append(source)
        }

        stateLock.withLock {
            directoryWatchers = sources
        }
    }

    private func teardownWatchers() {
        let old = stateLock.withLock { () -> [DispatchSourceFileSystemObject] in
            let copy = directoryWatchers
            directoryWatchers.removeAll()
            return copy
        }
        for s in old { s.cancel() }
    }

    // MARK: - Inventory & Baseline Comparison

    private static func scanCurrentInventory() -> Set<String> {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let launchDirs: [(label: String, path: String)] = [
            ("~/Library/LaunchAgents", "\(home)/Library/LaunchAgents"),
            ("/Library/LaunchAgents",  "/Library/LaunchAgents"),
            ("/Library/LaunchDaemons", "/Library/LaunchDaemons"),
        ]

        var inventory = Set<String>()
        for (label, path) in launchDirs {
            guard let files = try? fm.contentsOfDirectory(atPath: path) else { continue }
            for file in files where file.hasSuffix(".plist") && !file.hasPrefix(".") {
                inventory.insert("\(label)/\(file)")
            }
        }

        // Also fingerprint ~/.ssh/authorized_keys modification time + byte size (never reading private keys)
        let authKeysPath = "\(home)/.ssh/authorized_keys"
        if let attrs = try? fm.attributesOfItem(atPath: authKeysPath) {
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            let mtime = Int((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
            inventory.insert("~/.ssh/authorized_keys [size=\(size),mtime=\(mtime)]")
        }

        return inventory
    }

    private func evaluateAndPublish() {
        let current = Self.scanCurrentInventory()

        let baselineSet: Set<String>
        if let saved = UserDefaults.standard.stringArray(forKey: Self.baselineDefaultsKey) {
            baselineSet = Set(saved)
        } else {
            // First launch: record current system state as baseline so we only alert on NEW additions
            UserDefaults.standard.set(Array(current).sorted(), forKey: Self.baselineDefaultsKey)
            baselineSet = current
        }

        let added = current.subtracting(baselineSet).sorted()
        // Format human-friendly item names (strip internal authorized_keys metadata suffix)
        let friendlyAdded = added.map { item -> String in
            if item.hasPrefix("~/.ssh/authorized_keys") {
                return "~/.ssh/authorized_keys (modified)"
            }
            return item
        }

        let readings: [SensorReading] = [
            SensorReading(key: "anomaly",    label: "New persistence item", value: .boolean(!friendlyAdded.isEmpty)),
            SensorReading(key: "newItems",   label: "Unexpected items",     value: .strings(friendlyAdded)),
            SensorReading(key: "totalItems", label: "Total tracked items",  value: .number(Double(current.count))),
        ]
        publishSnapshot(readings: readings, isActive: true)
    }
}
