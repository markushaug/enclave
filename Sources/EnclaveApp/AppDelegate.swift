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
        // Use the live effective trust — not the max of declared trusts — so
        // the icon reflects the same state everything else in the app does.
        // If EffectiveTrust hasn't been primed yet (very early boot), fall
        // back to the max-of-active heuristic.
        let liveTrust = EffectiveTrust.shared.trust
        let trust: TrustLevel = active.isEmpty ? liveTrust : liveTrust
        applyStatusIcon(trust: trust)
        // Compact profile-name label after the icon. Empty when nothing active.
        button.title = active.isEmpty ? "" : " " + active.map(\.profile.name).joined(separator: ", ")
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

    /// Full menu rebuild. Called once on setup with an empty active set;
    /// subsequent updates use `rebuildProfileSection` to patch the profile section.
    private func buildMenu(active: [ActiveProfile]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // --- Header showing trust of current environment ---
        let trust = effectiveTrust(active)
        let headerItem = NSMenuItem(title: headerTitle(trust: trust, active: active), action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        headerItem.image = trustIcon(trust)
        menu.addItem(headerItem)

        menu.addItem(.separator())

        // --- Profile section (dynamic, tag=1 items) ---
        // The trailing separator has tag=2; rebuildProfileSection inserts items above it.
        let profileHeader = NSMenuItem(title: "ACTIVE PROFILES", action: nil, keyEquivalent: "")
        profileHeader.isEnabled = false
        profileHeader.attributedTitle = NSAttributedString(
            string: "ACTIVE PROFILES",
            attributes: [
                .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        menu.addItem(profileHeader)

        // Insertion anchor for profile items.
        let anchor = NSMenuItem.separator()
        anchor.tag = 2
        anchor.isHidden = true
        menu.addItem(anchor)

        // Insert initial profile section items (tag=1) above the anchor.
        if active.isEmpty {
            let item = NSMenuItem(title: "No active profile", action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.tag = 1
            menu.insertItem(item, at: menu.index(of: anchor))
        } else {
            for (offset, ap) in active.enumerated() {
                menu.insertItem(activeProfileItem(ap), at: menu.index(of: anchor) + offset)
            }
        }

        menu.addItem(.separator())

        // --- Run Action flyout ---
        let runItem = NSMenuItem(title: "Run Action", action: nil, keyEquivalent: "")
        runItem.submenu = NSMenu(title: "Run Action")
        runActionsMenuItem = runItem
        menu.addItem(runItem)

        // --- Preferences + Quit ---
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

    private func activeProfileItem(_ ap: ActiveProfile) -> NSMenuItem {
        let item = NSMenuItem(title: ap.profile.name, action: nil, keyEquivalent: "")
        item.tag = 1
        item.isEnabled = false
        item.image = trustIcon(ap.profile.trustLevel)

        // Attributed title with a subtle confidence value.
        let attributed = NSMutableAttributedString(
            string: ap.profile.name,
            attributes: [.font: NSFont.menuFont(ofSize: 0)]
        )
        attributed.append(NSAttributedString(
            string: String(format: "  %.2f", ap.confidence),
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        ))
        item.attributedTitle = attributed
        return item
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

    // MARK: - Profile section rebuild

    /// Called whenever the active set changes. Rebuilds only the dynamic parts:
    /// the status-item icon/title and the profile items between the section header
    /// and the anchor separator.
    private func rebuildProfileSection(_ active: [ActiveProfile]) {
        updateStatusIcon(active)

        guard let menu = statusItem?.menu else { return }

        // Update the header line at the top of the menu (first non-separator item).
        if let header = menu.items.first {
            let trust = effectiveTrust(active)
            header.title = headerTitle(trust: trust, active: active)
            header.image = trustIcon(trust)
        }

        // Remove existing profile items (tag=1).
        menu.items.filter { $0.tag == 1 }.forEach { menu.removeItem($0) }

        // Insert new profile items above the anchor (tag=2).
        guard let anchorIndex = menu.items.firstIndex(where: { $0.tag == 2 }) else { return }

        if active.isEmpty {
            let item = NSMenuItem(title: "No active profile", action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.tag = 1
            menu.insertItem(item, at: anchorIndex)
        } else {
            for (offset, ap) in active.enumerated() {
                menu.insertItem(activeProfileItem(ap), at: anchorIndex + offset)
            }
        }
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
