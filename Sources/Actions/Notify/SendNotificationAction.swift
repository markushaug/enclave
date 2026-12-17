import Foundation
import UserNotifications
import EnclaveSDK

/// Action plugin that posts a customizable macOS notification when a profile activates or deactivates.
///
/// Supports `{{profile}}`, `{{trust}}`, `{{trigger}}`, `{{ssid}}`, and `{{place}}` placeholders.
/// YAML shorthand: `type: notify`.
public final class SendNotificationAction: BaseAction {

    public override var pluginIdentifier: String  { "com.mhds.enclave.action.notify" }
    public override var pluginDisplayName: String { "Send Notification" }
    public override var pluginVersion: String     { "1.0.0" }

    public override func execute(
        trigger: ActionTrigger,
        profile: Profile,
        config: [String: String]
    ) async throws {
        let rawTitle = config["title"]?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !rawTitle.isEmpty else {
            throw SendNotificationActionError.missingTitle
        }

        let rawSubtitle = config["subtitle"]
        let rawBody     = config["body"]
        let playSound   = (config["sound"]?.lowercased() ?? "default") != "none"

        if NotificationDeliveryBridge.shared.deliver(
            title: rawTitle,
            subtitle: rawSubtitle,
            body: rawBody,
            playSound: playSound,
            source: "Action · \(profile.name)",
            profile: profile,
            trigger: trigger
        ) {
            return
        }

        // Standalone fallback if bridge is not registered
        let title = NotificationTemplateEngine.render(rawTitle, snapshots: [], trust: profile.trustLevel, profile: profile, trigger: trigger)
        let body  = rawBody.map { NotificationTemplateEngine.render($0, snapshots: [], trust: profile.trustLevel, profile: profile, trigger: trigger) }

        let content = UNMutableNotificationContent()
        content.title = title
        if let rawSubtitle, !rawSubtitle.isEmpty { content.subtitle = rawSubtitle }
        if let body, !body.isEmpty { content.body = body }
        if playSound { content.sound = .default }

        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try await UNUserNotificationCenter.current().add(req)
    }

    public override func configurationDescriptors() -> [ActionConfigDescriptor] {
        [
            ActionConfigDescriptor(
                key: "title",
                label: "Title",
                description: "Banner title. Supports {{profile}}, {{trust}}, {{trigger}}, {{ssid}}, and {{place}}.",
                required: true,
                defaultValue: "{{profile}} is now active"
            ),
            ActionConfigDescriptor(
                key: "body",
                label: "Message",
                description: "Notification body text (optional).",
                required: false
            ),
            ActionConfigDescriptor(
                key: "subtitle",
                label: "Subtitle",
                description: "Secondary header line (optional).",
                required: false
            ),
            ActionConfigDescriptor(
                key: "sound",
                label: "Sound",
                description: "'default' for notification sound, or 'none' for silent delivery.",
                required: false,
                defaultValue: "default"
            ),
        ]
    }
}

public enum SendNotificationActionError: LocalizedError {
    case missingTitle

    public var errorDescription: String? {
        switch self {
        case .missingTitle:
            return "Send Notification: title is required."
        }
    }
}
