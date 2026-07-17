import Foundation
import CoreLocation
import CoreWLAN
import EnclaveSDK

/// Passive gateway-MAC monitoring for basic ARP-spoof detection.
///
/// Every 15s (when enabled via TrustCenterSettings), the sensor:
///
///   1. Reads the current default gateway IPv4 address from `netstat -rn`.
///   2. Reads that IP's MAC address from `/usr/sbin/arp -an`.
///   3. Looks up a baseline `(ssid, coarse-location) → gatewayMAC` map in
///      UserDefaults.
///   4. Compares: if a baseline exists for the current context *and* the
///      observed MAC differs, emits `anomaly = true` with a `reason` string.
///      Otherwise records or refreshes the baseline and emits `anomaly = false`.
///
/// Design notes:
///   - "Coarse location" = latitude/longitude rounded to 3 decimal places
///     (~110m grid cells). This lets the same-SSID-different-café pattern
///     surface as a mismatch, but tolerates a laptop moving around a room.
///   - When either SSID or location is unavailable (Location Services off,
///     no Wi-Fi association, on Ethernet), the sensor stays passive and does
///     NOT flag anomalies — false-positive avoidance beats coverage here.
///   - Shells out to system tools rather than binding raw route sockets. This
///     is deliberately best-effort. If you need packet-level detection, build
///     it as its own sensor with proper entitlements.
///   - Sensor is applicable on any Mac but only *does anything* when
///     TrustCenterSettings.arpWatchEnabled is true. Cheap to leave loaded.
///
/// This sensor does not open any network connections of its own and does not
/// need network entitlements. It requires:
///   - Location Services permission (already requested by LocationSensor).
///   - Access to `/usr/sbin/arp` and `/usr/sbin/netstat` (present on every Mac).
public final class ArpWatchSensor: BaseSensor {

    // MARK: - Plugin metadata

    public override var pluginIdentifier: String  { "com.mhds.enclave.sensors.arpwatch" }
    public override var pluginDisplayName: String { "ARP Watch" }
    public override var pluginVersion: String     { "1.0.0" }

    public override class func isApplicable() -> Bool { true }

    // MARK: - Config

    private let pollInterval: TimeInterval = 15
    private static let baselineDefaultsKey = "com.mhds.enclave.sensors.arpwatch.baseline"

    // MARK: - State

    private var pollTask: Task<Void, Never>?
    private let wifi = CWWiFiClient.shared()
    private let locationManager = CLLocationManager()

    // MARK: - Lifecycle

    public override func start() async {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                await self.tick()
                try? await Task.sleep(nanoseconds: UInt64(self.pollInterval * 1_000_000_000))
            }
        }
    }

    public override func stop() async {
        pollTask?.cancel()
        pollTask = nil
        publishInactive()
    }

    // MARK: - Tick

    private func tick() async {
        // Cheap early-out when the whole feature is off.
        guard TrustCenterSettings.shared.arpWatchEnabled else {
            publishSnapshot(readings: passiveReadings(), isActive: true)
            return
        }

        let gatewayIP  = readDefaultGatewayIP()
        let gatewayMAC = gatewayIP.flatMap { readARP(for: $0) }
        let ssid       = currentSSID()
        let locCell    = currentLocationCell()

        var anomaly = false
        var reason: String = ""

        if let mac = gatewayMAC, let ssid, let locCell {
            let key = baselineKey(ssid: ssid, cell: locCell)
            var baseline = loadBaseline()
            if let stored = baseline[key] {
                if stored.caseInsensitiveCompare(mac) != .orderedSame {
                    anomaly = true
                    reason = "Gateway MAC changed for known SSID/location (was \(stored), now \(mac))"
                }
            } else {
                // First observation for this (ssid, location) — record it.
                baseline[key] = mac
                saveBaseline(baseline)
                reason = "Baseline recorded for \(ssid)"
            }
        } else if gatewayMAC == nil {
            reason = "No gateway MAC observable (Ethernet cold or arp cache empty)"
        } else if ssid == nil {
            reason = "No Wi-Fi association — cannot key baseline"
        } else if locCell == nil {
            reason = "Location unavailable — cannot key baseline"
        }

        let readings: [SensorReading] = [
            SensorReading(key: "anomaly",
                          label: "Anomaly detected",
                          value: .boolean(anomaly)),
            SensorReading(key: "reason",
                          label: "Reason",
                          value: .string(reason)),
            SensorReading(key: "gatewayIP",
                          label: "Gateway IP",
                          value: .string(gatewayIP ?? "")),
            SensorReading(key: "gatewayMAC",
                          label: "Gateway MAC",
                          value: .string(gatewayMAC ?? "")),
            SensorReading(key: "ssid",
                          label: "Current SSID",
                          value: .string(ssid ?? "")),
            SensorReading(key: "locationCell",
                          label: "Location cell",
                          value: .string(locCell ?? "")),
        ]
        publishSnapshot(readings: readings, isActive: true)
    }

    /// Readings emitted when ARP watch is disabled — just a flat "off" state
    /// so consumers (like Backend's degradation gate) don't misinterpret an
    /// absent snapshot as a fresh anomaly.
    private func passiveReadings() -> [SensorReading] {
        [
            SensorReading(key: "anomaly", label: "Anomaly detected", value: .boolean(false)),
            SensorReading(key: "reason",  label: "Reason",           value: .string("ARP watch disabled in Trust Center")),
        ]
    }

    // MARK: - Baseline persistence

    private func baselineKey(ssid: String, cell: String) -> String {
        "\(ssid)::\(cell)"
    }

    private func loadBaseline() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: Self.baselineDefaultsKey) as? [String: String] ?? [:]
    }

    private func saveBaseline(_ map: [String: String]) {
        UserDefaults.standard.set(map, forKey: Self.baselineDefaultsKey)
    }

    // MARK: - System reads

    /// Parse `netstat -rn -f inet` looking for the first `default` route whose
    /// gateway is a real IPv4 address. macOS lists VPN and utun routes as
    /// default too — those have interface names (like `utun13`) in the
    /// gateway column, which we deliberately skip. If only tunnels are
    /// available we return nil rather than guessing.
    private func readDefaultGatewayIP() -> String? {
        guard let output = runProcess("/usr/sbin/netstat", ["-rn", "-f", "inet"]) else { return nil }
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.first == "default", parts.count >= 2 else { continue }
            let gateway = String(parts[1])
            if isIPv4Address(gateway) {
                return gateway
            }
        }
        return nil
    }

    /// Basic dotted-quad shape check — cheap filter to reject interface names.
    private func isIPv4Address(_ s: String) -> Bool {
        let parts = s.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let n = Int(part), (0...255).contains(n) else { return false }
            return true
        }
    }

    /// Parse `arp -an` for the MAC associated with `ip`.
    /// Line format: `? (192.168.1.1) at aa:bb:cc:dd:ee:ff on en0 ifscope [ethernet]`
    private func readARP(for ip: String) -> String? {
        guard let output = runProcess("/usr/sbin/arp", ["-an"]) else { return nil }
        let needle = "(\(ip))"
        for line in output.split(separator: "\n") {
            guard line.contains(needle) else { continue }
            // Split on whitespace and pluck the MAC — the token after "at".
            let tokens = line.split(separator: " ", omittingEmptySubsequences: true)
            guard let atIdx = tokens.firstIndex(of: "at"), atIdx + 1 < tokens.count else { continue }
            let candidate = String(tokens[atIdx + 1])
            // `arp -an` prints "(incomplete)" when the entry is stale — filter that out.
            if candidate.hasPrefix("(") { return nil }
            return candidate
        }
        return nil
    }

    private func currentSSID() -> String? {
        guard let interface = wifi.interface(), let ssid = interface.ssid(), !ssid.isEmpty else {
            return nil
        }
        return ssid
    }

    /// Round latitude and longitude to 3 decimal places (~110m).
    /// Returns nil if no fresh location is available.
    private func currentLocationCell() -> String? {
        // We rely on the LocationSensor having already primed authorization.
        // If we haven't got a fix, `location` is nil.
        guard let location = locationManager.location else { return nil }
        // Ignore stale fixes older than 5 minutes.
        guard abs(location.timestamp.timeIntervalSinceNow) < 300 else { return nil }
        let lat = (location.coordinate.latitude  * 1000).rounded() / 1000
        let lon = (location.coordinate.longitude * 1000).rounded() / 1000
        return String(format: "%.3f,%.3f", lat, lon)
    }

    /// Synchronous process runner. Blocks the caller (which is fine — we run
    /// inside a background Task and only for short-lived system tools).
    private func runProcess(_ path: String, _ arguments: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = arguments
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError  = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            return nil
        }
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }
}
