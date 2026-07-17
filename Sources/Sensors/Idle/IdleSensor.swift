import Foundation
import CoreGraphics
import EnclaveSDK

/// Reports how long the Mac has been idle (no keyboard or mouse input).
///
/// Uses `CGEventSource.secondsSinceLastEventType(_:eventType:)` with
/// `.combinedSessionState` — the same idle signal macOS itself uses to dim the
/// screen, start the screensaver, and gate power-management transitions.
/// It's cheap, works even when Enclave is not focused, and reflects genuine
/// user absence rather than app focus.
///
/// Readings:
///   - `idleSeconds` (number): whole seconds since the last input event.
///   - `inactive`    (boolean): true when `idleSeconds > threshold`. The
///                              threshold is a Trust Center setting so the
///                              user can tune it without editing rules.
///
/// Poll cadence: 5 seconds. That's coarse enough to be free of overhead and
/// fine enough to trigger a 60s threshold with worst-case 5s lag. Users who
/// want tighter control can write a rule directly against `idleSeconds`.
///
/// TCC / applicability: `CGEventSource` is public API with no permission
/// prompt. Works on every Mac we support (macOS 14+).
public final class IdleSensor: BaseSensor {

    // MARK: - Plugin metadata

    public override var pluginIdentifier: String  { "com.mhds.enclave.sensors.idle" }
    public override var pluginDisplayName: String { "Idle" }
    public override var pluginVersion: String     { "1.0.0" }

    public override class func isApplicable() -> Bool { true }

    // MARK: - Config

    private let pollInterval: TimeInterval = 5

    // MARK: - State

    private var pollTask: Task<Void, Never>?

    // MARK: - Lifecycle

    public override func start() async {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                self.tick()
                try? await Task.sleep(nanoseconds: UInt64(self.pollInterval * 1_000_000_000))
            }
        }
    }

    public override func stop() async {
        pollTask?.cancel()
        pollTask = nil
        publishInactive()
    }

    // MARK: - Tick

    private func tick() {
        let seconds = currentIdleSeconds()
        let threshold = TrustCenterSettings.shared.idleThresholdSeconds
        let inactive  = seconds >= Double(threshold)

        let readings: [SensorReading] = [
            SensorReading(key: "idleSeconds",
                          label: "Seconds idle",
                          value: .number(seconds)),
            SensorReading(key: "inactive",
                          label: "Inactive",
                          value: .boolean(inactive)),
            SensorReading(key: "thresholdSeconds",
                          label: "Threshold (seconds)",
                          value: .number(Double(threshold))),
        ]
        publishSnapshot(readings: readings, isActive: true)
    }

    /// Wall-clock seconds since the most recent input event (mouse move, key
    /// press, scroll wheel, etc.). Returns 0 if the query fails, which
    /// conservatively means "user is here" for gating purposes.
    private func currentIdleSeconds() -> Double {
        let value = CGEventSource.secondsSinceLastEventType(
            .combinedSessionState,
            eventType: CGEventType(rawValue: ~0)!
        )
        return value.isFinite && value >= 0 ? value : 0
    }
}
