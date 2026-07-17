import Foundation

/// Small thread-safe cache of the *most recent* per-signal detail strings,
/// used by `Notifier` to enrich alert bodies without having to hop back to
/// an actor from a non-async context.
///
/// This exists because notifications fire from `applyPostureSignal`, which
/// runs inside a `Task` chain that already has the snapshot data in scope.
/// Rather than plumb that data into `Notifier.postureSignal(...)` and change
/// its signature everywhere, we cache the interesting bits here.
///
/// Currently only tracks the active camera device names — the only signal
/// where the "which device" specificity actually matters to the user.
final class PostureCache: @unchecked Sendable {
    static let shared = PostureCache()

    private let lock = NSLock()
    private var _activeCameraDevices: [String] = []

    var activeCameraDevices: [String]? {
        lock.withLock { _activeCameraDevices.isEmpty ? nil : _activeCameraDevices }
    }

    func setActiveCameraDevices(_ names: [String]) {
        lock.withLock { _activeCameraDevices = names }
    }
}
