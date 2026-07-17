import Foundation
import Combine

/// User-controllable posture-degradation toggles.
///
/// These live in UserDefaults rather than the database because they are
/// per-user preferences, not per-profile config. The backend reads them
/// synchronously from `Backend.updatePostureDegradation`. The Trust Center UI
/// binds to them via `@AppStorage`. `TrustCenterSettings.shared` is a
/// convenience for the backend read path.
///
/// Adding a new toggle:
///   1. Add a `static let key…` constant here.
///   2. Add a computed property that reads from `UserDefaults.standard`.
///   3. Bind the toggle in `TrustCenterView` to the same key via `@AppStorage`.
///   4. Wire the signal in `Backend.updatePostureDegradation` gated on the flag.
///
/// Defaults are chosen to be **safe but not surprising**: lid-closed on by
/// default (an obvious signal every laptop user understands); the more
/// invasive signals (camera, ARP) off by default so users opt in.
public struct TrustCenterSettings {
    public static let shared = TrustCenterSettings()

    public init() {}

    // MARK: - Keys (public so the UI can use @AppStorage against them)

    public static let keyDemoteOnLidClosed      = "com.mhds.enclave.trustCenter.demoteOnLidClosed"
    public static let keyDemoteOnScreenLocked   = "com.mhds.enclave.trustCenter.demoteOnScreenLocked"
    public static let keyDemoteOnCameraActive   = "com.mhds.enclave.trustCenter.demoteOnCameraActive"
    public static let keyDemoteOnArpAnomaly     = "com.mhds.enclave.trustCenter.demoteOnArpAnomaly"
    public static let keyArpWatchEnabled        = "com.mhds.enclave.trustCenter.arpWatchEnabled"

    // MARK: - Values

    public var demoteOnLidClosed: Bool {
        boolWithDefault(Self.keyDemoteOnLidClosed, default: true)
    }

    public var demoteOnScreenLocked: Bool {
        boolWithDefault(Self.keyDemoteOnScreenLocked, default: true)
    }

    public var demoteOnCameraActive: Bool {
        boolWithDefault(Self.keyDemoteOnCameraActive, default: false)
    }

    public var demoteOnArpAnomaly: Bool {
        boolWithDefault(Self.keyDemoteOnArpAnomaly, default: false)
    }

    /// Whether the ARP watch sensor should actively poll. Kept separate from
    /// `demoteOnArpAnomaly` so a user can *observe* anomalies (surface them in
    /// the sensor readings) without forcing a trust demotion.
    public var arpWatchEnabled: Bool {
        boolWithDefault(Self.keyArpWatchEnabled, default: false)
    }

    // MARK: - Private

    /// UserDefaults.bool(forKey:) returns false when the key is absent; we
    /// want a real default that can be `true` for lid-close. This helper does
    /// the right thing.
    private func boolWithDefault(_ key: String, default fallback: Bool) -> Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: key) == nil {
            return fallback
        }
        return defaults.bool(forKey: key)
    }
}
