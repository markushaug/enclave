import Foundation
import EnclaveSDK

/// Live view of the environment's effective trust level.
///
/// **Trust is a pure function of the currently-active profiles.** Effective
/// trust = the maximum declared `trustLevel` among active profiles, or
/// `.untrusted` when nothing is active. There is no posture-signal
/// demotion — watchdog signals (lid, camera, ARP, idle) fire notifications
/// but do not change trust. If you want a signal to demote trust, encode
/// it as a *profile rule* (e.g. "Home is Trusted only when lid is open")
/// and let the rule engine deactivate the profile.
///
/// A single shared instance lives on the backend. `ProfileActivationManager`
/// calls `update(activeProfiles:)` every time the active set changes.
/// Observers are notified only on real transitions.
///
/// Thread safety: an internal `NSLock` guards state. Reads are non-blocking;
/// writes serialise.
final class EffectiveTrust: @unchecked Sendable {
    /// Shared instance. Created once by `Backend.init()`.
    static let shared = EffectiveTrust()

    private let lock = NSLock()
    private var current: TrustLevel = .untrusted
    /// Fan-out observers. All registered handlers run on every transition, in
    /// registration order. Handlers live for the app's lifetime — no removal.
    private var observers: [(@Sendable (_ from: TrustLevel, _ to: TrustLevel) -> Void)] = []

    // MARK: - Read

    var trust: TrustLevel {
        lock.withLock { current }
    }

    // MARK: - Write

    /// Recompute effective trust from the current active profile list. The
    /// activation manager calls this every time the active set changes.
    func update(activeProfiles: [ActiveProfile]) {
        let new = activeProfiles.map(\.profile.trustLevel).max() ?? .untrusted

        var transition: (TrustLevel, TrustLevel)?
        let snapshot: [(@Sendable (TrustLevel, TrustLevel) -> Void)] = lock.withLock {
            let old = current
            current = new
            if old != new { transition = (old, new) }
            return observers
        }
        if let (from, to) = transition {
            for handler in snapshot { handler(from, to) }
        }
    }

    /// Add a transition observer. Fires when trust actually changes.
    /// Observers run in the order they were added.
    func addObserver(_ handler: @escaping @Sendable (_ from: TrustLevel, _ to: TrustLevel) -> Void) {
        lock.withLock { observers.append(handler) }
    }
}
