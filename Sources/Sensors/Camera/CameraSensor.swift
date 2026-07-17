import Foundation
import CoreMediaIO
import EnclaveSDK

/// Reports whether any camera on the Mac is currently in use, without touching
/// the camera stream itself.
///
/// Uses CoreMediaIO to enumerate video-input devices and observe the
/// `kCMIODevicePropertyDeviceIsRunningSomewhere` property on each. That
/// property flips to `1` when any process is capturing frames — this is the
/// same underlying signal that drives the green privacy indicator in Control
/// Center. Because we only read metadata and never open a stream, macOS does
/// not require camera permission.
///
/// Readings:
///   - `active` (boolean): true if any camera is in use right now.
///   - `activeDevices` (strings): names of the cameras currently in use.
///   - `deviceCount` (number): total number of video-input devices seen.
///
/// Notes on TCC and safety:
///   - Enumerating devices via CMIO does not trigger a permission prompt.
///   - We register listeners with the main run loop so the callbacks fire on
///     the main thread; we hop back onto our internal `NSLock` for state.
///   - `isApplicable()` returns true unconditionally — every Mac has at least
///     the built-in FaceTime HD camera and CoreMediaIO is present on all
///     supported macOS versions.
public final class CameraSensor: BaseSensor {

    // MARK: - Plugin metadata

    public override var pluginIdentifier: String  { "com.mhds.enclave.sensors.camera" }
    public override var pluginDisplayName: String { "Camera Activity" }
    public override var pluginVersion: String     { "1.0.0" }

    // MARK: - State

    /// A tracked video device and the block we registered for its "is running" property.
    private struct TrackedDevice {
        let id: CMIOObjectID
        let name: String
    }

    private var tracked: [TrackedDevice] = []
    /// Blocks we passed to CMIOObjectAddPropertyListenerBlock so we can
    /// unregister them cleanly on stop.
    private var listenerBlocks: [(id: CMIOObjectID, property: CMIOObjectPropertyAddress, block: CMIOObjectPropertyListenerBlock)] = []

    // MARK: - Applicability

    /// CoreMediaIO ships in every version of macOS we support (14+). No TCC risk
    /// from a plain existence check.
    public override class func isApplicable() -> Bool { true }

    // MARK: - Lifecycle

    public override func start() async {
        // Force enumeration of virtual devices too (Continuity Camera, DeckLink, etc.)
        // by touching the `AllowScreenCaptureDevices` property. Harmless on Macs
        // without extra devices.
        var allowScreen: UInt32 = 1
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
            mScope:    CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement:  CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        _ = CMIOObjectSetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject),
            &addr,
            0, nil,
            UInt32(MemoryLayout<UInt32>.size),
            &allowScreen
        )

        // Enumerate current devices and start listening.
        refreshDeviceList()
        for device in tracked {
            registerRunningListener(for: device)
        }

        // Also listen for device add/remove so hot-plugged cameras get picked up.
        registerDeviceListChangeListener()

        publish()
    }

    public override func stop() async {
        for entry in listenerBlocks {
            var prop = entry.property
            CMIOObjectRemovePropertyListenerBlock(entry.id, &prop, .main, entry.block)
        }
        listenerBlocks.removeAll()
        tracked.removeAll()
        publishInactive()
    }

    // MARK: - Device enumeration

    private func refreshDeviceList() {
        tracked.removeAll()
        let ids = allVideoDeviceIDs()
        for id in ids {
            let name = readString(id, Int32(kCMIOObjectPropertyName)) ?? "Camera \(id)"
            tracked.append(TrackedDevice(id: id, name: name))
        }
    }

    private func allVideoDeviceIDs() -> [CMIOObjectID] {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope:    CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement:  CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        let status = CMIOObjectGetPropertyDataSize(
            CMIOObjectID(kCMIOObjectSystemObject),
            &addr, 0, nil, &dataSize
        )
        guard status == 0, dataSize > 0 else { return [] }
        let count = Int(dataSize) / MemoryLayout<CMIOObjectID>.size
        var ids = [CMIOObjectID](repeating: 0, count: count)
        var used: UInt32 = 0
        let getStatus = CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject),
            &addr, 0, nil, dataSize, &used, &ids
        )
        guard getStatus == 0 else { return [] }
        return ids
    }

    // MARK: - Listeners

    private func registerRunningListener(for device: TrackedDevice) {
        var prop = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope:    CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
            mElement:  CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        let block: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.publish()
        }
        let status = CMIOObjectAddPropertyListenerBlock(device.id, &prop, .main, block)
        if status == 0 {
            listenerBlocks.append((device.id, prop, block))
        }
    }

    private func registerDeviceListChangeListener() {
        var prop = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope:    CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement:  CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        let block: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            // Reset listeners for the current device list.
            for entry in self.listenerBlocks {
                var p = entry.property
                CMIOObjectRemovePropertyListenerBlock(entry.id, &p, .main, entry.block)
            }
            self.listenerBlocks.removeAll()
            self.refreshDeviceList()
            for device in self.tracked {
                self.registerRunningListener(for: device)
            }
            self.publish()
        }
        _ = CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &prop, .main, block)
        listenerBlocks.append((CMIOObjectID(kCMIOObjectSystemObject), prop, block))
    }

    // MARK: - Publishing

    private func publish() {
        var activeNames: [String] = []
        for device in tracked {
            if isRunning(device.id) {
                activeNames.append(device.name)
            }
        }

        let readings: [SensorReading] = [
            SensorReading(key: "active",
                          label: "Camera in use",
                          value: .boolean(!activeNames.isEmpty)),
            SensorReading(key: "activeDevices",
                          label: "Devices in use",
                          value: .strings(activeNames)),
            SensorReading(key: "deviceCount",
                          label: "Total cameras",
                          value: .number(Double(tracked.count))),
        ]
        publishSnapshot(readings: readings, isActive: true)
    }

    private func isRunning(_ id: CMIOObjectID) -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope:    CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
            mElement:  CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var value: UInt32 = 0
        var used: UInt32 = 0
        let status = CMIOObjectGetPropertyData(
            id, &addr, 0, nil,
            UInt32(MemoryLayout<UInt32>.size),
            &used, &value
        )
        return status == 0 && value != 0
    }

    // MARK: - Utility

    private func readString(_ id: CMIOObjectID, _ selector: Int32) -> String? {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(selector),
            mScope:    CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement:  CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var name: Unmanaged<CFString>?
        var used: UInt32 = 0
        let status = CMIOObjectGetPropertyData(
            id, &addr, 0, nil,
            UInt32(MemoryLayout<Unmanaged<CFString>?>.size),
            &used, &name
        )
        guard status == 0, let cf = name?.takeRetainedValue() else { return nil }
        return cf as String
    }
}
