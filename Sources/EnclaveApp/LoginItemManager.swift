import Foundation
import ServiceManagement

/// Manages "Launch at Login" via `SMAppService.mainApp`.
///
/// macOS 13+. Registration status is queried from the system rather than
/// cached — the user can flip it from System Settings → General → Login Items
/// at any time and we need to reflect that.
@MainActor
enum LoginItemManager {

    /// Whether the app is currently registered to launch at login.
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Whether the current binary can be registered. Registration requires the
    /// app to live somewhere LaunchServices will accept (i.e. /Applications or
    /// ~/Applications). Debug builds run from `.build/…` and cannot register.
    static var isSupported: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Applications/")
            || path.hasPrefix(NSHomeDirectory() + "/Applications/")
    }

    /// Enable or disable launch-at-login. Throws on failure so the UI can
    /// surface a real error rather than silently flipping the toggle back.
    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            try service.register()
        } else {
            try service.unregister()
        }
    }
}
