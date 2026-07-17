import Foundation

/// User preferences for watchdog notifications ("Threat Monitor").
///
/// Each signal has a single Boolean toggle: send a macOS notification when
/// this signal fires. There is deliberately **no trust-demotion knob** — trust
/// is derived solely from the active profile's declared trust level. If you
/// want a signal to affect trust, encode it as a profile rule.
///
/// Settings live in UserDefaults so the Threat Monitor view can bind via
/// `@AppStorage`. `AlertSettings.shared` gives the backend a synchronous
/// read path used on every sensor tick.
///
/// Adding a new signal:
///   1. Add a `keyNotifyX` constant.
///   2. Add a `notifyOnX` computed property with a sensible default.
///   3. Wire it in `Backend.emitPostureAlerts` alongside the existing signals.
///   4. Add a row to `ThreatMonitorView`.
public struct AlertSettings {
    public static let shared = AlertSettings()

    public init() {}

    // MARK: - Keys

    public static let keyNotifyOnLidClosed      = "com.mhds.enclave.alerts.notifyOnLidClosed"
    public static let keyNotifyOnScreenLocked   = "com.mhds.enclave.alerts.notifyOnScreenLocked"
    public static let keyNotifyOnCameraActive   = "com.mhds.enclave.alerts.notifyOnCameraActive"
    public static let keyNotifyOnArpAnomaly     = "com.mhds.enclave.alerts.notifyOnArpAnomaly"
    public static let keyNotifyOnInactive       = "com.mhds.enclave.alerts.notifyOnInactive"
    public static let keyNotifyOnTrustChange    = "com.mhds.enclave.alerts.notifyOnTrustChange"
    public static let keyArpWatchEnabled        = "com.mhds.enclave.alerts.arpWatchEnabled"
    public static let keyIdleThresholdSeconds   = "com.mhds.enclave.alerts.idleThresholdSeconds"

    // MARK: - Values

    /// Notify when the laptop lid closes or opens.
    /// Default off — most users know when they close their lid.
    public var notifyOnLidClosed: Bool {
        boolWithDefault(Self.keyNotifyOnLidClosed, default: false)
    }

    /// Notify when the login window appears / dismisses.
    /// Default off — trivially self-triggered by the user.
    public var notifyOnScreenLocked: Bool {
        boolWithDefault(Self.keyNotifyOnScreenLocked, default: false)
    }

    /// Notify when any process begins/ends camera capture.
    /// Default **on** — this is the most valuable signal in the set and the
    /// primary reason someone would install a "threat monitor".
    public var notifyOnCameraActive: Bool {
        boolWithDefault(Self.keyNotifyOnCameraActive, default: true)
    }

    /// Notify when the ARP watch detects an unexpected gateway MAC change.
    /// Requires `arpWatchEnabled = true`; the enable toggle drives the sensor
    /// itself, this toggle drives the notification.
    public var notifyOnArpAnomaly: Bool {
        boolWithDefault(Self.keyNotifyOnArpAnomaly, default: true)
    }

    /// Notify after the Mac has been idle for `idleThresholdSeconds`.
    /// Default off — most users don't want a banner every time they walk away.
    public var notifyOnInactive: Bool {
        boolWithDefault(Self.keyNotifyOnInactive, default: false)
    }

    /// Notify when the environment's effective trust flips between Trusted
    /// and Untrusted. Default on — this is the highest-signal event in the app.
    public var notifyOnTrustChange: Bool {
        boolWithDefault(Self.keyNotifyOnTrustChange, default: true)
    }

    /// Whether the ARP watch sensor should actively poll.
    public var arpWatchEnabled: Bool {
        boolWithDefault(Self.keyArpWatchEnabled, default: false)
    }

    /// How long to wait before considering the Mac inactive. Default 300 s.
    /// Clamped to [30 s, 24 h].
    public var idleThresholdSeconds: Int {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.keyIdleThresholdSeconds) == nil {
            return 300
        }
        let raw = defaults.integer(forKey: Self.keyIdleThresholdSeconds)
        return max(30, min(raw, 24 * 60 * 60))
    }

    // MARK: - Private

    private func boolWithDefault(_ key: String, default fallback: Bool) -> Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: key) == nil {
            return fallback
        }
        return defaults.bool(forKey: key)
    }
}
