import Foundation

/// A read-only lookup surface the LocationSensor uses to resolve the current
/// coordinate against user-defined places.
///
/// The sensor lives in its own SPM target and can't import EnclaveApp. To
/// avoid a circular dependency we ship this protocol here in the SDK. The
/// app wires the real `PlaceStore` to `PlaceLookupBridge.shared` at startup;
/// the sensor pulls places from that shared handle every tick.
///
/// The lookup is synchronous by design — the sensor runs a tight snapshot
/// loop and can't afford to await an actor for every reading. `PlaceStore`
/// caches its list in a plain array behind an NSLock and vends it in nanoseconds.
public protocol PlaceLookup: AnyObject, Sendable {
    /// Snapshot of every defined place, in no particular order.
    func allPlaces() -> [Place]
}

/// Process-wide singleton that the app populates at startup and the
/// LocationSensor reads on every snapshot. When unset (e.g. in tests or
/// during very early boot) `allPlaces()` returns an empty array and the
/// sensor emits no `currentPlace` match.
public final class PlaceLookupBridge: @unchecked Sendable {
    public static let shared = PlaceLookupBridge()

    private let lock = NSLock()
    private var lookup: PlaceLookup?

    public func register(_ impl: PlaceLookup) {
        lock.withLock { self.lookup = impl }
    }

    public func allPlaces() -> [Place] {
        lock.withLock { self.lookup?.allPlaces() ?? [] }
    }
}
