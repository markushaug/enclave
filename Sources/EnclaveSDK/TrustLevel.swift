import Foundation

/// The user-declared trust classification of an environment (a Profile).
///
/// Two states only:
///   - `.untrusted` — the default. Anything not vouched for is hostile until proven safe.
///   - `.trusted`   — user has explicitly labelled this environment as safe.
///
/// Enclave's stance is: **untrusted until proven trusted**. New profiles start
/// as `.untrusted`. The user must actively mark an environment `.trusted` for
/// sensitive automation (e.g. unlocking a password vault) to run there.
///
/// Ordering: `.untrusted < .trusted`. Actions with `minTrustLevel = .trusted`
/// only run when the environment's effective trust is `.trusted`.
public enum TrustLevel: String, Codable, Sendable, CaseIterable, Comparable {
    /// Hostile, public, or unproven environments. This is the default.
    case untrusted
    /// User-vouched environment — home, office. Sensitive actions allowed.
    case trusted

    private var order: Int {
        switch self {
        case .untrusted: return 0
        case .trusted:   return 1
        }
    }

    public static func < (lhs: TrustLevel, rhs: TrustLevel) -> Bool {
        lhs.order < rhs.order
    }

    /// Short human-readable label used in the UI.
    public var displayName: String {
        switch self {
        case .untrusted: return "Untrusted"
        case .trusted:   return "Trusted"
        }
    }

    /// SF Symbol name for badges.
    public var symbolName: String {
        switch self {
        case .untrusted: return "lock.shield"
        case .trusted:   return "checkmark.shield.fill"
        }
    }

    /// Legacy-string parser: reads "unknown" values from older databases and
    /// normalises them to `.untrusted`. Use in Codable/DB decoders.
    public static func parseLegacy(_ raw: String) -> TrustLevel {
        switch raw {
        case "trusted":   return .trusted
        // "unknown" from older Enclave / ControlPlane databases collapses down.
        default:          return .untrusted
        }
    }
}
