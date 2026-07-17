import Foundation
import UserNotifications
import EnclaveSDK

/// Sends macOS Notification Center alerts on behalf of the app.
///
/// Notifications are owned by the application, not by a plugin.
/// Call `Notifier.send(...)` from anywhere within EnclaveApp.
/// `UNUserNotificationCenter` is thread-safe; these calls need no actor isolation.
enum Notifier {

    // MARK: - Core send

    static func send(title: String, subtitle: String? = nil, body: String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        if let subtitle { content.subtitle = subtitle }
        if let body, !body.isEmpty { content.body = body }
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil   // deliver immediately
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error { log("Notification error: \(error)") }
        }
    }

    // MARK: - Profile lifecycle

    static func profileActivated(_ profile: Profile) {
        send(title: "\(profile.name) is now active")
    }

    static func profileDeactivated(_ profile: Profile) {
        send(title: "\(profile.name) is no longer active")
    }

    // MARK: - Trust transitions

    /// Called by the backend when EffectiveTrust flips. Gated by the master
    /// alerts toggle in Trust Center.
    static func trustChanged(from: TrustLevel, to: TrustLevel) {
        guard TrustCenterSettings.shared.alertsEnabled else { return }
        switch to {
        case .trusted:
            send(
                title: "✅ Environment is now Trusted",
                body: "Sensitive actions gated on trust will run."
            )
        case .untrusted:
            send(
                title: "⚠️ Environment is now Untrusted",
                body: "Sensitive actions are blocked until the environment is safe again."
            )
        }
    }

    // MARK: - Posture signals

    /// Called by the backend when an individual posture-degradation reason
    /// turns on or off. `active` = the reason just became active (rising edge).
    ///
    /// Titles lead with an emoji so the notification is scannable at a glance
    /// in Notification Center. Body copy always names *which* signal fired
    /// (e.g. camera device name) when the reason carries that context.
    ///
    /// Gated by `TrustCenterSettings.alertsEnabled` — when the user turns
    /// alerts off in Trust Center, this becomes a no-op.
    static func postureSignal(_ reason: EffectiveTrust.DegradationReason, active: Bool) {
        guard TrustCenterSettings.shared.alertsEnabled else { return }

        let title: String
        let body: String
        switch reason {
        case .lidClosed:
            title = active ? "💻 Lid closed" : "💻 Lid opened"
            body  = active
                ? "Laptop lid became closed. Trust demoted."
                : "Laptop lid became open. Lid signal cleared."
        case .screenLocked:
            title = active ? "🔒 Screen locked" : "🔓 Screen unlocked"
            body  = active
                ? "Screen became locked. Trust demoted."
                : "Screen became unlocked. Signal cleared."
        case .cameraActive:
            title = active ? "📷 Camera became active" : "📷 Camera turned off"
            body  = active
                ? "\(activeCameraDescription()) is capturing now. Trust demoted."
                : "Camera activity ended."
        case .arpAnomaly:
            title = active ? "🛰️ Network ARP anomaly" : "🛰️ ARP anomaly cleared"
            body  = active
                ? "Gateway MAC on this Wi-Fi network changed unexpectedly. Trust demoted."
                : "Gateway MAC matches the recorded baseline again."
        case .inactive:
            title = active ? "💤 Mac inactive" : "🖱️ Mac active"
            body  = active
                ? "No keyboard or mouse input for a while. Trust demoted."
                : "User input resumed. Inactivity cleared."
        }
        send(title: title, body: body)
    }

    /// Best-effort description of which camera device is currently active,
    /// pulled straight from the CameraSensor's cached snapshot. Falls back to
    /// a generic phrase if we can't reach the reading in time.
    private static func activeCameraDescription() -> String {
        // No sensor coordinator hook here to avoid actor hops — we consult a
        // cached last-known reading maintained by Backend.postureCache.
        // If the cache is empty, use a neutral phrase.
        if let names = PostureCache.shared.activeCameraDevices, !names.isEmpty {
            return names.joined(separator: ", ")
        }
        return "A camera"
    }

    // MARK: - Startup test

    /// Fires once at launch to confirm Notification Center delivery is working.
    static func startup() {
        send(
            title: "Enclave started",
            body: "Monitoring is active."
        )
    }
}
