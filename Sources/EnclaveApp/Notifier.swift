import AppKit
import Foundation
import UserNotifications
import EnclaveSDK

struct NotificationPermissionSnapshot: Sendable, Equatable {
    var authorizationStatus: UNAuthorizationStatus
    var alertStyle: UNAlertStyle

    var isAuthorizedWithVisibleAlert: Bool {
        (authorizationStatus == .authorized || authorizationStatus == .provisional)
            && (alertStyle == .banner || alertStyle == .alert)
    }

    var statusLabel: String {
        switch authorizationStatus {
        case .notDetermined:
            return "Permission not requested yet"
        case .denied:
            return "Disabled in macOS System Settings"
        case .authorized, .provisional:
            switch alertStyle {
            case .banner: return "Authorized (Banners)"
            case .alert:  return "Authorized (Alerts)"
            case .none:   return "Authorized, but Alert Style is set to None"
            @unknown default: return "Authorized"
            }
        @unknown default:
            return "Unknown"
        }
    }
}

/// Sends macOS Notification Center alerts AND Enclave's top-right floating HUD banner,
/// gated by `AlertSettings.shared.notificationsEnabled`.
enum Notifier {

    // MARK: - Live Recent Events Ring Buffer

    private static let lock = NSLock()
    private static var _recentEvents: [RecentAlertEvent] = []
    private static var observers: [(@Sendable ([RecentAlertEvent]) -> Void)] = []
    private static let maxRecentEvents = 30

    static var recentEvents: [RecentAlertEvent] {
        lock.withLock { _recentEvents }
    }

    static func addEventsObserver(_ handler: @escaping @Sendable ([RecentAlertEvent]) -> Void) {
        let current = lock.withLock { () -> [RecentAlertEvent] in
            observers.append(handler)
            return _recentEvents
        }
        handler(current)
    }

    static func clearRecentEvents() {
        let obs = lock.withLock { () -> [(@Sendable ([RecentAlertEvent]) -> Void)] in
            _recentEvents.removeAll()
            return observers
        }
        for h in obs { h([]) }
    }

    private static func recordEvent(source: String, title: String, body: String) {
        let event = RecentAlertEvent(source: source, title: title, body: body)
        let (snapshot, obs) = lock.withLock { () -> ([RecentAlertEvent], [(@Sendable ([RecentAlertEvent]) -> Void)]) in
            _recentEvents.insert(event, at: 0)
            if _recentEvents.count > maxRecentEvents {
                _recentEvents.removeLast(_recentEvents.count - maxRecentEvents)
            }
            return (_recentEvents, observers)
        }
        for h in obs { h(snapshot) }
    }

    // MARK: - Permission Inspection & Interactive Request

    static func currentPermission() async -> NotificationPermissionSnapshot {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return NotificationPermissionSnapshot(
            authorizationStatus: settings.authorizationStatus,
            alertStyle: settings.alertStyle
        )
    }

    @MainActor
    @discardableResult
    static func requestAuthorizationInteractively() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let existing = await center.notificationSettings()
        if existing.authorizationStatus == .authorized {
            return true
        }

        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)

        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            logError("Notification authorization failed: \(error.localizedDescription)", EnclaveLogger.setup)
            return false
        }
    }

    static func openSystemNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Core Send

    static func send(
        title: String,
        subtitle: String? = nil,
        body: String? = nil,
        playSound: Bool = true,
        source: String = "Enclave",
        bypassMasterMute: Bool = false
    ) {
        // Master Notifications On/Off switch
        guard bypassMasterMute || AlertSettings.shared.notificationsEnabled else {
            return
        }

        recordEvent(source: source, title: title, body: body ?? subtitle ?? "")

        let useHUD = AlertSettings.shared.showFloatingHUD
        let effectiveSound = playSound && AlertSettings.shared.notificationSoundEnabled

        if useHUD {
            Task { @MainActor in
                EnclaveBannerHUD.shared.show(
                    title: title,
                    subtitle: subtitle,
                    body: body,
                    playSound: effectiveSound
                )
            }
        }

        Task {
            let center = UNUserNotificationCenter.current()
            var settings = await center.notificationSettings()

            if settings.authorizationStatus == .notDetermined {
                _ = await requestAuthorizationInteractively()
                settings = await center.notificationSettings()
            }

            let macCanShow = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            if !macCanShow {
                if !useHUD {
                    await MainActor.run {
                        EnclaveBannerHUD.shared.show(title: title, subtitle: subtitle, body: body, playSound: effectiveSound)
                    }
                }
                return
            }

            let content = UNMutableNotificationContent()
            content.title = title
            if let subtitle, !subtitle.isEmpty { content.subtitle = subtitle }
            if let body, !body.isEmpty { content.body = body }
            if effectiveSound && !useHUD {
                content.sound = .default
            }
            content.interruptionLevel = .timeSensitive

            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )

            do {
                try await center.add(request)
            } catch {
                logError("UNUserNotificationCenter delivery error: \(error.localizedDescription)", EnclaveLogger.setup)
                if !useHUD {
                    await MainActor.run {
                        EnclaveBannerHUD.shared.show(title: title, subtitle: subtitle, body: body, playSound: effectiveSound)
                    }
                }
            }
        }
    }

    // MARK: - Profile lifecycle

    static func profileActivated(_ profile: Profile) {
        guard AlertSettings.shared.notifyOnProfileChange else { return }
        send(title: "\(profile.name) is now active", source: "Profile")
    }

    static func profileDeactivated(_ profile: Profile) {
        guard AlertSettings.shared.notifyOnProfileChange else { return }
        send(title: "\(profile.name) is no longer active", source: "Profile")
    }

    // MARK: - Trust transitions

    static func trustChanged(from: TrustLevel, to: TrustLevel, snapshots: [SensorSnapshot] = []) {
        guard AlertSettings.shared.notifyOnTrustChange else { return }
        let templates = AlertSettings.shared.templates
        switch to {
        case .trusted:
            let title = NotificationTemplateEngine.render(templates.trustedTitle, snapshots: snapshots, trust: to)
            let body  = NotificationTemplateEngine.render(templates.trustedBody, snapshots: snapshots, trust: to)
            send(title: title, body: body, source: "Trust")
        case .untrusted:
            let title = NotificationTemplateEngine.render(templates.untrustedTitle, snapshots: snapshots, trust: to)
            let body  = NotificationTemplateEngine.render(templates.untrustedBody, snapshots: snapshots, trust: to)
            send(title: title, body: body, source: "Trust")
        }
    }

    // MARK: - First-run welcome

    private static let welcomeSentKey = "com.mhds.enclave.didSendWelcomeNotification"

    static func startup() {
        guard !UserDefaults.standard.bool(forKey: welcomeSentKey) else { return }
        UserDefaults.standard.set(true, forKey: welcomeSentKey)
        send(
            title: "Enclave is active",
            body: "Monitoring your environment from the Dock and menu bar.",
            source: "System"
        )
    }
}
