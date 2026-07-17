import Foundation
import EnclaveSDK

/// Live view of the environment's effective trust level.
///
/// Effective trust is the *maximum* declared trust among currently active
/// profiles (with only two levels — .untrusted or .trusted — this collapses
/// to "trusted iff any active profile is trusted, else untrusted"). Adverse
/// posture signals (lid closed, screen locked, camera active, ARP anomaly)
/// can force a Trusted environment down to Untrusted.
///
/// A single shared instance lives on the backend. Anything that fires actions
/// (profile activation manager, guardrail engine) reads it synchronously via
/// `.trust`. State-mutating callers are: `ProfileActivationManager` (active
/// profiles changed) and `Backend` (posture signals changed).
///
/// Thread safety: an internal `NSLock` guards the current value + last-known
/// base + active reasons. Reads are non-blocking; writes serialise.
///
/// Transition observers: register via `setOnTransition` to be told when
/// `trust` flips from one level to the other. GuardrailEngine uses this to
/// fire trust-transition guardrails.
final class EffectiveTrust: @unchecked Sendable {
    /// Shared instance. Created once by `Backend.init()`.
    static let shared = EffectiveTrust()

    /// Reasons that could degrade an otherwise-trusted environment. Retained
    /// so the UI can explain *why* effective trust is lower than the profile
    /// label suggests.
    enum DegradationReason: String, Sendable, CaseIterable {
        case lidClosed
        case screenLocked
        case cameraActive
        case arpAnomaly
        case inactive
    }

    private let lock = NSLock()
    private var current: TrustLevel = .untrusted
    /// The most recent max-of-active value before degradation was applied.
    /// Kept so `setReason(...)` can recompute without needing the active list.
    private var base: TrustLevel = .untrusted
    private var reasons: Set<DegradationReason> = []
    /// Fan-out observers. All registered handlers run on every transition, in
    /// registration order. Notifier / guardrail engine / UI store each hold a
    /// slot; there is no un-registration API because handlers are process-wide
    /// and live for the app's lifetime.
    private var observers: [(@Sendable (_ from: TrustLevel, _ to: TrustLevel) -> Void)] = []

    // MARK: - Read

    var trust: TrustLevel {
        lock.withLock { current }
    }

    var activeReasons: Set<DegradationReason> {
        lock.withLock { reasons }
    }

    // MARK: - Write

    /// Recompute effective trust from the current active profile list. The
    /// activation manager calls this every time the active set changes.
    func update(activeProfiles: [ActiveProfile]) {
        let newBase: TrustLevel = activeProfiles.map(\.profile.trustLevel).max() ?? .untrusted
        recompute { self.base = newBase }
    }

    /// Mark a degradation reason active or clear it. Recomputes without
    /// touching the stored base (which is a function of active profiles only).
    ///
    /// Returns `true` when this call caused the reason's state to actually
    /// change (rising or falling edge). Callers use the return value to fire
    /// one notification per edge rather than one per tick.
    @discardableResult
    func setReason(_ reason: DegradationReason, active: Bool) -> Bool {
        var edge = false
        recompute {
            let contained = self.reasons.contains(reason)
            if active && !contained {
                self.reasons.insert(reason)
                edge = true
            } else if !active && contained {
                self.reasons.remove(reason)
                edge = true
            }
        }
        return edge
    }

    /// Add a transition observer. Fires when trust actually changes.
    /// Observers run in the order they were added. There is no removal API —
    /// observers live for the app's lifetime.
    func addObserver(_ handler: @escaping @Sendable (_ from: TrustLevel, _ to: TrustLevel) -> Void) {
        lock.withLock { observers.append(handler) }
    }

    // MARK: - Private

    /// Recompute `current` from `base` + `reasons`, dispatching any transition
    /// callbacks outside the lock. `mutate` runs while the lock is held so
    /// callers can atomically change `base` or `reasons` before recomputation.
    private func recompute(_ mutate: () -> Void) {
        var transition: (TrustLevel, TrustLevel)?
        let snapshot: [(@Sendable (TrustLevel, TrustLevel) -> Void)] = lock.withLock {
            mutate()
            let old = current
            let new = degrade(base: base, reasons: reasons)
            current = new
            if old != new { transition = (old, new) }
            return observers
        }
        if let (from, to) = transition {
            for handler in snapshot {
                handler(from, to)
            }
        }
    }

    private func degrade(base: TrustLevel, reasons: Set<DegradationReason>) -> TrustLevel {
        // Any active reason forces .trusted down to .untrusted. Below untrusted
        // there is nowhere to go — we clamp.
        if !reasons.isEmpty { return .untrusted }
        return base
    }
}
