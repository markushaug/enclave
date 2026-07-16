import Foundation

/// The user-declared trust classification of an environment (a Profile).
///
/// ControlPlane's model: every profile is *labelled* Trusted / Untrusted / Unknown
/// by the user, but that label is only meaningful when the profile is actually
/// active. Actions can require a minimum trust level to execute — e.g.
/// "Unlock 1Password" only runs when a Trusted profile is active.
///
/// Ordering: `.untrusted < .unknown < .trusted`. This lets an action's
/// `minTrustLevel` gate execution with a simple comparison.
public enum TrustLevel: String, Codable, Sendable, CaseIterable, Comparable {
    /// Hostile or public environments — coffee shop WiFi, unknown network.
    case untrusted
    /// No opinion yet. Default for new profiles until the user decides.
    case unknown
    /// User-vouched environment — home, office. Sensitive actions allowed.
    case trusted

    private var order: Int {
        switch self {
        case .untrusted: return 0
        case .unknown:   return 1
        case .trusted:   return 2
        }
    }

    public static func < (lhs: TrustLevel, rhs: TrustLevel) -> Bool {
        lhs.order < rhs.order
    }

    /// Short human-readable label used in the UI.
    public var displayName: String {
        switch self {
        case .untrusted: return "Untrusted"
        case .unknown:   return "Unknown"
        case .trusted:   return "Trusted"
        }
    }

    /// SF Symbol name for badges.
    public var symbolName: String {
        switch self {
        case .untrusted: return "lock.shield"
        case .unknown:   return "questionmark.circle"
        case .trusted:   return "checkmark.shield.fill"
        }
    }
}
