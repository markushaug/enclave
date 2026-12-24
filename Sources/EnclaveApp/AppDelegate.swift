import AppKit
import Combine
import UserNotifications
import EnclaveSDK

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {

    private var statusItem: NSStatusItem?
    private let backend = Backend()
    private var store: EnclaveStore!
    private var cancellables = Set<AnyCancellable>()

    private var runActionsMenuItem: NSMenuItem?
    private var statusMuteMenuItem: NSMenuItem?
    private var statusSoundMenuItem: NSMenuItem?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run as a full macOS app: visible in the Dock, App Switcher (⌘Tab),
        // and the top-left Menu Bar next to the Apple logo, plus status bar shield.
        NSApp.setActivationPolicy(.regular)

        setupMainMenu()
        setupStatusItem()
        backend.start()

        store = EnclaveStore(backend: backend)

        store.$activeProfiles
            .receive(on: DispatchQueue.main)
            .sink { [weak self] active in self?.rebuildProfileSection(active) }
            .store(in: &cancellables)

        store.$effectiveTrust
            .receive(on: DispatchQueue.main)
            .sink { [weak self] trust in
                self?.applyStatusIcon(trust: trust)
                self?.refreshMenuHeader()
            }
            .store(in: &cancellables)

        store.$profileActions
            .combineLatest(store.$profiles, store.$actionTypes)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildRunActionsMenu() }
            .store(in: &cancellables)

        Task { @MainActor in
            await store.setup()
            PreferencesWindowController.show(store: store)
            setupNotifications()
            UpdateChecker.shared.scheduleAutomaticCheckIfNeeded()
        }
        EnclavectlInstaller.installIfNeeded()
    }

    /// Reopen the Enclave window whenever the user clicks the Enclave icon in the Dock.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, let store {
            PreferencesWindowController.show(store: store)
        } else {
            PreferencesWindowController.bringToFrontIfOpen()
        }
        return true
    }

    /// Keep Enclave running in the Dock & status bar when the window is closed (`⌘W`).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Native macOS Menu Bar (next to )

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // 1. Enclave (Application) menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Enclave")
        appMenu.addItem(withTitle: "About Enclave", action: #selector(openAbout), keyEquivalent: "")
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdatesAction), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(openPreferences), keyEquivalent: ",")
        appMenu.addItem(withTitle: "Enable Notifications", action: #selector(toggleMasterNotifications(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Alert Sound", action: #selector(toggleAlertSound(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Reload YAML Configuration", action: #selector(reloadYAMLConfig), keyEquivalent: "R")
        appMenu.addItem(withTitle: "Open Configuration Folder", action: #selector(openConfigFolder), keyEquivalent: "")
        appMenu.addItem(.separator())

        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "Services")
        servicesItem.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(servicesItem)

        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Enclave", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Enclave", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 2. File menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New Profile…", action: #selector(newProfileAction), keyEquivalent: "n")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 3. Edit menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 4. View menu (⌘1…⌘7 section shortcuts)
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        for (idx, section) in PreferencesView.Section.allCases.enumerated() {
            let item = NSMenuItem(
                title: section.title,
                action: #selector(navigateToSectionMenuItem(_:)),
                keyEquivalent: "\(idx + 1)"
            )
            item.representedObject = section.rawValue
            item.target = self
            viewMenu.addItem(item)
        }
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 5. Window menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleMasterNotifications(_:)) {
            menuItem.state = AlertSettings.shared.notificationsEnabled ? .on : .off
        } else if menuItem.action == #selector(toggleAlertSound(_:)) {
            menuItem.state = AlertSettings.shared.notificationSoundEnabled ? .on : .off
        }
        return true
    }

    // MARK: - Notifications

    private func setupNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.removeAllPendingNotificationRequests()

        let backendRef = backend
        NotificationDeliveryBridge.shared.register { rawTitle, rawSub, rawBody, playSound, source, profile, trigger in
            Task {
                let snaps = await backendRef.sensorCoordinator.allSnapshots()
                let trust = EffectiveTrust.shared.trust
                let title = NotificationTemplateEngine.render(rawTitle, snapshots: snaps, trust: trust, profile: profile, trigger: trigger)
                let sub   = rawSub.map { NotificationTemplateEngine.render($0, snapshots: snaps, trust: trust, profile: profile, trigger: trigger) }
                let body  = rawBody.map { NotificationTemplateEngine.render($0, snapshots: snaps, trust: trust, profile: profile, trigger: trigger) }
                Notifier.send(title: title, subtitle: sub, body: body, playSound: playSound, source: source)
            }
        }

        Task { @MainActor in
            let granted = await Notifier.requestAuthorizationInteractively()
            if granted {
                Notifier.startup()
            }
        }
    }

    // MARK: - Status Item (Top-Right Menu Bar Shield)

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem?.button else { return }
        button.imagePosition = .imageLeft
        button.setAccessibilityLabel("Enclave")
        applyStatusIcon(trust: .untrusted)
        let menu = buildStatusMenu(active: [])
        menu.delegate = self
        statusItem?.menu = menu
    }

    private func applyStatusIcon(trust: TrustLevel) {
        guard let button = statusItem?.button else { return }
        let symbolName: String
        let color: NSColor
        switch trust {
        case .trusted:
            symbolName = "shield.fill"
            color = .systemGreen
        case .untrusted:
            symbolName = "shield"
            color = .labelColor
        }
        let config = NSImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
            .applying(.init(hierarchicalColor: color))
        guard let base = NSImage(systemSymbolName: symbolName,
                                  accessibilityDescription: "Enclave trust: \(trust.displayName)") else {
            button.image = NSImage(systemSymbolName: "shield", accessibilityDescription: "Enclave")
            return
        }
        button.image = base.withSymbolConfiguration(config)
    }

    private func effectiveTrust(_ active: [ActiveProfile]) -> TrustLevel {
        active.map(\.profile.trustLevel).max() ?? .untrusted
    }

    private func updateStatusIcon(_ active: [ActiveProfile]) {
        guard let button = statusItem?.button else { return }
        applyStatusIcon(trust: EffectiveTrust.shared.trust)
        button.title = ""
        _ = active
    }

    private func refreshMenuHeader() {
        guard let menu = statusItem?.menu, let header = menu.items.first else { return }
        let trust = EffectiveTrust.shared.trust
        header.title = headerTitle(trust: trust, active: store.activeProfiles)
        header.image = trustIcon(trust)
    }

    // MARK: - Status Menu construction

    private func buildStatusMenu(active: [ActiveProfile]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let trust = effectiveTrust(active)
        let headerItem = NSMenuItem(title: headerTitle(trust: trust, active: active), action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        headerItem.image = trustIcon(trust)
        menu.addItem(headerItem)

        menu.addItem(.separator())

        let openItem = NSMenuItem(
            title: "Open Enclave…",
            action: #selector(openPreferences),
            keyEquivalent: ","
        )
        openItem.target = self
        menu.addItem(openItem)

        let muteItem = NSMenuItem(
            title: "Enable Notifications",
            action: #selector(toggleMasterNotifications(_:)),
            keyEquivalent: ""
        )
        muteItem.target = self
        muteItem.state = AlertSettings.shared.notificationsEnabled ? .on : .off
        statusMuteMenuItem = muteItem
        menu.addItem(muteItem)

        let soundItem = NSMenuItem(
            title: "Alert Sound",
            action: #selector(toggleAlertSound(_:)),
            keyEquivalent: ""
        )
        soundItem.target = self
        soundItem.state = AlertSettings.shared.notificationSoundEnabled ? .on : .off
        statusSoundMenuItem = soundItem
        menu.addItem(soundItem)

        let runItem = NSMenuItem(title: "Run Action", action: nil, keyEquivalent: "")
        runItem.submenu = NSMenu(title: "Run Action")
        runActionsMenuItem = runItem
        menu.addItem(runItem)

        menu.addItem(.separator())

        let aboutItem = NSMenuItem(
            title: "About Enclave",
            action: #selector(openAbout),
            keyEquivalent: ""
        )
        aboutItem.target = self
        menu.addItem(aboutItem)

        let updateItem = NSMenuItem(
            title: "Check for Updates…",
            action: #selector(checkForUpdatesAction),
            keyEquivalent: ""
        )
        updateItem.target = self
        menu.addItem(updateItem)

        menu.addItem(
            NSMenuItem(title: "Quit Enclave",
                       action: #selector(NSApplication.terminate(_:)),
                       keyEquivalent: "q")
        )
        return menu
    }

    private func headerTitle(trust: TrustLevel, active: [ActiveProfile]) -> String {
        if active.isEmpty {
            return "No active environment"
        }
        let hasPin = active.contains(where: \.isPinned)
        return hasPin ? "\(trust.displayName) environment · Pinned" : "\(trust.displayName) environment"
    }

    private func trustIcon(_ trust: TrustLevel) -> NSImage? {
        let color: NSColor = {
            switch trust {
            case .trusted:   return .systemGreen
            case .untrusted: return .secondaryLabelColor
            }
        }()
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            .applying(.init(paletteColors: [color]))
        return NSImage(systemSymbolName: trust.symbolName,
                       accessibilityDescription: trust.displayName)?
            .withSymbolConfiguration(config)
    }

    // MARK: - Run Actions submenu

    private func rebuildRunActionsMenu() {
        guard let submenu = runActionsMenuItem?.submenu else { return }
        submenu.removeAllItems()

        let actions = store.profileActions.sorted { a, b in
            let nameA = store.profiles.first { $0.id == a.profileID }?.name ?? ""
            let nameB = store.profiles.first { $0.id == b.profileID }?.name ?? ""
            return nameA == nameB ? a.createdAt < b.createdAt : nameA < nameB
        }

        if actions.isEmpty {
            let empty = NSMenuItem(title: "No actions configured", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
            return
        }

        var lastProfileID: UUID? = nil
        for action in actions {
            let profileName = store.profiles.first { $0.id == action.profileID }?.name ?? "Unknown Profile"
            let typeName    = store.actionType(for: action.actionPluginID)?.displayName ?? action.actionPluginID
            let trigger     = action.trigger == ActionTrigger.onActivate ? "activate" : "deactivate"

            if action.profileID != lastProfileID {
                if lastProfileID != nil { submenu.addItem(.separator()) }
                let header = NSMenuItem(title: profileName, action: nil, keyEquivalent: "")
                header.isEnabled = false
                submenu.addItem(header)
                lastProfileID = action.profileID
            }

            let title = "  \(typeName) (\(trigger))"
            let item = NSMenuItem(title: title, action: #selector(runActionItem(_:)), keyEquivalent: "")
            item.representedObject = action
            item.target = self
            if !action.enabled {
                item.isEnabled = false
                item.title = title + " [disabled]"
            }
            submenu.addItem(item)
        }
    }

    @objc private func runActionItem(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? ProfileAction else { return }
        Task { @MainActor [weak self] in
            await self?.store.runProfileAction(action)
        }
    }

    private func rebuildProfileSection(_ active: [ActiveProfile]) {
        updateStatusIcon(active)
        refreshMenuHeader()
    }

    // MARK: - Menu Actions

    @objc private func openPreferences() {
        PreferencesWindowController.show(store: store)
    }

    @objc private func openAbout() {
        PreferencesWindowController.show(store: store, section: .about)
    }

    @objc private func checkForUpdatesAction() {
        PreferencesWindowController.show(store: store, section: .general)
        UpdateChecker.shared.checkForUpdates(userInitiated: true)
    }

    @objc private func newProfileAction() {
        PreferencesWindowController.showNewProfileWizard(store: store)
    }

    @objc private func navigateToSectionMenuItem(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let section = PreferencesView.Section(rawValue: raw) else { return }
        PreferencesWindowController.show(store: store, section: section)
    }

    @objc private func toggleMasterNotifications(_ sender: NSMenuItem) {
        let next = !AlertSettings.shared.notificationsEnabled
        AlertSettings.shared.notificationsEnabled = next
        statusMuteMenuItem?.state = next ? .on : .off
        if !next {
            EnclaveBannerHUD.shared.dismiss()
        }
        store?.syncNotificationsToYAML()
    }

    @objc private func toggleAlertSound(_ sender: NSMenuItem) {
        let next = !AlertSettings.shared.notificationSoundEnabled
        AlertSettings.shared.notificationSoundEnabled = next
        statusSoundMenuItem?.state = next ? .on : .off
        store?.syncNotificationsToYAML()
    }

    @objc private func reloadYAMLConfig() {
        Task { @MainActor [weak self] in
            await self?.store.reloadConfigFromDisk()
        }
    }

    @objc private func openConfigFolder() {
        guard let url = store?.configDirectoryURL else { return }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        statusMuteMenuItem?.state  = AlertSettings.shared.notificationsEnabled ? .on : .off
        statusSoundMenuItem?.state = AlertSettings.shared.notificationSoundEnabled ? .on : .off
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        guard AlertSettings.shared.notificationsEnabled else {
            completionHandler([])
            return
        }
        if AlertSettings.shared.notificationSoundEnabled {
            completionHandler([.banner, .list, .sound])
        } else {
            completionHandler([.banner, .list])
        }
    }
}
