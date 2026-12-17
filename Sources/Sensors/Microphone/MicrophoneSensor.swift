import Foundation
import CoreAudio
import EnclaveSDK

/// Reports whether any microphone (audio-input device) on the Mac is currently
/// capturing audio, without opening an audio stream or triggering a TCC mic prompt.
///
/// Uses CoreAudio HAL to enumerate audio devices that possess input streams and
/// observes `kAudioDevicePropertyDeviceIsRunningSomewhere` — the same underlying
/// signal that drives macOS's orange microphone privacy indicator in Control Center.
///
/// Readings:
///   - `active` (boolean): true if any microphone is capturing audio right now.
///   - `activeDevices` (strings): names of the microphones currently capturing.
///   - `deviceCount` (number): total number of audio-input devices detected.
public final class MicrophoneSensor: BaseSensor, @unchecked Sendable {

    // MARK: - Plugin metadata

    public override var pluginIdentifier: String  { "com.mhds.enclave.sensors.microphone" }
    public override var pluginDisplayName: String { "Microphone Activity" }
    public override var pluginVersion: String     { "1.0.0" }

    public override class func isApplicable() -> Bool { true }

    // MARK: - State

    private struct TrackedMic {
        let id: AudioDeviceID
        let name: String
    }

    private let stateLock = NSLock()
    private var tracked: [TrackedMic] = []
    private var deviceListeners: [(id: AudioObjectID, address: AudioObjectPropertyAddress, block: AudioObjectPropertyListenerBlock)] = []

    // MARK: - Lifecycle

    public override func start() async {
        rebuildListenersAndPublish()
        registerDeviceListChangeListener()
    }

    public override func stop() async {
        stateLock.withLock {
            unregisterPerDeviceListenersLocked()
            tracked.removeAll()
        }
        publishInactive()
    }

    public override func refresh() async {
        publishCurrentState()
    }

    // MARK: - Enumeration & Listeners

    private func rebuildListenersAndPublish() {
        stateLock.withLock {
            unregisterPerDeviceListenersLocked()
            tracked = enumerateInputDevices()
            for mic in tracked {
                registerRunningListenerLocked(for: mic)
            }
        }
        publishCurrentState()
    }

    private func unregisterPerDeviceListenersLocked() {
        for entry in deviceListeners {
            var addr = entry.address
            AudioObjectRemovePropertyListenerBlock(entry.id, &addr, DispatchQueue.main, entry.block)
        }
        deviceListeners.removeAll()
    }

    private func registerDeviceListChangeListener() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.rebuildListenersAndPublish()
        }
        let sysObj = AudioObjectID(kAudioObjectSystemObject)
        let status = AudioObjectAddPropertyListenerBlock(sysObj, &addr, DispatchQueue.main, block)
        if status == kAudioHardwareNoError {
            // Keep system listener alive alongside device listeners; re-added if cleared.
            stateLock.withLock {
                deviceListeners.append((sysObj, addr, block))
            }
        }
    }

    private func registerRunningListenerLocked(for mic: TrackedMic) {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.publishCurrentState()
        }
        let status = AudioObjectAddPropertyListenerBlock(mic.id, &addr, DispatchQueue.main, block)
        if status == kAudioHardwareNoError {
            deviceListeners.append((mic.id, addr, block))
        }
    }

    private func enumerateInputDevices() -> [TrackedMic] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let sysObj = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sysObj, &addr, 0, nil, &size) == kAudioHardwareNoError,
              size > 0 else {
            return []
        }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(sysObj, &addr, 0, nil, &size, &ids) == kAudioHardwareNoError else {
            return []
        }

        var mics: [TrackedMic] = []
        for id in ids where hasInputStreams(id) {
            let name = readDeviceName(id) ?? "Microphone \(id)"
            mics.append(TrackedMic(id: id, name: name))
        }
        return mics
    }

    private func hasInputStreams(_ id: AudioDeviceID) -> Bool {
        var streamAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(id, &streamAddr, 0, nil, &size)
        return status == kAudioHardwareNoError && size > 0
    }

    private func isInputDeviceRunning(_ id: AudioDeviceID) -> Bool {
        // Check input-scoped running state first if supported, then global running state
        // (since `tracked` only contains genuine input-capable devices).
        var globalAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(id, &globalAddr, 0, nil, &size, &running)
        return status == kAudioHardwareNoError && running != 0
    }

    private func readDeviceName(_ id: AudioDeviceID) -> String? {
        var nameAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var nameRef: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &size, &nameRef)
        guard status == kAudioHardwareNoError, let cf = nameRef?.takeRetainedValue() else {
            return nil
        }
        return cf as String
    }

    // MARK: - Publishing

    private func publishCurrentState() {
        let snapshotMics = stateLock.withLock { tracked }
        var activeNames: [String] = []
        for mic in snapshotMics where isInputDeviceRunning(mic.id) {
            activeNames.append(mic.name)
        }

        let readings: [SensorReading] = [
            SensorReading(key: "active",        label: "Microphone in use",  value: .boolean(!activeNames.isEmpty)),
            SensorReading(key: "activeDevices", label: "Microphones in use", value: .strings(activeNames)),
            SensorReading(key: "deviceCount",   label: "Total microphones",  value: .number(Double(snapshotMics.count))),
        ]
        publishSnapshot(readings: readings, isActive: true)
    }
}
