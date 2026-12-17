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
import MicrophoneSensor
import PersistenceSensor
import NetworkPostureSensor
import RemoteSessionSensor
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
import NotifyActionPlugin

/// Top-level coordinator. Owns the database, socket server, YAML ConfigSyncManager,
/// profile/rule/place/action stores, sensor coordinator, and boolean rule engine.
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
    lazy var configSync = ConfigSyncManager(
        profileStore: profileStore,
        ruleStore: ruleStore,
        placeStore: placeStore,
        actionStore: profileActionStore
    )

    let startedAt = Date()
    private let locationAuthorizer = LocationAuthorizer()

    private let alertLock = NSLock()
    private var signalEdgeState: [String: Bool] = [:]
    private var customRuleEdgeState: [UUID: Bool] = [:]
    private var customRuleLastFired: [UUID: Date] = [:]

    /// Callback invoked when external YAML files are hot-reloaded on disk.
    var onExternalConfigReloaded: (@Sendable () -> Void)?

    private lazy var pluginLoader = PluginLoader(registry: pluginRegistry, sensors: sensorCoordinator)
    private var socketServer: SocketServer?

    init() {
        do {
            appDatabase = try AppDatabase.openShared()
        } catch {
            fatalError("Failed to open database: \(error)")
        }
        profileStore = ProfileStore(db: appDatabase)
        ruleStore    = RuleStore(db: appDatabase)
        placeStore   = PlaceStore(db: appDatabase)
    }

    func start() {
        log("Starting Enclave backend (pid \(ProcessInfo.processInfo.processIdentifier))", EnclaveLogger.general)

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

        EffectiveTrust.shared.addObserver { [weak self] from, to in
            Task { [weak self] in
                let snaps = await self?.sensorCoordinator.allSnapshots() ?? []
                Notifier.trustChanged(from: from, to: to, snapshots: snaps)
            }
        }

        Task { [weak self] in
            guard let self else { return }

            await self.configSync.setOnExternalReload { [weak self] in
                guard let self else { return }
                await self.placeStore.warmCache()
                await self.refreshDynamicSensorKeys()
                self.onExternalConfigReloaded?()
            }
            await self.configSync.bootstrap()

            await self.sensorCoordinator.setSnapshotCallback { [weak self] snapshots in
                guard let self else { return }
                do {
                    let active = try await self.ruleEngine.evaluate(snapshots: snapshots)
                    await self.emitPostureAndCustomAlerts(from: snapshots)
                    await self.profileActivationManager.update(active)
                } catch {
                    logError("Rule evaluation error: \(error)", EnclaveLogger.rules)
                }
            }
            await self.refreshDynamicSensorKeys()
        }
        log("Backend ready", EnclaveLogger.general)
    }

    // MARK: - Watchdogs & Custom Notification Rules

    private func emitPostureAndCustomAlerts(from snapshots: [SensorSnapshot]) async {
        let s = AlertSettings.shared
        let t = s.templates
        let trust = EffectiveTrust.shared.trust

        checkSignal(
            key: "lid",
            enabled: s.notifyOnLidClosed,
            sensorID: "com.mhds.enclave.sensors.laptoplid",
            readingKey: "lidClosed",
            snapshots: snapshots,
            source: "Watchdog · Lid",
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
            source: "Watchdog · Lock",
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
            source: "Watchdog · Camera",
            titleActive: NotificationTemplateEngine.render(t.cameraActiveTitle, snapshots: snapshots, trust: trust),
            titleClear: "📷 Camera turned off",
            bodyActive: NotificationTemplateEngine.render(t.cameraActiveBody, snapshots: snapshots, trust: trust),
            bodyClear: "Camera activity ended."
        )
        checkSignal(
            key: "microphone",
            enabled: s.notifyOnMicrophoneActive,
            sensorID: "com.mhds.enclave.sensors.microphone",
            readingKey: "active",
            snapshots: snapshots,
            source: "Watchdog · Microphone",
            titleActive: NotificationTemplateEngine.render(t.microphoneActiveTitle, snapshots: snapshots, trust: trust),
            titleClear: "🎙️ Microphone turned off",
            bodyActive: NotificationTemplateEngine.render(t.microphoneActiveBody, snapshots: snapshots, trust: trust),
            bodyClear: "Microphone activity ended."
        )
        checkSignal(
            key: "persistence",
            enabled: s.notifyOnPersistenceAnomaly,
            sensorID: "com.mhds.enclave.sensors.persistence",
            readingKey: "anomaly",
            snapshots: snapshots,
            source: "Watchdog · Persistence",
            titleActive: "🛡️ New Persistence Item Detected",
            titleClear: "🛡️ Persistence Baseline Clean",
            bodyActive: NotificationTemplateEngine.render("Unexpected item: {{persistence}}", snapshots: snapshots, trust: trust),
            bodyClear: "Persistence inventory matches baseline."
        )
        checkSignal(
            key: "remoteSession",
            enabled: s.notifyOnRemoteSession,
            sensorID: "com.mhds.enclave.sensors.remotesession",
            readingKey: "active",
            snapshots: snapshots,
            source: "Watchdog · Remote Access",
            titleActive: "🖥️ Incoming Remote Session",
            titleClear: "🖥️ Remote Session Ended",
            bodyActive: NotificationTemplateEngine.render("Active remote login: {{ssh}}", snapshots: snapshots, trust: trust),
            bodyClear: "All remote sessions disconnected."
        )
        checkSignal(
            key: "systemProxy",
            enabled: s.notifyOnProxyChange,
            sensorID: "com.mhds.enclave.sensors.networkposture",
            readingKey: "proxyActive",
            snapshots: snapshots,
            source: "Watchdog · Proxy",
            titleActive: "🌐 System Network Proxy Enabled",
            titleClear: "🌐 System Network Proxy Disabled",
            bodyActive: NotificationTemplateEngine.render("Traffic routed via {{proxy}}.", snapshots: snapshots, trust: trust),
            bodyClear: "Direct network routing restored."
        )
        checkSignal(
            key: "arp",
            enabled: s.notifyOnArpAnomaly,
            sensorID: "com.mhds.enclave.sensors.arpwatch",
            readingKey: "anomaly",
            snapshots: snapshots,
            source: "Watchdog · ARP",
            titleActive: NotificationTemplateEngine.render(t.arpAnomalyTitle, snapshots: snapshots, trust: trust),
            titleClear: "🛰️ ARP anomaly cleared",
            bodyActive: NotificationTemplateEngine.render(t.arpAnomalyBody, snapshots: snapshots, trust: trust),
            bodyClear: "Gateway MAC matches the recorded baseline again."
        )
        checkSignal(
            key: "idle",
            enabled: s.notifyOnInactive,
            sensorID: "com.mhds.enclave.sensors.idle",
            readingKey: "inactive",
            snapshots: snapshots,
            source: "Watchdog · Idle",
            titleActive: NotificationTemplateEngine.render(t.inactiveTitle, snapshots: snapshots, trust: trust),
            titleClear: "🖱️ Mac active",
            bodyActive: NotificationTemplateEngine.render(t.inactiveBody, snapshots: snapshots, trust: trust),
            bodyClear: "User input resumed."
        )

        // Evaluate custom user-defined notification rules
        for rule in s.customRules where rule.enabled {
            let matched = await ruleEngine.evaluateStandaloneGroup(rule.when, snapshots: snapshots)
            let shouldFire: (rising: Bool, allowed: Bool) = alertLock.withLock {
                let prev = customRuleEdgeState[rule.id] ?? false
                customRuleEdgeState[rule.id] = matched
                guard matched != prev else { return (false, false) }
                let now = Date()
                if let last = customRuleLastFired[rule.id],
                   now.timeIntervalSince(last) < Double(rule.cooldownSeconds) {
                    return (matched, false)
                }
                if matched || rule.notifyOnClear {
                    customRuleLastFired[rule.id] = now
                    return (matched, true)
                }
                return (matched, false)
            }

            if shouldFire.allowed {
                if shouldFire.rising {
                    let title = NotificationTemplateEngine.render(rule.title, snapshots: snapshots, trust: trust)
                    let body  = NotificationTemplateEngine.render(rule.body, snapshots: snapshots, trust: trust)
                    Notifier.send(title: title, body: body, source: rule.name)
                } else if rule.notifyOnClear {
                    let rawTitle = rule.clearTitle.isEmpty ? "\(rule.name) cleared" : rule.clearTitle
                    let title = NotificationTemplateEngine.render(rawTitle, snapshots: snapshots, trust: trust)
                    let body  = NotificationTemplateEngine.render(rule.clearBody, snapshots: snapshots, trust: trust)
                    Notifier.send(title: title, body: body, source: rule.name)
                }
            }
        }
    }

    private func checkSignal(
        key: String,
        enabled: Bool,
        sensorID: String,
        readingKey: String,
        snapshots: [SensorSnapshot],
        source: String,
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
        let changed: Bool = alertLock.withLock {
            let previous = signalEdgeState[key] ?? false
            signalEdgeState[key] = value
            return value != previous
        }
        guard enabled, changed else { return }
        if value {
            Notifier.send(title: titleActive, body: bodyActive, source: source)
        } else {
            Notifier.send(title: titleClear, body: bodyClear, source: source)
        }
    }

    // MARK: - Plugin Registration

    private func registerStaticEvaluators() {
        Task {
            await evaluatorRegistry.register(DefaultEvaluator())
        }
    }

    private func registerStaticActions() {
        Task {
            await actionRegistry.register(SendNotificationAction())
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
            await registerSensor(MicrophoneSensor())
            await registerSensor(PersistenceSensor())
            await registerSensor(NetworkPostureSensor())
            await registerSensor(RemoteSessionSensor())
            await registerSensor(ArpWatchSensor())
            await registerSensor(IdleSensor())
            if LaptopLidSensor.isApplicable() {
                await registerSensor(LaptopLidSensor())
            }
            await refreshDynamicSensorKeys()
        }
    }

    /// Pushes all enabled condition keys from profile condition trees AND custom
    /// notification rules to dynamic sensors, then forces an immediate evaluation.
    func refreshDynamicSensorKeys() async {
        do {
            let profiles = try await profileStore.list()
            let legacyRules = try await ruleStore.list()

            var keysBySensor: [String: Set<String>] = [:]
            for profile in profiles {
                if let tree = profile.conditionTree {
                    for cond in tree.allLeaves(enabledOnly: true) {
                        keysBySensor[cond.sensorID, default: []].insert(cond.readingKey)
                    }
                }
            }
            for rule in legacyRules where rule.enabled {
                keysBySensor[rule.sensorID, default: []].insert(rule.readingKey)
            }
            for nRule in AlertSettings.shared.customRules where nRule.enabled {
                for cond in nRule.when.allLeaves(enabledOnly: true) {
                    keysBySensor[cond.sensorID, default: []].insert(cond.readingKey)
                }
            }

            let dynamicIDs = await sensorCoordinator.dynamicSensorIDs()
            for id in dynamicIDs {
                let keys = Array(keysBySensor[id] ?? [])
                await sensorCoordinator.setMonitoredKeys(keys, forSensor: id)
            }
        } catch {
            logError("refreshDynamicSensorKeys error: \(error)", EnclaveLogger.rules)
        }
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
