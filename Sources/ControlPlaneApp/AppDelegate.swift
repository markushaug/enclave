import AppKit
import Combine
import UserNotifications
import ControlPlaneSDK

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem?
    private let backend = Backend()
    private var store: ControlPlaneStore!
    private var cancellables = Set<AnyCancellable>()

    /// Kept so we can refresh its submenu without rebuilding the whole menu.
    private var runActionsMenuItem: NSMenuItem?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupNotifications()
        setupStatusItem()
        backend.start()

        store = ControlPlaneStore(backend: backend)

        // Menu bar UI observes store state changes.
        // Any of these can affect what's displayed in the dropdown or the icon.
        store.$activeProfiles
            .receive(on: DispatchQueue.main)
            .sink { [weak self] active in self?.rebuildProfileSection(active) }
            .store(in: &cancellables)

        store.$profileActions
            .combineLatest(store.$profiles, store.$actionTypes)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildRunActionsMenu() }
            .store(in: &cancellables)

        Task { await store.setup() }
        CpctlInstaller.installIfNeeded()
    }

    // MARK: - Notifications

    private func setupNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.removeAllPendingNotificationRequests()
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error { logError("Notification authorization error: \(error)", CPLogger.setup) }
            log("Notification permission: \(granted ? "granted" : "denied")", CPLogger.setup)
            if granted { Notifier.startup() }
        }
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem?.button else { return }

        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        if let image = NSImage(systemSymbolName: "airplane", accessibilityDescription: "ControlPlane")?
                           .withSymbolConfiguration(config) {
            button.image = image
            button.imagePosition = .imageLeft
        }
        button.setAccessibilityLabel("ControlPlane")
        statusItem?.menu = buildMenu(active: [])
    }

    /// The effective trust of the current environment = highest trust among
    /// active profiles. Untrusted < Unknown < Trusted.
    private func effectiveTrust(_ active: [ActiveProfile]) -> TrustLevel {
        active.map(\.profile.trustLevel).max() ?? .unknown
    }

    private func updateStatusIcon(_ active: [ActiveProfile]) {
        guard let button = statusItem?.button else { return }

        // Show a compact title with the trust glyph + first active profile name
        // when something is active. When nothing is active, just the airplane.
        if active.isEmpty {
            button.title = ""
        } else {
            let trust = effectiveTrust(active)
            let names = active.map(\.profile.name).joined(separator: ", ")
            button.title = " \(names)"

            // Tint the icon by trust so a glance at the menu bar tells you the state.
            let color: NSColor = {
                switch trust {
                case .trusted:   return .systemGreen
                case .untrusted: return .systemRed
                case .unknown:   return .labelColor
                }
            }()

            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
                .applying(.init(paletteColors: [color]))
            if let image = NSImage(systemSymbolName: "airplane",
                                    accessibilityDescription: "ControlPlane")?
                               .withSymbolConfiguration(config) {
                button.image = image
            }
        }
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
            NSMenuItem(title: "Open ControlPlane…",
                       action: #selector(openPreferences),
                       keyEquivalent: ",")
        )
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(title: "Quit ControlPlane",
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
            case .untrusted: return .systemRed
            case .unknown:   return .secondaryLabelColor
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
                log("Run Action: profile \(action.profileID) not found", CPLogger.actions)
                return
            }
            guard let plugin = await self.backend.actionRegistry.plugin(for: action.actionPluginID) else {
                log("Run Action: plugin '\(action.actionPluginID)' not loaded", CPLogger.actions)
                return
            }
            do {
                log("Run Action: executing \(action.actionPluginID) [\(action.trigger.rawValue)] for \"\(profile.name)\"", CPLogger.actions)
                try await plugin.execute(trigger: action.trigger, profile: profile, config: action.config)
                log("Run Action: done", CPLogger.actions)
            } catch {
                logError("Run Action failed: \(error)", CPLogger.actions)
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
