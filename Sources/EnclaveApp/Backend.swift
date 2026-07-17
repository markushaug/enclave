import Foundation
import EnclaveSDK
import WiFiSensor
import FilePresenceSensor
import PowerSensor
import MonitorSensor
import ActiveApplicationSensor
import RunningApplicationSensor
import MountedVolumeSensor
import ScreenLockSensor
import USBSensor
import BluetoothSensor
import NetworkLinkSensor
import IPAddressSensor
import DNSSensor
import AudioOutputSensor
import LocationSensor
import LaptopLidSensor
import TimeOfDaySensor
import HostAvailabilitySensor
import CameraSensor
import ArpWatchSensor
import IdleSensor
import BuiltinEvaluator
import ShortcutAction
import ShellScriptAction
import OpenAction
import OpenURLAction
import OpenAndHideAction
import QuitApplicationAction
import SpeakAction
import MountVolumeAction
import UnmountVolumeAction
import DesktopBackgroundAction
import ToggleWiFiAction
import TimeMachineAction
import SleepPreventionAction
import ScreenSaverStartAction
import LockKeychainAction
import NetworkLocationAction
import DefaultPrinterAction
import OnePasswordLockAction

/// Top-level coordinator. Owns the database, socket server, profile store,
/// plugin loader, plugin registry, sensor coordinator, rule store, and rule engine.
final class Backend {
    let appDatabase: AppDatabase
    let profileStore: ProfileStore
    let ruleStore: RuleStore

    let placeStore: PlaceStore
    let pluginRegistry = PluginRegistry()
    let evaluatorRegistry = EvaluatorRegistry()
    let actionRegistry = ActionRegistry()
    let sensorConfigStore = SensorConfigStore()
    lazy var sensorCoordinator = SensorCoordinator(configStore: sensorConfigStore)
    lazy var ruleEngine = RuleEngine(
        ruleStore: ruleStore,
        profileStore: profileStore,
        evaluatorRegistry: evaluatorRegistry
    )
    lazy var profileActionStore = ProfileActionStore(db: appDatabase)
    lazy var profileActivationManager = ProfileActivationManager(
        actionStore: profileActionStore,
        actionRegistry: actionRegistry,
        profileStore: profileStore
    )
    let startedAt = Date()
    private let locationAuthorizer = LocationAuthorizer()

    /// Last-known boolean state per watchdog signal (`lid`, `camera`, ...).
    /// Used to detect edges so we only notify on true → false / false → true
    /// transitions, not every sensor tick. Not persisted — starts fresh on
    /// each app launch, which means the first tick after boot will not fire
    /// a notification even if a signal is already active (correct: alerts
    /// should be about changes the user witnessed, not startup state).
    private var signalEdgeState: [String: Bool] = [:]

    private lazy var pluginLoader = PluginLoader(registry: pluginRegistry, sensors: sensorCoordinator)
    private var socketServer: SocketServer?

    init() {
        do {
            appDatabase = try AppDatabase.openShared()
        } catch {
            fatalError("Failed to open database: \(error)")
        }
        profileStore = ProfileStore(db: appDatabase)
        ruleStore = RuleStore(db: appDatabase)
        placeStore = PlaceStore(db: appDatabase)
    }

    func start() {
        log("Starting Enclave backend (pid \(ProcessInfo.processInfo.processIdentifier))", EnclaveLogger.general)

        // Register the PlaceLookup bridge before any sensors start so the
        // LocationSensor's first tick can already resolve currentPlace.
        // Cache warmup is async; the sensor tolerates an empty list.
        PlaceLookupBridge.shared.register(PlaceStoreLookupAdapter(placeStore))
        Task { [placeStore] in await placeStore.warmCache() }
        locationAuthorizer.onAuthorized = { [weak self] in
            guard let self else { return }
            Task { await self.sensorCoordinator.refreshAllSensors() }
        }
        locationAuthorizer.requestIfNeeded()
        setupSocketServer()
        registerStaticEvaluators()
        registerStaticActions()
        registerStaticPlugins()
        pluginLoader.discoverPlugins()
        // Fire a user notification on every trust transition. Independent of
        // any other observers — EffectiveTrust supports N observers.
        EffectiveTrust.shared.addObserver { from, to in
            Notifier.trustChanged(from: from, to: to)
        }

        // Wire sensor updates → posture degradation → rule evaluation → profile activation.
        // Order matters: degradation before activation, so guardrail transitions
        // driven by the new active set see the correct EffectiveTrust value.
        Task { [weak self] in
            guard let self else { return }
            await self.sensorCoordinator.setSnapshotCallback { [weak self] snapshots in
                guard let self else { return }
                do {
                    let active = try await self.ruleEngine.evaluate(snapshots: snapshots)
                    self.emitPostureAlerts(from: snapshots)
                    await self.profileActivationManager.update(active)
                } catch {
                    logError("Rule evaluation error: \(error)", EnclaveLogger.rules)
                }
            }
        }
        log("Backend ready", EnclaveLogger.general)
    }

    // MARK: - Posture degradation

    /// Fire notifications when watchdog signals cross an edge.
    ///
    /// Trust demotion is intentionally NOT wired here — trust is a pure
    /// function of the currently-active profiles' declared trust levels.
    /// If you want your Mac to be Untrusted when the lid closes, add a
    /// profile rule that requires `lidClosed = false` on your Trusted
    /// profile; the rule engine will deactivate it naturally.
    ///
    /// Each signal is gated by its individual `AlertSettings.notify*` toggle.
    /// The last-known state per signal is cached in `signalEdgeState` so we
    /// only notify on rising/falling transitions, not every tick.
    private func emitPostureAlerts(from snapshots: [SensorSnapshot]) {
        let s = AlertSettings.shared

        checkSignal(
            key: "lid",
            enabled: s.notifyOnLidClosed,
            sensorID: "com.mhds.enclave.sensors.laptoplid",
            readingKey: "lidClosed",
            snapshots: snapshots,
            titleActive: "💻 Lid closed",
            titleClear: "💻 Lid opened",
            bodyActive: "Laptop lid closed.",
            bodyClear: "Laptop lid opened."
        )
        checkSignal(
            key: "screenLock",
            enabled: s.notifyOnScreenLocked,
            sensorID: "com.mhds.enclave.sensors.screenlock",
            readingKey: "locked",
            snapshots: snapshots,
            titleActive: "🔒 Screen locked",
            titleClear: "🔓 Screen unlocked",
            bodyActive: "Screen became locked.",
            bodyClear: "Screen became unlocked."
        )
        checkSignal(
            key: "camera",
            enabled: s.notifyOnCameraActive,
            sensorID: "com.mhds.enclave.sensors.camera",
            readingKey: "active",
            snapshots: snapshots,
            titleActive: "📷 Camera became active",
            titleClear: "📷 Camera turned off",
            bodyActive: cameraBodyText(from: snapshots),
            bodyClear: "Camera activity ended."
        )
        checkSignal(
            key: "arp",
            enabled: s.notifyOnArpAnomaly,
            sensorID: "com.mhds.enclave.sensors.arpwatch",
            readingKey: "anomaly",
            snapshots: snapshots,
            titleActive: "🛰️ Network ARP anomaly",
            titleClear: "🛰️ ARP anomaly cleared",
            bodyActive: "Gateway MAC on this Wi-Fi network changed unexpectedly.",
            bodyClear: "Gateway MAC matches the recorded baseline again."
        )
        checkSignal(
            key: "idle",
            enabled: s.notifyOnInactive,
            sensorID: "com.mhds.enclave.sensors.idle",
            readingKey: "inactive",
            snapshots: snapshots,
            titleActive: "💤 Mac inactive",
            titleClear: "🖱️ Mac active",
            bodyActive: "No keyboard or mouse input for a while.",
            bodyClear: "User input resumed."
        )
    }

    /// Read a boolean reading and, if it flipped state since the last tick,
    /// send one notification. When the per-signal toggle is off we still
    /// track state so we don't emit a stale-edge notification the moment
    /// the user re-enables it.
    private func checkSignal(
        key: String,
        enabled: Bool,
        sensorID: String,
        readingKey: String,
        snapshots: [SensorSnapshot],
        titleActive: String,
        titleClear: String,
        bodyActive: String,
        bodyClear: String
    ) {
        let value: Bool
        if let snap = snapshots.first(where: { $0.sensorID == sensorID }),
           let reading = snap.readings.first(where: { $0.key == readingKey }),
           case .boolean(let v) = reading.value {
            value = v
        } else {
            value = false
        }
        let previous = signalEdgeState[key] ?? false
        signalEdgeState[key] = value
        guard enabled, value != previous else { return }
        if value {
            Notifier.send(title: titleActive, body: bodyActive)
        } else {
            Notifier.send(title: titleClear, body: bodyClear)
        }
    }

    /// Compose the alert body for the camera signal — includes device names
    /// pulled from the same snapshot that raised the boolean.
    private func cameraBodyText(from snapshots: [SensorSnapshot]) -> String {
        guard let snap = snapshots.first(where: { $0.sensorID == "com.mhds.enclave.sensors.camera" }),
              let devices = snap.readings.first(where: { $0.key == "activeDevices" }),
              case .strings(let names) = devices.value, !names.isEmpty else {
            return "A camera is capturing now."
        }
        return "\(names.joined(separator: ", ")) is capturing now."
    }

    private func registerStaticEvaluators() {
        Task {
            await evaluatorRegistry.register(DefaultEvaluator())
        }
    }

    private func registerStaticActions() {
        Task {
            await actionRegistry.register(ShellScriptAction())
            await actionRegistry.register(OpenAction())
            await actionRegistry.register(OpenURLAction())
            await actionRegistry.register(OpenAndHideAction())
            await actionRegistry.register(QuitApplicationAction())
            await actionRegistry.register(SpeakAction())
            await actionRegistry.register(MountVolumeAction())
            await actionRegistry.register(UnmountVolumeAction())
            await actionRegistry.register(DesktopBackgroundAction())
            await actionRegistry.register(StartTimeMachineAction())
            await actionRegistry.register(SetTimeMachineDestinationAction())
            await actionRegistry.register(PreventDisplaySleepAction())
            await actionRegistry.register(PreventSystemSleepAction())
            await actionRegistry.register(ScreenSaverStartAction())
            await actionRegistry.register(LockKeychainAction())
            await actionRegistry.register(NetworkLocationAction())
            await actionRegistry.register(DefaultPrinterAction())
            if OnePasswordLockAction.isApplicable() {
                await actionRegistry.register(OnePasswordLockAction())
            }
            if ToggleWiFiAction.isApplicable() {
                await actionRegistry.register(ToggleWiFiAction())
            }
            if ShortcutAction.isApplicable() {
                await actionRegistry.register(ShortcutAction())
            }
        }
    }

    /// Registers plugins that are statically linked into the backend binary for development.
    /// When plugins ship as proper .bundle files this list shrinks to nothing.
    private func registerStaticPlugins() {
        Task {
            await registerSensor(WiFiSensor())
            await registerSensor(FilePresenceSensor())
            await registerSensor(PowerSensor())
            await registerSensor(MonitorSensor())
            await registerSensor(ActiveApplicationSensor())
            await registerSensor(RunningApplicationSensor())
            await registerSensor(MountedVolumeSensor())
            await registerSensor(ScreenLockSensor())
            await registerSensor(USBSensor())
            await registerSensor(BluetoothSensor())
            await registerSensor(NetworkLinkSensor())
            await registerSensor(IPAddressSensor())
            await registerSensor(DNSSensor())
            await registerSensor(AudioOutputSensor())
            await registerSensor(LocationSensor())
            await registerSensor(TimeOfDaySensor())
            await registerSensor(HostAvailabilitySensor())
            await registerSensor(CameraSensor())
            await registerSensor(ArpWatchSensor())
            await registerSensor(IdleSensor())
            if LaptopLidSensor.isApplicable() {
                await registerSensor(LaptopLidSensor())
            }
            // After sensors are registered, push current rule keys to any dynamic sensors.
            await refreshDynamicSensorKeys()
        }
    }

    /// Queries all rules and pushes each sensor's monitored key set to any
    /// DynamicKeySensor that has rules referencing it, then forces an immediate
    /// rule evaluation with current sensor snapshots.
    ///
    /// Called after any rule create, update, or delete. The explicit
    /// triggerSnapshotCallback() at the end ensures that rule changes take effect
    /// immediately even when no dynamic sensor happens to fire on its own (e.g.
    /// a MountedVolume or WiFi rule that was just edited).
    func refreshDynamicSensorKeys() async {
        do {
            let rules = try await ruleStore.list()
            // Group enabled rule readingKeys by sensorID for dynamic sensors only.
            var keysBySensor: [String: [String]] = [:]
            for rule in rules where rule.enabled {
                keysBySensor[rule.sensorID, default: []].append(rule.readingKey)
            }
            // For each dynamic sensor, pass its keys (or empty if no rules reference it).
            let dynamicIDs = await sensorCoordinator.dynamicSensorIDs()
            for id in dynamicIDs {
                let keys = keysBySensor[id] ?? []
                await sensorCoordinator.setMonitoredKeys(keys, forSensor: id)
            }
        } catch {
            logError("refreshDynamicSensorKeys error: \(error)", EnclaveLogger.rules)
        }
        // Force an evaluation with current snapshots so that rule edits (negate
        // toggle, weight change, enable/disable) take effect immediately regardless
        // of whether any sensor happened to push a new snapshot on its own.
        await sensorCoordinator.triggerSnapshotCallback()
    }

    private func registerSensor(_ sensor: any SensorPlugin) async {
        guard type(of: sensor).isApplicable() else {
            log("Sensor \(sensor.pluginIdentifier) is not applicable on this system — skipping", EnclaveLogger.sensors)
            return
        }
        let info = PluginInfo(
            id: sensor.pluginIdentifier,
            displayName: sensor.pluginDisplayName,
            version: sensor.pluginVersion,
            category: .sensor,
            source: .bundled
        )
        await pluginRegistry.register(info)
        await sensorCoordinator.add(sensor)
    }

    private func setupSocketServer() {
        let handler = RequestHandler(
            store: profileStore,
            rules: ruleStore,
            places: placeStore,
            profileActions: profileActionStore,
            registry: pluginRegistry,
            evaluators: evaluatorRegistry,
            actionTypes: actionRegistry,
            sensors: sensorCoordinator,
            ruleEngine: ruleEngine,
            activationManager: profileActivationManager,
            backend: self
        )
        let server = SocketServer(handler: handler)
        server.start()
        socketServer = server
        log("Socket server active at \(EnclaveSocketPath)", EnclaveLogger.socket)
    }
}

// log() / logDebug() / logError() are defined in EnclaveLogger.swift
