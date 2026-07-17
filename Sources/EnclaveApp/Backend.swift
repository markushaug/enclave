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
    let guardrailStore: GuardrailStore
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
    lazy var guardrailEngine = GuardrailEngine(
        store: guardrailStore,
        actionRegistry: actionRegistry
    )
    lazy var profileActionStore = ProfileActionStore(db: appDatabase)
    lazy var profileActivationManager = ProfileActivationManager(
        actionStore: profileActionStore,
        actionRegistry: actionRegistry,
        profileStore: profileStore
    )
    let startedAt = Date()
    private let locationAuthorizer = LocationAuthorizer()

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
        guardrailStore = GuardrailStore(db: appDatabase)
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
        // Guardrails observe EffectiveTrust transitions rather than sensor
        // snapshots. Start it up here — it registers its transition callback
        // and stays idle until a real transition happens.
        Task { [guardrailEngine] in await guardrailEngine.start() }

        // Fire a user notification on every trust transition. Independent of
        // the guardrail engine — EffectiveTrust now supports N observers, so
        // registration order doesn't matter.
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
                    self.updatePostureDegradation(from: snapshots, active: active)
                    await self.profileActivationManager.update(active)
                } catch {
                    logError("Rule evaluation error: \(error)", EnclaveLogger.rules)
                }
            }
        }
        log("Backend ready", EnclaveLogger.general)
    }

    // MARK: - Posture degradation

    /// Apply adverse posture signals to EffectiveTrust so guardrails and
    /// gated actions see the correct live trust level.
    ///
    /// Signals wired here:
    ///   - Lid closed → sets the `.lidClosed` degradation reason.
    ///     Rationale: someone shut the laptop; assume the environment may have
    ///     changed (moved rooms, packed for travel).
    ///
    /// The "expected monitor missing" degradation is already handled implicitly
    /// by rule matching — if a Trusted profile requires a monitor and the
    /// monitor disappears, the profile deactivates and effective trust drops
    /// via `EffectiveTrust.update(activeProfiles:)` naturally.
    private func updatePostureDegradation(from snapshots: [SensorSnapshot], active: [ActiveProfile]) {
        let settings = TrustCenterSettings.shared

        // Refresh the enrichment cache used by Notifier for alert body text.
        // We do this every tick regardless of whether posture demotion is on
        // so the cache stays current if the user flips the toggle mid-session.
        if let cameraSnap = snapshots.first(where: { $0.sensorID == "com.mhds.enclave.sensors.camera" }),
           let devices = cameraSnap.readings.first(where: { $0.key == "activeDevices" }),
           case .strings(let names) = devices.value {
            PostureCache.shared.setActiveCameraDevices(names)
        }

        applyPostureSignal(
            .lidClosed,
            enabled: settings.demoteOnLidClosed,
            sensorID: "com.mhds.enclave.sensors.laptoplid",
            readingKey: "lidClosed",
            snapshots: snapshots
        )
        applyPostureSignal(
            .screenLocked,
            enabled: settings.demoteOnScreenLocked,
            sensorID: "com.mhds.enclave.sensors.screenlock",
            readingKey: "locked",
            snapshots: snapshots
        )
        applyPostureSignal(
            .cameraActive,
            enabled: settings.demoteOnCameraActive,
            sensorID: "com.mhds.enclave.sensors.camera",
            readingKey: "active",
            snapshots: snapshots
        )
        applyPostureSignal(
            .arpAnomaly,
            enabled: settings.demoteOnArpAnomaly,
            sensorID: "com.mhds.enclave.sensors.arpwatch",
            readingKey: "anomaly",
            snapshots: snapshots
        )
        applyPostureSignal(
            .inactive,
            enabled: settings.demoteOnInactive,
            sensorID: "com.mhds.enclave.sensors.idle",
            readingKey: "inactive",
            snapshots: snapshots
        )

        _ = active  // reserved for future signals that need the active list
    }

    /// Apply a single posture signal and fire a user notification when the
    /// reason's active state actually flips (rising or falling edge). When
    /// the Trust Center toggle for the signal is off, we clear the reason
    /// unconditionally so a stale "still firing" doesn't linger after the
    /// user disables it.
    private func applyPostureSignal(
        _ reason: EffectiveTrust.DegradationReason,
        enabled: Bool,
        sensorID: String,
        readingKey: String,
        snapshots: [SensorSnapshot]
    ) {
        let active: Bool
        if !enabled {
            active = false
        } else if let snap = snapshots.first(where: { $0.sensorID == sensorID }),
                  let reading = snap.readings.first(where: { $0.key == readingKey }),
                  case .boolean(let value) = reading.value {
            active = value
        } else {
            // Sensor missing / reading missing — treat as inactive rather than
            // leaving the previous state stuck.
            active = false
        }
        let edge = EffectiveTrust.shared.setReason(reason, active: active)
        if edge {
            Notifier.postureSignal(reason, active: active)
        }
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
            guardrails: guardrailStore,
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
