import AppKit
import SwiftUI

/// Shared navigation model so any surface (menu bar, Dock reopen, empty-state buttons)
/// can open or switch the Enclave window to a specific sidebar section or trigger modals.
@MainActor
final class EnclaveNavigation: ObservableObject {
    @Published var selection: PreferencesView.Section? = .overview
    @Published var requestNewProfileWizard = false
}

/// Manages the main Enclave window with spacious responsive defaults.
@MainActor
final class PreferencesWindowController: NSWindowController, NSWindowDelegate {

    private static var shared: PreferencesWindowController?
    private static let navigation = EnclaveNavigation()

    static func show(store: EnclaveStore, section: PreferencesView.Section? = nil) {
        if let section {
            navigation.selection = section
        }

        if shared == nil {
            let rootView = PreferencesView(store: store, navigation: navigation)
            let hostingController = NSHostingController(rootView: rootView)
            let window = NSWindow(contentViewController: hostingController)
            window.title = "Enclave"

            // Spacious default size (1140×740), gracefully clamped to smaller laptop screens
            let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let initialW = min(1140, max(920, visible.width * 0.84))
            let initialH = min(740,  max(580, visible.height * 0.82))

            window.setContentSize(NSSize(width: initialW, height: initialH))
            window.minSize = NSSize(width: 880, height: 560)
            window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
            window.titlebarAppearsTransparent = false
            window.center()
            window.isReleasedWhenClosed = false

            let controller = PreferencesWindowController(window: window)
            window.delegate = controller
            shared = controller
        }

        shared?.showWindow(nil)
        shared?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func showNewProfileWizard(store: EnclaveStore) {
        show(store: store, section: .profiles)
        navigation.requestNewProfileWizard = true
    }

    static func bringToFrontIfOpen() {
        guard let win = shared?.window else { return }
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        PreferencesWindowController.shared = nil
    }
}
