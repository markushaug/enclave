import SwiftUI
import AppKit
import EnclaveSDK
import PersistenceSensor

/// Unified Notifications & Watchdogs hub:
///   1. Watchdogs — built-in detectors with live hardware/network telemetry badges,
///      customizable banner templates, Test buttons, and a Recent Alerts feed.
///   2. Custom Alerts — arbitrary boolean (`AND` / `OR` / `NOT`) sensor rules that
///      post custom `{{variable}}` notifications.
///   3. YAML — live code editor for `~/.config/enclave/notifications.yaml`.
struct NotificationsView: View {

    @ObservedObject var store: EnclaveStore

    private enum Pane: Int {
        case watchdogs    = 0
        case customAlerts = 1
        case yaml         = 2
    }

    @State private var activePane: Pane = .watchdogs

    @AppStorage(AlertSettings.keyNotificationsEnabled)        private var masterEnabled      = true
    @AppStorage(AlertSettings.keyNotificationSoundEnabled)    private var soundEnabled       = true
    @AppStorage(AlertSettings.keyNotifyOnCameraActive)        private var notifyCamera       = true
    @AppStorage(AlertSettings.keyNotifyOnMicrophoneActive)    private var notifyMic          = true
    @AppStorage(AlertSettings.keyNotifyOnPersistenceAnomaly)  private var notifyPersistence  = true
    @AppStorage(AlertSettings.keyNotifyOnRemoteSession)       private var notifyRemote       = true
    @AppStorage(AlertSettings.keyNotifyOnProxyChange)         private var notifyProxy        = true
    @AppStorage(AlertSettings.keyNotifyOnTrustChange)         private var notifyTrust        = true
    @AppStorage(AlertSettings.keyNotifyOnProfileChange) private var notifyProfiles = true
    @AppStorage(AlertSettings.keyNotifyOnInactive)      private var notifyIdle     = false
    @AppStorage(AlertSettings.keyIdleThresholdSeconds)  private var idleThreshold  = 300
    @AppStorage(AlertSettings.keyNotifyOnLidClosed)     private var notifyLid      = false
    @AppStorage(AlertSettings.keyNotifyOnScreenLocked)  private var notifyLock     = false
    @AppStorage(AlertSettings.keyArpWatchEnabled)       private var arpWatchOn     = false
    @AppStorage(AlertSettings.keyNotifyOnArpAnomaly)    private var notifyArp      = true
    @AppStorage(AlertSettings.keyShowFloatingHUD)       private var showHUD        = true

    @State private var templates: WatchdogTemplates = AlertSettings.shared.templates
    @State private var baselineCount: Int = AlertSettings.shared.arpBaselineCount
    @State private var expandedTemplateKey: String?
    @State private var permissionSnapshot = NotificationPermissionSnapshot(authorizationStatus: .notDetermined, alertStyle: .banner)

    // Custom Alert Editor Sheet State
    @State private var editingRule: NotificationRule?
    @State private var showingNewRuleSheet = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()

            switch activePane {
            case .watchdogs:
                watchdogsScroll
            case .customAlerts:
                customAlertsPane
            case .yaml:
                YAMLCodeEditorView(
                    title: "Notifications",
                    fileURL: store.notificationsFileURL,
                    canonicalYAML: store.notificationsYAML(),
                    validate: { text in
                        do {
                            _ = try ConfigCodeCodec.decodeNotifications(text)
                            return nil
                        } catch {
                            return error.localizedDescription
                        }
                    },
                    onApply: { text in
                        try await store.applyNotificationsYAML(text)
                        templates = AlertSettings.shared.templates
                    }
                )
            }
        }
        .onAppear {
            templates = AlertSettings.shared.templates
            baselineCount = AlertSettings.shared.arpBaselineCount
            Task { permissionSnapshot = await Notifier.currentPermission() }
        }
        .onChange(of: masterEnabled)  { _, on in
            if !on { EnclaveBannerHUD.shared.dismiss() }
            store.syncNotificationsToYAML()
        }
        .onChange(of: soundEnabled)       { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyCamera)       { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyMic)          { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyPersistence)  { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyRemote)       { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyProxy)        { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: showHUD)            { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyTrust)    { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyProfiles) { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyIdle)     { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: idleThreshold)  { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyLid)      { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyLock)     { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: arpWatchOn)     { _, _ in store.syncNotificationsToYAML() }
        .onChange(of: notifyArp)      { _, _ in store.syncNotificationsToYAML() }
        .sheet(isPresented: $showingNewRuleSheet) {
            CustomNotificationRuleSheet(store: store, existing: nil) { saved in
                store.saveCustomNotificationRule(saved)
            }
        }
        .sheet(item: $editingRule) { rule in
            CustomNotificationRuleSheet(store: store, existing: rule) { saved in
                store.saveCustomNotificationRule(saved)
            }
        }
    }

    // MARK: - Top Header Bar

    private var topBar: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("Notifications")
                        .font(.title2.weight(.semibold))
                    if !masterEnabled {
                        Text("Muted")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.18)))
                            .foregroundStyle(.orange)
                    }
                }
                Text("Live environment watchdogs, custom boolean alert rules, and notifications.yaml.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("All Alerts", isOn: $masterEnabled)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.callout.weight(.medium))
                .fixedSize()
                .help("Master switch to turn all Enclave notifications on or off")

            Picker("", selection: $activePane) {
                Text("Watchdogs").tag(Pane.watchdogs)
                Text("Custom (\(store.customNotificationRules.count))").tag(Pane.customAlerts)
                Text("YAML").tag(Pane.yaml)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(16)
    }

    // MARK: - Pane 1: Built-in Watchdogs (with Live Telemetry Proof)

    private var watchdogsScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                deliveryStatusCard
                Group {
                    hardwareWatchdogsCard
                    endpointSecurityCard
                    arpWatchCard
                }
                .opacity(masterEnabled ? 1.0 : 0.55)
                recentFeedCard
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var deliveryStatusCard: some View {
        let ok = permissionSnapshot.isAuthorizedWithVisibleAlert
        return NotifCard(
            title: "Banner Delivery",
            symbol: "bell.badge",
            trailing: {
                Button("Send Test Alert") {
                    Notifier.send(
                        title: NotificationTemplateEngine.render("🛡️ Enclave Notification Test", snapshots: store.snapshots, trust: store.effectiveTrust),
                        body: NotificationTemplateEngine.render("Active on {{ssid}} · Posture: {{trust}}", snapshots: store.snapshots, trust: store.effectiveTrust),
                        source: "Manual Test",
                        bypassMasterMute: true
                    )
                    Task {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        permissionSnapshot = await Notifier.currentPermission()
                    }
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }
        ) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ok ? .green : .orange)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("macOS Notification Center: \(permissionSnapshot.statusLabel)")
                            .font(.callout.weight(.medium))
                        Text("Note: macOS Focus / Do Not Disturb silences standard Notification Center banners.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if permissionSnapshot.authorizationStatus == .notDetermined {
                        Button("Allow Notifications…") {
                            Task {
                                _ = await Notifier.requestAuthorizationInteractively()
                                permissionSnapshot = await Notifier.currentPermission()
                            }
                        }
                        .controlSize(.small)
                    } else {
                        Button("System Settings…") {
                            Notifier.openSystemNotificationSettings()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().padding(.leading, 48)

                HStack(spacing: 12) {
                    Image(systemName: "macwindow.on.rectangle")
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Floating on-screen Enclave HUD banner")
                            .font(.callout.weight(.medium))
                        Text("Shows a crisp top-right alert card that stays visible even when Focus / Do Not Disturb is active.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $showHUD)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().padding(.leading, 48)

                HStack(spacing: 12) {
                    Image(systemName: soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .foregroundStyle(soundEnabled ? Color.accentColor : Color.secondary)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Alert sound")
                            .font(.callout.weight(.medium))
                        Text("Play a subtle chime when notifications appear. Turn off for silent visual banners.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $soundEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private var hardwareWatchdogsCard: some View {
        NotifCard(title: "Live Watchdogs", symbol: "dot.radiowaves.left.and.right") {
            VStack(spacing: 0) {
                // 1. Camera
                let camStatus = liveCameraTelemetry
                watchdogRow(
                    id: "camera",
                    icon: "video.fill",
                    title: "Camera activation",
                    subtitle: "Detects video capture via CoreMediaIO metadata — no camera permission required.",
                    liveBadge: camStatus.text,
                    liveHot: camStatus.isActive,
                    isOn: $notifyCamera,
                    onTest: {
                        Notifier.send(
                            title: NotificationTemplateEngine.render(templates.cameraActiveTitle, snapshots: store.snapshots, trust: store.effectiveTrust),
                            body: NotificationTemplateEngine.render(templates.cameraActiveBody, snapshots: store.snapshots, trust: store.effectiveTrust),
                            source: "Test · Camera",
                            bypassMasterMute: true
                        )
                    }
                ) {
                    templateEditor(
                        titleBinding: $templates.cameraActiveTitle,
                        bodyBinding: $templates.cameraActiveBody,
                        hint: "Variables: {{camera}}, {{ssid}}, {{place}}, {{trust}}"
                    )
                }

                Divider().padding(.leading, 48)

                // 2. Microphone
                let micStatus = liveMicrophoneTelemetry
                watchdogRow(
                    id: "microphone",
                    icon: "mic.fill",
                    title: "Microphone activation",
                    subtitle: "Detects audio input capture via CoreAudio HAL metadata — no microphone permission required.",
                    liveBadge: micStatus.text,
                    liveHot: micStatus.isActive,
                    isOn: $notifyMic,
                    onTest: {
                        Notifier.send(
                            title: NotificationTemplateEngine.render(templates.microphoneActiveTitle, snapshots: store.snapshots, trust: store.effectiveTrust),
                            body: NotificationTemplateEngine.render(templates.microphoneActiveBody, snapshots: store.snapshots, trust: store.effectiveTrust),
                            source: "Test · Microphone",
                            bypassMasterMute: true
                        )
                    }
                ) {
                    templateEditor(
                        titleBinding: $templates.microphoneActiveTitle,
                        bodyBinding: $templates.microphoneActiveBody,
                        hint: "Variables: {{microphone}}, {{ssid}}, {{place}}, {{trust}}"
                    )
                }

                Divider().padding(.leading, 48)

                // 2. Trust posture transitions
                let isTrusted = store.effectiveTrust == .trusted
                watchdogRow(
                    id: "trust",
                    icon: "lock.shield.fill",
                    title: "Trust posture transitions",
                    subtitle: "Alerts when effective environment trust flips between Trusted and Untrusted.",
                    liveBadge: "Now: \(store.effectiveTrust.displayName)",
                    liveHot: false,
                    livePositive: isTrusted,
                    isOn: $notifyTrust,
                    onTest: {
                        store.sendTestAlert(
                            title: isTrusted ? templates.trustedTitle : templates.untrustedTitle,
                            body: isTrusted ? templates.trustedBody : templates.untrustedBody,
                            source: "Test · Trust"
                        )
                    }
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("When becoming Trusted").font(.caption.weight(.semibold))
                        TextField("Trusted title", text: $templates.trustedTitle)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: templates.trustedTitle) { _, _ in saveTemplates() }
                        TextField("Trusted message", text: $templates.trustedBody)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: templates.trustedBody) { _, _ in saveTemplates() }

                        Text("When becoming Untrusted").font(.caption.weight(.semibold)).padding(.top, 4)
                        TextField("Untrusted title", text: $templates.untrustedTitle)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: templates.untrustedTitle) { _, _ in saveTemplates() }
                        TextField("Untrusted message", text: $templates.untrustedBody)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: templates.untrustedBody) { _, _ in saveTemplates() }
                    }
                }

                Divider().padding(.leading, 48)

                // 3. Profile transitions
                watchdogRow(
                    id: "profiles",
                    icon: "square.stack.3d.up.fill",
                    title: "Profile activation & deactivation",
                    subtitle: "Banner whenever a profile activates or deactivates. Add a 'Send Notification' action on a profile for custom per-profile messages.",
                    liveBadge: "\(store.activeProfiles.count) active",
                    liveHot: false,
                    livePositive: !store.activeProfiles.isEmpty,
                    isOn: $notifyProfiles,
                    onTest: nil
                )

                Divider().padding(.leading, 48)

                // 4. Inactivity
                let idleInfo = liveIdleTelemetry
                VStack(spacing: 0) {
                    watchdogRow(
                        id: "idle",
                        icon: "moon.zzz.fill",
                        title: "Inactivity threshold",
                        subtitle: "Alerts after no keyboard or pointer input for the configured duration.",
                        liveBadge: idleInfo.text,
                        liveHot: idleInfo.isInactive,
                        isOn: $notifyIdle,
                        onTest: {
                            store.sendTestAlert(
                                title: templates.inactiveTitle,
                                body: templates.inactiveBody,
                                source: "Test · Idle"
                            )
                        }
                    ) {
                        templateEditor(
                            titleBinding: $templates.inactiveTitle,
                            bodyBinding: $templates.inactiveBody,
                            hint: "Variables: {{idleMinutes}}, {{idleSeconds}}, {{place}}, {{trust}}"
                        )
                    }

                    if notifyIdle {
                        HStack(spacing: 12) {
                            Spacer().frame(width: 36)
                            Text("Trigger after")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Stepper(
                                value: Binding(
                                    get: { max(1, idleThreshold / 60) },
                                    set: { idleThreshold = max(60, $0 * 60) }
                                ),
                                in: 1...240,
                                step: 1
                            ) {
                                Text("\(max(1, idleThreshold / 60)) min")
                                    .font(.callout.monospacedDigit())
                                    .frame(width: 58, alignment: .trailing)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                    }
                }

                Divider().padding(.leading, 48)

                // 5. Lid & Screen Lock
                let lidClosed = liveBool("laptoplid", "lidClosed")
                let lidLoaded = store.snapshot(for: "com.mhds.enclave.sensors.laptoplid") != nil
                watchdogRow(
                    id: "lid",
                    icon: "laptopcomputer",
                    title: "Laptop lid state",
                    subtitle: "Alerts when the MacBook lid closes or opens.",
                    liveBadge: lidLoaded ? (lidClosed == true ? "Lid Closed" : "Lid Open") : "Desktop Mac",
                    liveHot: lidClosed == true,
                    isOn: $notifyLid,
                    onTest: nil
                )

                Divider().padding(.leading, 48)

                let screenLocked = liveBool("screenlock", "locked") ?? false
                watchdogRow(
                    id: "lock",
                    icon: "lock.display",
                    title: "Screen lock state",
                    subtitle: "Alerts when the macOS screen locks or unlocks.",
                    liveBadge: screenLocked ? "Locked" : "Unlocked",
                    liveHot: screenLocked,
                    isOn: $notifyLock,
                    onTest: nil
                )
            }
        }
    }

    // MARK: - Endpoint & Network Security Watchdogs

    private var endpointSecurityCard: some View {
        let pers = livePersistenceTelemetry
        let rem  = liveRemoteTelemetry
        let net  = liveNetworkPostureTelemetry

        return NotifCard(title: "Endpoint & Network Posture", symbol: "shield.lefthalf.filled.badge.checkmark") {
            VStack(spacing: 0) {
                watchdogRow(
                    id: "persistence",
                    icon: "doc.badge.gearshape.fill",
                    title: "Persistence watch (LaunchAgents / Daemons / SSH keys)",
                    subtitle: pers.subtitle,
                    liveBadge: pers.badge,
                    liveHot: pers.anomaly,
                    isOn: $notifyPersistence,
                    onTest: nil
                )
                if pers.anomaly {
                    HStack {
                        Spacer().frame(width: 36)
                        Text("Installed new software intentionally?")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Accept Current as Baseline") {
                            PersistenceSensor.acceptCurrentAsBaseline()
                            Task { await store.backend.sensorCoordinator.refreshAllSensors() }
                        }
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                }

                Divider().padding(.leading, 48)

                watchdogRow(
                    id: "remoteSession",
                    icon: "terminal.fill",
                    title: "Incoming SSH & remote sessions",
                    subtitle: "Alerts immediately if a remote SSH login or non-console session attaches to this Mac.",
                    liveBadge: rem.badge,
                    liveHot: rem.active,
                    isOn: $notifyRemote,
                    onTest: nil
                )

                Divider().padding(.leading, 48)

                watchdogRow(
                    id: "systemProxy",
                    icon: "globe.badge.chevron.backward",
                    title: "System proxy interception & VPN posture",
                    subtitle: "Alerts if an HTTP, HTTPS, SOCKS, or PAC traffic proxy is enabled. VPN state (\(net.vpnText)) is also available in profile rules (`networkposture.vpnActive`).",
                    liveBadge: net.badge,
                    liveHot: net.proxyActive,
                    isOn: $notifyProxy,
                    onTest: nil
                )
            }
        }
    }

    // MARK: - ARP Spoof Watch Card

    private var arpWatchCard: some View {
        let arp = liveArpTelemetry
        return NotifCard(title: "ARP Gateway MAC Integrity", symbol: "network.badge.shield.half.filled") {
            VStack(spacing: 0) {
                watchdogRow(
                    id: "arpMonitor",
                    icon: "antenna.radiowaves.left.and.right",
                    title: "Monitor default gateway MAC",
                    subtitle: "Polls the ARP cache every 15s and baselines gateway MAC addresses per (Wi-Fi SSID, coarse location).",
                    liveBadge: arp.badge,
                    liveHot: arp.anomaly,
                    livePositive: arpWatchOn && !arp.anomaly,
                    isOn: $arpWatchOn,
                    onTest: nil
                )

                if arpWatchOn {
                    Divider().padding(.leading, 48)
                    watchdogRow(
                        id: "arpAlert",
                        icon: "exclamationmark.shield.fill",
                        title: "Notify on unexpected gateway MAC change",
                        subtitle: arp.detail,
                        liveBadge: "\(baselineCount) saved",
                        liveHot: arp.anomaly,
                        isOn: $notifyArp,
                        onTest: {
                            store.sendTestAlert(
                                title: templates.arpAnomalyTitle,
                                body: templates.arpAnomalyBody,
                                source: "Test · ARP"
                            )
                        }
                    ) {
                        templateEditor(
                            titleBinding: $templates.arpAnomalyTitle,
                            bodyBinding: $templates.arpAnomalyBody,
                            hint: "Variables: {{ssid}}, {{gatewayIP}}, {{gatewayMAC}}, {{reason}}"
                        )
                    }
                }

                if arpWatchOn || baselineCount > 0 {
                    Divider().padding(.leading, 48)
                    HStack {
                        Spacer().frame(width: 36)
                        Text("\(baselineCount) known Wi-Fi gateway baseline\(baselineCount == 1 ? "" : "s")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Reset Known Gateways") {
                            AlertSettings.shared.resetArpBaselines()
                            baselineCount = 0
                            Task { await store.refreshSnapshots() }
                        }
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    // MARK: - Recent Alerts Feed

    private var recentFeedCard: some View {
        NotifCard(
            title: "Recent Activity",
            symbol: "clock.arrow.circlepath",
            trailing: {
                if !store.recentAlerts.isEmpty {
                    Button("Clear") {
                        store.clearRecentAlerts()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        ) {
            if store.recentAlerts.isEmpty {
                Text("No notifications sent during this session yet. Click 'Test' on any watchdog above to verify banner delivery.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.recentAlerts.prefix(8).enumerated()), id: \.element.id) { idx, ev in
                        if idx > 0 { Divider().padding(.leading, 14) }
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(ev.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .frame(width: 66, alignment: .leading)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ev.title)
                                    .font(.callout.weight(.medium))
                                if !ev.body.isEmpty {
                                    Text(ev.body)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Text(ev.source)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                    }
                }
            }
        }
    }

    // MARK: - Pane 2: Custom Boolean Alert Rules

    private var customAlertsPane: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Trigger custom notifications from any AND / OR / NOT combination of sensor conditions.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("Camera Active Warning") {
                        createPreset(.cameraUntrusted)
                    }
                    Button("Microphone Active Warning") {
                        createPreset(.microphoneActive)
                    }
                    Button("Gateway MAC / ARP Anomaly") {
                        createPreset(.arpAnomaly)
                    }
                    Button("USB Device Connected While Screen Locked") {
                        createPreset(.usbWhileLocked)
                    }
                    Button("Undocked from External Display") {
                        createPreset(.undocked)
                    }
                } label: {
                    Label("Presets", systemImage: "sparkles")
                }
                .fixedSize()

                Button {
                    showingNewRuleSheet = true
                } label: {
                    Label("New Custom Alert", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(14)

            Divider()

            if store.customNotificationRules.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "bell.badge.waveform")
                        .font(.system(size: 38))
                        .foregroundStyle(Color.accentColor.opacity(0.75))
                    Text("No custom alert rules yet")
                        .font(.title3.weight(.semibold))
                    Text("Create boolean notification rules — for example, alert with a custom message when your camera activates, ARP gateway changes, or a USB drive connects while locked.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                    HStack(spacing: 10) {
                        Button {
                            showingNewRuleSheet = true
                        } label: {
                            Label("New Custom Alert", systemImage: "plus.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)

                        Menu("Add from Preset…") {
                            Button("Camera Active Warning") { createPreset(.cameraUntrusted) }
                            Button("Microphone Active Warning") { createPreset(.microphoneActive) }
                            Button("Gateway MAC / ARP Anomaly") { createPreset(.arpAnomaly) }
                            Button("USB Connected While Screen Locked") { createPreset(.usbWhileLocked) }
                            Button("Undocked from External Display") { createPreset(.undocked) }
                        }
                        .fixedSize()
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.customNotificationRules) { rule in
                        customRuleRow(rule)
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private func customRuleRow(_ rule: NotificationRule) -> some View {
        let isFiring = store.ruleMatches[rule.id] ?? false
        let condCount = rule.when.allLeaves().count

        return HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { rule.enabled },
                set: { store.setCustomNotificationRuleEnabled(rule, enabled: $0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(rule.name)
                        .font(.body.weight(.semibold))

                    HStack(spacing: 4) {
                        Circle()
                            .fill(isFiring ? Color.orange : Color.green)
                            .frame(width: 6, height: 6)
                        Text(isFiring ? "Condition True" : "Armed")
                    }
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill((isFiring ? Color.orange : Color.secondary).opacity(0.14)))
                    .foregroundStyle(isFiring ? .orange : .secondary)
                }

                Text("“\(rule.title)”\(rule.body.isEmpty ? "" : " — \(rule.body)")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text("\(rule.when.combinator.shortTitle) · \(condCount) condition\(condCount == 1 ? "" : "s")")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Button("Test") {
                store.sendTestAlert(title: rule.title, body: rule.body, source: rule.name)
            }
            .controlSize(.small)

            Button {
                editingRule = rule
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .help("Edit alert rule")

            Button(role: .destructive) {
                store.deleteCustomNotificationRule(rule)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Delete alert rule")
        }
        .padding(.vertical, 6)
    }

    // MARK: - Presets

    private enum AlertPreset {
        case cameraUntrusted
        case microphoneActive
        case arpAnomaly
        case usbWhileLocked
        case undocked
    }

    private func createPreset(_ preset: AlertPreset) {
        let rule: NotificationRule
        switch preset {
        case .cameraUntrusted:
            rule = NotificationRule(
                name: "Camera Active Warning",
                when: ConditionGroup(combinator: .all, children: [
                    .leaf(RuleCondition(
                        sensorID: "com.mhds.enclave.sensors.camera",
                        readingKey: "active",
                        operatorID: "equals",
                        comparand: .boolean(true)
                    ))
                ]),
                title: "🚨 Camera Capturing Video",
                body: "{{camera}} is active on {{ssid}} (posture: {{trust}})."
            )
        case .microphoneActive:
            rule = NotificationRule(
                name: "Microphone Active Warning",
                when: ConditionGroup(combinator: .all, children: [
                    .leaf(RuleCondition(
                        sensorID: "com.mhds.enclave.sensors.microphone",
                        readingKey: "active",
                        operatorID: "equals",
                        comparand: .boolean(true)
                    ))
                ]),
                title: "🎙️ Microphone Capturing Audio",
                body: "{{microphone}} is active on {{ssid}} (posture: {{trust}})."
            )
        case .arpAnomaly:
            arpWatchOn = true
            rule = NotificationRule(
                name: "ARP Gateway MAC Changed",
                when: ConditionGroup(combinator: .all, children: [
                    .leaf(RuleCondition(
                        sensorID: "com.mhds.enclave.sensors.arpwatch",
                        readingKey: "anomaly",
                        operatorID: "equals",
                        comparand: .boolean(true)
                    ))
                ]),
                title: "🛰️ Suspicious Gateway MAC on {{ssid}}",
                body: "Gateway {{gatewayIP}} changed MAC to {{gatewayMAC}}."
            )
        case .usbWhileLocked:
            rule = NotificationRule(
                name: "USB Activity While Screen Locked",
                when: ConditionGroup(combinator: .all, children: [
                    .leaf(RuleCondition(
                        sensorID: "com.mhds.enclave.sensors.screenlock",
                        readingKey: "locked",
                        operatorID: "equals",
                        comparand: .boolean(true)
                    )),
                    .leaf(RuleCondition(
                        sensorID: "com.mhds.enclave.sensors.usb",
                        readingKey: "devices",
                        operatorID: "notEquals",
                        comparand: .strings([])
                    )),
                ]),
                title: "🔌 USB Device Present While Locked",
                body: "USB peripherals detected while screen was locked."
            )
        case .undocked:
            rule = NotificationRule(
                name: "Undocked from External Monitor",
                when: ConditionGroup(combinator: .all, children: [
                    .leaf(RuleCondition(
                        sensorID: "com.mhds.enclave.sensors.monitor",
                        readingKey: "externalCount",
                        operatorID: "equals",
                        comparand: .number(0)
                    ))
                ]),
                title: "🖥️ Running on Built-in Display",
                body: "External monitors disconnected."
            )
        }
        store.saveCustomNotificationRule(rule)
    }

    // MARK: - Live Sensor Telemetry Helpers

    private var liveCameraTelemetry: (isActive: Bool, text: String) {
        guard let snap = store.snapshot(for: "com.mhds.enclave.sensors.camera") else {
            return (false, "Starting…")
        }
        let active = liveBool("camera", "active") ?? false
        if active {
            let devs = snap.readings.first { $0.key == "activeDevices" }?.value.description ?? "Camera"
            return (true, "Active: \(devs)")
        }
        let count = Int(liveNumber("camera", "deviceCount") ?? 0)
        return (false, "Idle · \(count) camera\(count == 1 ? "" : "s")")
    }

    private var liveMicrophoneTelemetry: (isActive: Bool, text: String) {
        guard let snap = store.snapshot(for: "com.mhds.enclave.sensors.microphone") else {
            return (false, "Starting…")
        }
        let active = liveBool("microphone", "active") ?? false
        if active {
            let devs = snap.readings.first { $0.key == "activeDevices" }?.value.description ?? "Microphone"
            return (true, "Active: \(devs)")
        }
        let count = Int(liveNumber("microphone", "deviceCount") ?? 0)
        return (false, "Idle · \(count) mic\(count == 1 ? "" : "s")")
    }

    private var livePersistenceTelemetry: (anomaly: Bool, badge: String, subtitle: String) {
        let anomaly = liveBool("persistence", "anomaly") ?? false
        let total = Int(liveNumber("persistence", "totalItems") ?? 0)
        let newItems = liveString("persistence", "newItems")
        if anomaly {
            return (true, "New item detected", "Unexpected addition: \(newItems)")
        }
        return (false, "\(total) items baselined", "Event-driven kqueue watch on ~/Library/LaunchAgents, /Library/LaunchAgents, /Library/LaunchDaemons, and ~/.ssh/authorized_keys.")
    }

    private var liveRemoteTelemetry: (active: Bool, badge: String) {
        let active = liveBool("remotesession", "active") ?? false
        if active {
            let ssh = liveString("remotesession", "sshSessions")
            return (true, ssh.isEmpty ? "Remote session active" : "SSH: \(ssh)")
        }
        return (false, "No remote logins")
    }

    private var liveNetworkPostureTelemetry: (proxyActive: Bool, badge: String, vpnText: String) {
        let proxyOn = liveBool("networkposture", "proxyActive") ?? false
        let proxyDesc = liveString("networkposture", "proxySummary")
        let vpnOn = liveBool("networkposture", "vpnActive") ?? false
        let vpnIfaces = liveString("networkposture", "vpnInterfaces")
        let vpnLabel = vpnOn ? "VPN up (\(vpnIfaces))" : "VPN off"
        let badge = proxyOn ? "Proxy: \(proxyDesc)" : "No proxy · \(vpnLabel)"
        return (proxyOn, badge, vpnLabel)
    }

    private var liveIdleTelemetry: (isInactive: Bool, text: String) {
        let secs = Int(liveNumber("idle", "idleSeconds") ?? 0)
        let inactive = liveBool("idle", "inactive") ?? false
        if secs >= 60 {
            return (inactive, "Idle \(secs / 60)m \(secs % 60)s")
        }
        return (inactive, "Active (idle \(secs)s)")
    }

    private var liveArpTelemetry: (anomaly: Bool, badge: String, detail: String) {
        guard arpWatchOn else {
            return (false, "Off", "Enable ARP monitoring above to verify gateway MAC stability.")
        }
        let anomaly = liveBool("arpwatch", "anomaly") ?? false
        let gwIP  = liveString("arpwatch", "gatewayIP")
        let gwMAC = liveString("arpwatch", "gatewayMAC")
        let ssid  = liveString("arpwatch", "ssid")
        if anomaly {
            return (true, "MAC Changed!", "SSID \(ssid.isEmpty ? "—" : ssid) · Gateway \(gwIP) → \(gwMAC)")
        }
        if !gwMAC.isEmpty {
            return (false, "Nominal · \(gwMAC)", "SSID: \(ssid.isEmpty ? "—" : ssid) · Gateway: \(gwIP) (\(gwMAC))")
        }
        return (false, "Warming up…", "Waiting for Wi-Fi association and location fix.")
    }

    private func liveBool(_ suffix: String, _ key: String) -> Bool? {
        guard let v = store.liveReadingValue(sensorID: "com.mhds.enclave.sensors.\(suffix)", readingKey: key),
              case .boolean(let b) = v else { return nil }
        return b
    }

    private func liveNumber(_ suffix: String, _ key: String) -> Double? {
        guard let v = store.liveReadingValue(sensorID: "com.mhds.enclave.sensors.\(suffix)", readingKey: key),
              case .number(let n) = v else { return nil }
        return n
    }

    private func liveString(_ suffix: String, _ key: String) -> String {
        store.liveReadingValue(sensorID: "com.mhds.enclave.sensors.\(suffix)", readingKey: key)?.description ?? ""
    }

    private func saveTemplates() {
        AlertSettings.shared.templates = templates
        baselineCount = AlertSettings.shared.arpBaselineCount
        store.syncNotificationsToYAML()
    }

    // MARK: - Watchdog Row Builder

    @ViewBuilder
    private func watchdogRow<Editor: View>(
        id: String,
        icon: String,
        title: String,
        subtitle: String,
        liveBadge: String,
        liveHot: Bool,
        livePositive: Bool = true,
        isOn: Binding<Bool>,
        onTest: (() -> Void)?,
        @ViewBuilder customEditor: () -> Editor = { EmptyView() }
    ) -> some View {
        let isExpanded = expandedTemplateKey == id
        let hasEditor = Editor.self != EmptyView.self

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.body.weight(.medium))
                    .foregroundStyle(liveHot ? Color.red : Color.accentColor)
                    .frame(width: 24, alignment: .center)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title).font(.body.weight(.medium))

                        // Live hardware/sensor telemetry pill
                        HStack(spacing: 4) {
                            Circle()
                                .fill(liveHot ? Color.red : (livePositive ? Color.green : Color.secondary.opacity(0.5)))
                                .frame(width: 6, height: 6)
                            Text(liveBadge)
                                .lineLimit(1)
                        }
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill((liveHot ? Color.red : Color.secondary).opacity(0.12))
                        )
                        .foregroundStyle(liveHot ? .red : .secondary)
                    }

                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 10)

                if hasEditor {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            expandedTemplateKey = isExpanded ? nil : id
                        }
                    } label: {
                        Image(systemName: "text.bubble")
                            .foregroundStyle(isExpanded ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Customize notification message")
                }

                if let onTest {
                    Button("Test", action: onTest)
                        .controlSize(.mini)
                        .help("Send a test notification with current live values")
                }

                Toggle("", isOn: isOn)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 14)

            if hasEditor && isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    customEditor()
                }
                .padding(.leading, 50)
                .padding(.trailing, 14)
                .padding(.bottom, 12)
            }
        }
    }

    private func templateEditor(
        titleBinding: Binding<String>,
        bodyBinding: Binding<String>,
        hint: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Title") {
                TextField("Banner title", text: titleBinding)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: titleBinding.wrappedValue) { _, _ in saveTemplates() }
            }
            .font(.caption)

            LabeledContent("Body") {
                TextField("Banner message", text: bodyBinding)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: bodyBinding.wrappedValue) { _, _ in saveTemplates() }
            }
            .font(.caption)

            Text(hint)
                .font(.caption2.monospaced())
                .foregroundStyle(.tertiary)
        }
    }
}

// MARK: - Custom Notification Rule Editor Sheet

private struct CustomNotificationRuleSheet: View {
    @ObservedObject var store: EnclaveStore
    let existing: NotificationRule?
    let onSave: (NotificationRule) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var title: String
    @State private var bodyText: String
    @State private var notifyOnClear: Bool
    @State private var whenGroup: ConditionGroup

    init(store: EnclaveStore, existing: NotificationRule?, onSave: @escaping (NotificationRule) -> Void) {
        self.store = store
        self.existing = existing
        self.onSave = onSave

        _name          = State(initialValue: existing?.name ?? "")
        _title         = State(initialValue: existing?.title ?? "")
        _bodyText      = State(initialValue: existing?.body ?? "")
        _notifyOnClear = State(initialValue: existing?.notifyOnClear ?? false)
        _whenGroup     = State(initialValue: existing?.when ?? ConditionGroup(combinator: .all, children: []))
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !title.trimmingCharacters(in: .whitespaces).isEmpty
            && !whenGroup.children.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(existing == nil ? "New Custom Alert" : "Edit Custom Alert")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button("Test Banner") {
                    store.sendTestAlert(
                        title: title.isEmpty ? "Test Alert" : title,
                        body: bodyText,
                        source: name.isEmpty ? "Custom Alert" : name
                    )
                }
                .controlSize(.small)
            }
            .padding(16)

            Divider()

            Form {
                Section("Notification Message") {
                    TextField("Rule Name (e.g. Camera Warning)", text: $name)
                        .textFieldStyle(.roundedBorder)
                    TextField("Notification Title (e.g. 🚨 Camera Active)", text: $title)
                        .textFieldStyle(.roundedBorder)
                    TextField("Message Body (supports {{ssid}}, {{place}}, {{trust}}, {{camera}}, {{gatewayMAC}})", text: $bodyText)
                        .textFieldStyle(.roundedBorder)
                    Toggle("Also notify when condition clears", isOn: $notifyOnClear)
                }
            }
            .formStyle(.grouped)
            .frame(height: 205)

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("Trigger Conditions")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                BooleanConditionsEditorView(
                    rootGroup: whenGroup,
                    store: store
                ) { updated in
                    whenGroup = updated
                }
            }

            Divider()

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(existing == nil ? "Create Alert" : "Save") {
                    let rule = NotificationRule(
                        id: existing?.id ?? UUID(),
                        name: name.trimmingCharacters(in: .whitespaces),
                        enabled: existing?.enabled ?? true,
                        when: whenGroup,
                        title: title.trimmingCharacters(in: .whitespaces),
                        body: bodyText.trimmingCharacters(in: .whitespaces),
                        notifyOnClear: notifyOnClear,
                        cooldownSeconds: existing?.cooldownSeconds ?? 5
                    )
                    onSave(rule)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
            }
            .padding(14)
        }
        .frame(width: 620, height: 560)
    }
}

// MARK: - Card

private struct NotifCard<Trailing: View, Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    init(
        title: String,
        symbol: String,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.symbol = symbol
        self.trailing = trailing
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(.secondary)
                Text(title).font(.headline)
                Spacer()
                trailing()
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 6)
            content()
                .padding(.bottom, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.06))
        )
    }
}
