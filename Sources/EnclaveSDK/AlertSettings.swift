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

    public static let keyNotificationsEnabled       = "com.mhds.enclave.alerts.masterEnabled"
    public static let keyNotificationSoundEnabled   = "com.mhds.enclave.alerts.soundEnabled"
    public static let keyAutoCheckUpdates           = "com.mhds.enclave.updates.autoCheck"
    public static let keyNotifyOnLidClosed          = "com.mhds.enclave.alerts.notifyOnLidClosed"
    public static let keyNotifyOnScreenLocked       = "com.mhds.enclave.alerts.notifyOnScreenLocked"
    public static let keyNotifyOnCameraActive       = "com.mhds.enclave.alerts.notifyOnCameraActive"
    public static let keyNotifyOnMicrophoneActive   = "com.mhds.enclave.alerts.notifyOnMicrophoneActive"
    public static let keyNotifyOnPersistenceAnomaly = "com.mhds.enclave.alerts.notifyOnPersistenceAnomaly"
    public static let keyNotifyOnRemoteSession      = "com.mhds.enclave.alerts.notifyOnRemoteSession"
    public static let keyNotifyOnProxyChange        = "com.mhds.enclave.alerts.notifyOnProxyChange"
    public static let keyNotifyOnArpAnomaly         = "com.mhds.enclave.alerts.notifyOnArpAnomaly"
    public static let keyNotifyOnInactive       = "com.mhds.enclave.alerts.notifyOnInactive"
    public static let keyNotifyOnTrustChange    = "com.mhds.enclave.alerts.notifyOnTrustChange"
    public static let keyNotifyOnProfileChange  = "com.mhds.enclave.alerts.notifyOnProfileChange"
    public static let keyArpWatchEnabled        = "com.mhds.enclave.alerts.arpWatchEnabled"
    public static let keyArpWatchBaseline       = "com.mhds.enclave.sensors.arpwatch.baseline"
    public static let keyIdleThresholdSeconds   = "com.mhds.enclave.alerts.idleThresholdSeconds"
    public static let keyWatchdogTemplatesJSON  = "com.mhds.enclave.alerts.watchdogTemplatesJSON"
    public static let keyCustomRulesJSON        = "com.mhds.enclave.alerts.customRulesJSON"
    public static let keyShowFloatingHUD        = "com.mhds.enclave.alerts.showFloatingHUD"
    public static let keyConfigDirectory        = "com.mhds.enclave.configDirectory"

    // MARK: - Values

    /// Master switch for all Enclave notifications (watchdogs, profile transitions, trust, custom rules, HUD).
    public var notificationsEnabled: Bool {
        get { boolWithDefault(Self.keyNotificationsEnabled, default: true) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: Self.keyNotificationsEnabled) }
    }

    /// Global alert sound switch. When false, all banners (both Notification Center and HUD) deliver silently.
    public var notificationSoundEnabled: Bool {
        get { boolWithDefault(Self.keyNotificationSoundEnabled, default: true) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: Self.keyNotificationSoundEnabled) }
    }

    /// Whether Enclave checks GitHub Releases once every 24h for signed updates.
    /// Turn off for strictly zero outbound network traffic.
    public var checkForUpdatesAutomatically: Bool {
        get { boolWithDefault(Self.keyAutoCheckUpdates, default: true) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: Self.keyAutoCheckUpdates) }
    }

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

    /// Notify when any process begins/ends microphone audio capture. Default on.
    public var notifyOnMicrophoneActive: Bool {
        boolWithDefault(Self.keyNotifyOnMicrophoneActive, default: true)
    }

    /// Notify when a new LaunchAgent, LaunchDaemon, or SSH authorized_keys entry appears. Default on.
    public var notifyOnPersistenceAnomaly: Bool {
        boolWithDefault(Self.keyNotifyOnPersistenceAnomaly, default: true)
    }

    /// Notify when an incoming SSH or remote login session connects. Default on.
    public var notifyOnRemoteSession: Bool {
        boolWithDefault(Self.keyNotifyOnRemoteSession, default: true)
    }

    /// Notify when a macOS system HTTP/HTTPS/SOCKS/PAC proxy is enabled. Default on.
    public var notifyOnProxyChange: Bool {
        boolWithDefault(Self.keyNotifyOnProxyChange, default: true)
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

    /// Notify when individual profiles activate or deactivate. Default on.
    public var notifyOnProfileChange: Bool {
        boolWithDefault(Self.keyNotifyOnProfileChange, default: true)
    }

    /// Whether the ARP watch sensor should actively poll.
    public var arpWatchEnabled: Bool {
        boolWithDefault(Self.keyArpWatchEnabled, default: false)
    }

    /// Number of Wi-Fi / location gateway baselines currently stored by ARP Watch.
    public var arpBaselineCount: Int {
        (UserDefaults.standard.dictionary(forKey: Self.keyArpWatchBaseline) as? [String: String])?.count ?? 0
    }

    /// Whether to display Enclave's top-right floating HUD banner in addition to
    /// macOS Notification Center (ensures alerts remain visible even during Focus / Do Not Disturb).
    public var showFloatingHUD: Bool {
        boolWithDefault(Self.keyShowFloatingHUD, default: true)
    }

    /// Clear recorded gateway MAC baselines (e.g. after replacing a router).
    public func resetArpBaselines() {
        UserDefaults.standard.removeObject(forKey: Self.keyArpWatchBaseline)
    }

    /// Customizable watchdog message templates.
    public var templates: WatchdogTemplates {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.keyWatchdogTemplatesJSON),
                  let decoded = try? JSONDecoder().decode(WatchdogTemplates.self, from: data) else {
                return WatchdogTemplates()
            }
            return decoded
        }
        nonmutating set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: Self.keyWatchdogTemplatesJSON)
            }
        }
    }

    /// Custom user-defined sensor notification rules.
    public var customRules: [NotificationRule] {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.keyCustomRulesJSON),
                  let decoded = try? JSONDecoder().decode([NotificationRule].self, from: data) else {
                return []
            }
            return decoded
        }
        nonmutating set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: Self.keyCustomRulesJSON)
            }
        }
    }

    /// Active Configuration-as-Code root directory (`~/.config/enclave` by default).
    public var configDirectoryURL: URL {
        get {
            if let custom = UserDefaults.standard.string(forKey: Self.keyConfigDirectory),
               !custom.trimmingCharacters(in: .whitespaces).isEmpty {
                let expanded = (custom as NSString).expandingTildeInPath
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
            return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent(".config/enclave", isDirectory: true)
        }
        nonmutating set {
            UserDefaults.standard.set(newValue.path, forKey: Self.keyConfigDirectory)
        }
    }

    /// Builds a `NotificationsYAMLDocument` snapshot from current preferences.
    public func toYAMLDocument() -> NotificationsYAMLDocument {
        NotificationsYAMLDocument(
            notificationsEnabled:       notificationsEnabled,
            notificationSoundEnabled:   notificationSoundEnabled,
            showFloatingHUD:            showFloatingHUD,
            notifyOnCameraActive:       notifyOnCameraActive,
            notifyOnMicrophoneActive:   notifyOnMicrophoneActive,
            notifyOnPersistenceAnomaly: notifyOnPersistenceAnomaly,
            notifyOnRemoteSession:      notifyOnRemoteSession,
            notifyOnProxyChange:        notifyOnProxyChange,
            notifyOnTrustChange:        notifyOnTrustChange,
            notifyOnProfileChange:      notifyOnProfileChange,
            notifyOnInactive:           notifyOnInactive,
            idleThresholdMinutes:       max(1, idleThresholdSeconds / 60),
            notifyOnLidClosed:          notifyOnLidClosed,
            notifyOnScreenLocked:       notifyOnScreenLocked,
            arpWatchEnabled:            arpWatchEnabled,
            notifyOnArpAnomaly:         notifyOnArpAnomaly,
            templates:                  templates,
            customRules:                customRules
        )
    }

    /// Applies a `NotificationsYAMLDocument` back to `UserDefaults`.
    public func applyYAMLDocument(_ doc: NotificationsYAMLDocument) {
        let d = UserDefaults.standard
        d.set(doc.notificationsEnabled,       forKey: Self.keyNotificationsEnabled)
        d.set(doc.notificationSoundEnabled,   forKey: Self.keyNotificationSoundEnabled)
        d.set(doc.showFloatingHUD,            forKey: Self.keyShowFloatingHUD)
        d.set(doc.notifyOnCameraActive,       forKey: Self.keyNotifyOnCameraActive)
        d.set(doc.notifyOnMicrophoneActive,   forKey: Self.keyNotifyOnMicrophoneActive)
        d.set(doc.notifyOnPersistenceAnomaly, forKey: Self.keyNotifyOnPersistenceAnomaly)
        d.set(doc.notifyOnRemoteSession,      forKey: Self.keyNotifyOnRemoteSession)
        d.set(doc.notifyOnProxyChange,        forKey: Self.keyNotifyOnProxyChange)
        d.set(doc.notifyOnTrustChange,   forKey: Self.keyNotifyOnTrustChange)
        d.set(doc.notifyOnProfileChange, forKey: Self.keyNotifyOnProfileChange)
        d.set(doc.notifyOnInactive,      forKey: Self.keyNotifyOnInactive)
        d.set(max(60, doc.idleThresholdMinutes * 60), forKey: Self.keyIdleThresholdSeconds)
        d.set(doc.notifyOnLidClosed,     forKey: Self.keyNotifyOnLidClosed)
        d.set(doc.notifyOnScreenLocked,  forKey: Self.keyNotifyOnScreenLocked)
        d.set(doc.arpWatchEnabled,       forKey: Self.keyArpWatchEnabled)
        d.set(doc.notifyOnArpAnomaly,    forKey: Self.keyNotifyOnArpAnomaly)
        templates   = doc.templates
        customRules = doc.customRules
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

/// Bridge allowing action plugins (such as `SendNotificationAction`) to route
/// notifications through the host app's `Notifier` pipeline.
public final class NotificationDeliveryBridge: @unchecked Sendable {
    public static let shared = NotificationDeliveryBridge()

    public typealias Handler = @Sendable (_ title: String, _ subtitle: String?, _ body: String?, _ playSound: Bool, _ source: String, _ profile: Profile?, _ trigger: ActionTrigger?) -> Void

    private let lock = NSLock()
    private var handler: Handler?

    public func register(_ impl: @escaping Handler) {
        lock.withLock { self.handler = impl }
    }

    public func deliver(
        title: String,
        subtitle: String? = nil,
        body: String? = nil,
        playSound: Bool = true,
        source: String = "Profile Action",
        profile: Profile? = nil,
        trigger: ActionTrigger? = nil
    ) -> Bool {
        guard let fn = lock.withLock({ self.handler }) else { return false }
        fn(title, subtitle, body, playSound, source, profile, trigger)
        return true
    }
}
