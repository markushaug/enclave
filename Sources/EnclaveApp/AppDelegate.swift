import AppKit
import Combine
import UserNotifications
import EnclaveSDK

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem?
    private let backend = Backend()
    private var store: EnclaveStore!
    private var cancellables = Set<AnyCancellable>()

    /// Kept so we can refresh its submenu without rebuilding the whole menu.
    private var runActionsMenuItem: NSMenuItem?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupNotifications()
        setupStatusItem()
        backend.start()

        store = EnclaveStore(backend: backend)

        // Menu bar UI observes store state changes.
        // Any of these can affect what's displayed in the dropdown or the icon.
        store.$activeProfiles
            .receive(on: DispatchQueue.main)
            .sink { [weak self] active in self?.rebuildProfileSection(active) }
            .store(in: &cancellables)

        // Repaint the icon whenever effective trust changes, even without an
        // active-profile change (e.g. lid closes → trust drops → icon flips).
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

        Task { await store.setup() }
        EnclavectlInstaller.installIfNeeded()
    }

    // MARK: - Notifications

    private func setupNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.removeAllPendingNotificationRequests()
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error { logError("Notification authorization error: \(error)", EnclaveLogger.setup) }
            log("Notification permission: \(granted ? "granted" : "denied")", EnclaveLogger.setup)
            if granted { Notifier.startup() }
        }
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem?.button else { return }
        button.imagePosition = .imageLeft
        button.setAccessibilityLabel("Enclave")
        // Initial paint — nothing active, so the icon reflects Untrusted.
        applyStatusIcon(trust: .untrusted)
        statusItem?.menu = buildMenu(active: [])
    }

    /// Paint the status-bar icon to reflect the current effective trust:
    ///   - `.trusted`   → filled shield in green
    ///   - `.untrusted` → outlined shield in the system label colour
    ///
    /// We deliberately do NOT use `isTemplate = true` — the fill vs outline is
    /// itself the state signal, and template rendering would flatten both to
    /// the same silhouette in menu-bar tint.
    ///
    /// Sizing: 17pt is what Apple uses for shield-family symbols in its own
    /// menu-bar surfaces (Control Center Privacy, Focus). Smaller values (12–14pt)
    /// render the shield as a blob that reads as a coloured dot at Retina scales.
    private func applyStatusIcon(trust: TrustLevel) {
        guard let button = statusItem?.button else { return }
        let symbolName: String
        let color: NSColor
        switch trust {
        case .trusted:
            // Filled shield in green — reads as "protected" at any menu-bar size.
            symbolName = "shield.fill"
            color = .systemGreen
        case .untrusted:
            // Outlined shield in the standard label colour — matches how macOS
            // renders neutral menu-bar glyphs (WiFi, Bluetooth, etc.).
            symbolName = "shield"
            color = .labelColor
        }
        // Hierarchical rendering preserves the internal contrast of multi-layer
        // symbols. For single-layer symbols (plain shield / shield.fill) it
        // behaves like a normal tint. Point size 18pt keeps the glyph clearly
        // shield-shaped at Retina scales rather than blob-like.
        let config = NSImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
            .applying(.init(hierarchicalColor: color))
        guard let base = NSImage(systemSymbolName: symbolName,
                                  accessibilityDescription: "Enclave trust: \(trust.displayName)") else {
            logError("Missing SF Symbol '\(symbolName)' — falling back to airplane", EnclaveLogger.setup)
            button.image = NSImage(systemSymbolName: "airplane", accessibilityDescription: "Enclave")
            return
        }
        button.image = base.withSymbolConfiguration(config)
    }

    /// The effective trust of the current environment = highest trust among
    /// active profiles. Untrusted < Unknown < Trusted.
    private func effectiveTrust(_ active: [ActiveProfile]) -> TrustLevel {
        active.map(\.profile.trustLevel).max() ?? .untrusted
    }

    private func updateStatusIcon(_ active: [ActiveProfile]) {
        guard let button = statusItem?.button else { return }
        // Icon-only in the menu bar. Profile names are considered private and
        // stay inside the app — see Preferences → Overview for the active list.
        // The shield fill vs outline + colour is the sole trust indicator.
        applyStatusIcon(trust: EffectiveTrust.shared.trust)
        button.title = ""
        _ = active  // still received via the observer for menu-header refresh
    }

    /// Refresh the header row of the status menu after a trust change that
    /// wasn't caused by an active-profile transition. Cheap — one-item edit.
    private func refreshMenuHeader() {
        guard let menu = statusItem?.menu, let header = menu.items.first else { return }
        let trust = EffectiveTrust.shared.trust
        header.title = headerTitle(trust: trust, active: store.activeProfiles)
        header.image = trustIcon(trust)
    }

    // MARK: - Menu construction

    /// Full menu rebuild. Called once on setup and never rebuilt in place
    /// again — the trust header is patched by `refreshMenuHeader`, and the
    /// menu no longer surfaces active profile names at all.
    ///
    /// Menu shape (top to bottom):
    ///   • Trust header ("Trusted/Untrusted environment") with shield icon
    ///   • separator
    ///   • Run Action ▶ (submenu, populated dynamically)
    ///   • Open Enclave…
    ///   • separator
    ///   • Quit Enclave
    private func buildMenu(active: [ActiveProfile]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // Trust header. This is the ONLY status information we surface in the
        // dropdown — active profile names live inside the app so a glance at
        // the menu bar doesn't leak which environment you're in.
        let trust = effectiveTrust(active)
        let headerItem = NSMenuItem(title: headerTitle(trust: trust, active: active), action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        headerItem.image = trustIcon(trust)
        menu.addItem(headerItem)

        menu.addItem(.separator())

        // Run Action flyout — populated by rebuildRunActionsMenu().
        let runItem = NSMenuItem(title: "Run Action", action: nil, keyEquivalent: "")
        runItem.submenu = NSMenu(title: "Run Action")
        runActionsMenuItem = runItem
        menu.addItem(runItem)

        menu.addItem(
            NSMenuItem(title: "Open Enclave…",
                       action: #selector(openPreferences),
                       keyEquivalent: ",")
        )
        menu.addItem(.separator())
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
        return "\(trust.displayName) environment"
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

        // Sort by profile name, then by creation date within a profile.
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

        // Group by profile with a section header for each.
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
            guard let self else { return }
            guard let profile = self.store.profiles.first(where: { $0.id == action.profileID }) else {
                log("Run Action: profile \(action.profileID) not found", EnclaveLogger.actions)
                return
            }
            guard let plugin = await self.backend.actionRegistry.plugin(for: action.actionPluginID) else {
                log("Run Action: plugin '\(action.actionPluginID)' not loaded", EnclaveLogger.actions)
                return
            }
            do {
                log("Run Action: executing \(action.actionPluginID) [\(action.trigger.rawValue)] for \"\(profile.name)\"", EnclaveLogger.actions)
                try await plugin.execute(trigger: action.trigger, profile: profile, config: action.config)
                log("Run Action: done", EnclaveLogger.actions)
            } catch {
                logError("Run Action failed: \(error)", EnclaveLogger.actions)
            }
        }
    }

    // MARK: - Menu state refresh

    /// Called whenever the active-profile set changes. Repaints the status
    /// icon and freshens the trust header inside the dropdown. Profile names
    /// are intentionally not surfaced in the menu bar UI.
    private func rebuildProfileSection(_ active: [ActiveProfile]) {
        updateStatusIcon(active)
        refreshMenuHeader()
    }

    // MARK: - Actions

    @objc private func openPreferences() {
        Task { @MainActor in
            PreferencesWindowController.show(store: store)
        }
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension AppDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
