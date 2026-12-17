import Foundation
import CoreGraphics
import Darwin
import EnclaveSDK

/// Detects active incoming remote sessions (SSH / remote TTY logins via Darwin `utmpx`,
/// and active macOS Screen Sharing / Remote Desktop observation).
///
/// Zero permissions and zero subprocess overhead — `getutxent()` reads the in-memory/file
/// user accounting database directly in microseconds.
public final class RemoteSessionSensor: BaseSensor, @unchecked Sendable {

    public override var pluginIdentifier: String  { "com.mhds.enclave.sensors.remotesession" }
    public override var pluginDisplayName: String { "Remote Access Watch" }
    public override var pluginVersion: String     { "1.0.0" }

    public override class func isApplicable() -> Bool { true }

    private let pollInterval: TimeInterval = 5
    private var pollTask: Task<Void, Never>?

    public override func start() async {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                self.tick()
                try? await Task.sleep(nanoseconds: UInt64(self.pollInterval * 1_000_000_000))
            }
        }
    }

    public override func stop() async {
        pollTask?.cancel()
        pollTask = nil
        publishInactive()
    }

    public override func refresh() async {
        tick()
    }

    private func tick() {
        let sshList = activeRemoteLogins()
        let screenShared = isScreenSharingActive()
        let anyRemote = !sshList.isEmpty || screenShared

        let readings: [SensorReading] = [
            SensorReading(key: "active",        label: "Remote access active",  value: .boolean(anyRemote)),
            SensorReading(key: "sshActive",     label: "Remote SSH active",     value: .boolean(!sshList.isEmpty)),
            SensorReading(key: "sshSessions",   label: "SSH sessions",          value: .strings(sshList)),
            SensorReading(key: "screenSharing", label: "Screen sharing active", value: .boolean(screenShared)),
        ]
        publishSnapshot(readings: readings, isActive: true)
    }

    /// Reads Darwin's `utmpx` database for `USER_PROCESS` entries that carry a non-empty
    /// remote `ut_host` (local Terminal tabs have an empty `ut_host`; incoming SSH sessions
    /// populate `ut_host` with the remote client's IP or hostname).
    private func activeRemoteLogins() -> [String] {
        var sessions: [String] = []
        setutxent()
        defer { endutxent() }

        while let entryPtr = getutxent() {
            let entry = entryPtr.pointee
            guard entry.ut_type == Int16(USER_PROCESS) else { continue }

            let host = withUnsafePointer(to: entry.ut_host) { ptr -> String in
                let raw = UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self)
                return String(cString: raw)
            }.trimmingCharacters(in: .whitespacesAndNewlines)

            guard !host.isEmpty else { continue }

            let user = withUnsafePointer(to: entry.ut_user) { ptr -> String in
                let raw = UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self)
                return String(cString: raw)
            }
            let tty = withUnsafePointer(to: entry.ut_line) { ptr -> String in
                let raw = UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self)
                return String(cString: raw)
            }
            sessions.append("\(user)@\(host) (\(tty))")
        }
        return sessions.sorted()
    }

    private func isScreenSharingActive() -> Bool {
        guard let sessionDict = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            return false
        }
        // Check WindowServer remote/screen-sharing session flags if present
        if let remote = sessionDict["kCGSSessionOnConsoleKey"] as? Bool, !remote {
            return true
        }
        return false
    }
}
