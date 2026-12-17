import Foundation
import SystemConfiguration
import Darwin
import EnclaveSDK

/// Observes VPN / encrypted tunnel interfaces (`utun*`, `ipsec*`, `ppp*`) and
/// macOS system HTTP/HTTPS/SOCKS/PAC proxy configuration via `SCDynamicStore`.
///
/// Useful both as a profile rule (e.g. `vpnActive == false` on public Wi-Fi)
/// and as a security watchdog when malware or a rogue script silently enables
/// a system traffic-interception proxy.
public final class NetworkPostureSensor: BaseSensor, @unchecked Sendable {

    public override var pluginIdentifier: String  { "com.mhds.enclave.sensors.networkposture" }
    public override var pluginDisplayName: String { "VPN & Proxy Posture" }
    public override var pluginVersion: String     { "1.0.0" }

    public override class func isApplicable() -> Bool { true }

    private var dynamicStore: SCDynamicStore?
    private var runLoopSource: CFRunLoopSource?

    public override func start() async {
        await MainActor.run {
            setupDynamicStore()
        }
        refreshState()
    }

    public override func stop() async {
        await MainActor.run {
            if let src = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            }
            runLoopSource = nil
            dynamicStore = nil
        }
        publishInactive()
    }

    public override func refresh() async {
        refreshState()
    }

    // MARK: - SCDynamicStore Setup

    @MainActor
    private func setupDynamicStore() {
        guard dynamicStore == nil else { return }
        var ctx = SCDynamicStoreContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: SCDynamicStoreCallBack = { _, _, info in
            guard let info else { return }
            let sensor = Unmanaged<NetworkPostureSensor>.fromOpaque(info).takeUnretainedValue()
            sensor.refreshState()
        }
        guard let store = SCDynamicStoreCreate(nil, "com.mhds.enclave.networkposture" as CFString, callback, &ctx) else {
            return
        }

        let keys = ["State:/Network/Global/Proxies" as CFString] as CFArray
        let patterns = [
            "State:/Network/Interface/.*/IPv4" as CFString,
            "State:/Network/Interface/.*/IPv6" as CFString,
        ] as CFArray
        SCDynamicStoreSetNotificationKeys(store, keys, patterns)

        if let src = SCDynamicStoreCreateRunLoopSource(nil, store, 0) {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
            runLoopSource = src
        }
        dynamicStore = store
    }

    // MARK: - Inspection

    fileprivate func refreshState() {
        let tunnels = activeTunnelInterfaces()
        let proxy = currentProxyState()

        let readings: [SensorReading] = [
            SensorReading(key: "vpnActive",     label: "VPN / Tunnel active", value: .boolean(!tunnels.isEmpty)),
            SensorReading(key: "vpnInterfaces", label: "Tunnel interfaces",   value: .strings(tunnels)),
            SensorReading(key: "proxyActive",   label: "System proxy active", value: .boolean(proxy.active)),
            SensorReading(key: "proxySummary",  label: "Proxy configuration", value: .string(proxy.summary)),
        ]
        publishSnapshot(readings: readings, isActive: true)
    }

    /// Enumerates tunnel interfaces (`utun*`, `ipsec*`, `ppp*`) that are UP, RUNNING,
    /// and carry a routed IPv4 or non-link-local IPv6 address (excludes macOS's idle
    /// system `fe80::` utun interfaces used for iCloud/Back-to-My-Mac).
    private func activeTunnelInterfaces() -> [String] {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return [] }
        defer { freeifaddrs(first) }

        var active = Set<String>()
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_RUNNING) != 0 else { continue }
            guard let addr = current.pointee.ifa_addr else { continue }

            let name = String(cString: current.pointee.ifa_name)
            let isTunnel = name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") || name.hasPrefix("wg")
            guard isTunnel else { continue }

            let family = Int32(addr.pointee.sa_family)
            if family == AF_INET {
                active.insert(name)
            } else if family == AF_INET6 {
                let sin6 = UnsafeRawPointer(addr).assumingMemoryBound(to: sockaddr_in6.self).pointee
                var bytes = sin6.sin6_addr
                let isLinkLocal = withUnsafeBytes(of: &bytes) { raw -> Bool in
                    guard raw.count >= 2 else { return true }
                    return raw[0] == 0xfe && (raw[1] & 0xc0) == 0x80
                }
                if !isLinkLocal {
                    active.insert(name)
                }
            }
        }
        return active.sorted()
    }

    private func currentProxyState() -> (active: Bool, summary: String) {
        guard let dict = SCDynamicStoreCopyProxies(nil) as? [String: Any] else {
            return (false, "None")
        }

        var parts: [String] = []

        if (dict[kSCPropNetProxiesHTTPEnable as String] as? Int) == 1 {
            let host = dict[kSCPropNetProxiesHTTPProxy as String] as? String ?? "?"
            let port = dict[kSCPropNetProxiesHTTPPort as String] as? Int ?? 0
            parts.append("HTTP \(host):\(port)")
        }
        if (dict[kSCPropNetProxiesHTTPSEnable as String] as? Int) == 1 {
            let host = dict[kSCPropNetProxiesHTTPSProxy as String] as? String ?? "?"
            let port = dict[kSCPropNetProxiesHTTPSPort as String] as? Int ?? 0
            parts.append("HTTPS \(host):\(port)")
        }
        if (dict[kSCPropNetProxiesSOCKSEnable as String] as? Int) == 1 {
            let host = dict[kSCPropNetProxiesSOCKSProxy as String] as? String ?? "?"
            let port = dict[kSCPropNetProxiesSOCKSPort as String] as? Int ?? 0
            parts.append("SOCKS \(host):\(port)")
        }
        if (dict[kSCPropNetProxiesProxyAutoConfigEnable as String] as? Int) == 1 {
            let pac = dict[kSCPropNetProxiesProxyAutoConfigURLString as String] as? String ?? "PAC"
            parts.append("PAC \(pac)")
        }

        if parts.isEmpty {
            return (false, "None")
        }
        return (true, parts.joined(separator: ", "))
    }
}
