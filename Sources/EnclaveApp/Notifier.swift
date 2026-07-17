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

    /// Called by the backend when EffectiveTrust flips.
    static func trustChanged(from: TrustLevel, to: TrustLevel) {
        switch to {
        case .trusted:
            send(
                title: "Environment is now Trusted",
                body: "Sensitive actions gated on trust will run."
            )
        case .untrusted:
            send(
                title: "Environment is now Untrusted",
                body: "Sensitive actions are blocked until the environment is safe again."
            )
        }
    }

    // MARK: - Posture signals

    /// Called by the backend when an individual posture-degradation reason
    /// turns on or off. `active` = the reason just became active (rising edge).
    static func postureSignal(_ reason: EffectiveTrust.DegradationReason, active: Bool) {
        let title: String
        let body: String
        switch reason {
        case .lidClosed:
            title = active ? "Laptop lid closed" : "Laptop lid opened"
            body  = active ? "Trust demoted while the lid is closed." : "Lid signal cleared."
        case .screenLocked:
            title = active ? "Screen locked" : "Screen unlocked"
            body  = active ? "Trust demoted while the screen is locked." : "Screen-lock signal cleared."
        case .cameraActive:
            title = active ? "Camera turned on" : "Camera turned off"
            body  = active ? "A process began capturing from the camera." : "Camera activity ended."
        case .arpAnomaly:
            title = active ? "Network ARP anomaly detected" : "ARP anomaly cleared"
            body  = active
                ? "The gateway MAC for this Wi-Fi network changed unexpectedly. Trust demoted."
                : "The gateway MAC matches the recorded baseline again."
        case .inactive:
            title = active ? "Mac has gone inactive" : "Mac is active again"
            body  = active
                ? "No keyboard or mouse input for a while. Trust demoted."
                : "User input resumed. Inactivity signal cleared."
        }
        send(title: title, body: body)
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
