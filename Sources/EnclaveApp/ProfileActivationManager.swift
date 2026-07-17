import Foundation
import EnclaveSDK

/// Tracks which profiles are active across evaluations and executes the
/// actions attached to each profile when it transitions in or out.
actor ProfileActivationManager {
    private var active: [UUID: ActiveProfile] = [:]
    private let actionStore: ProfileActionStore
    private let actionRegistry: ActionRegistry
    private let profileStore: ProfileStore

    /// Called (from any thread) whenever the active profile set changes.
    var onActiveProfilesChanged: (@Sendable ([ActiveProfile]) -> Void)?

    init(actionStore: ProfileActionStore, actionRegistry: ActionRegistry, profileStore: ProfileStore) {
        self.actionStore = actionStore
        self.actionRegistry = actionRegistry
        self.profileStore = profileStore
    }

    /// Diff new active set against previous; fire attached actions for transitions.
    func update(_ newActive: [ActiveProfile]) async {
        let newIndex = Dictionary(uniqueKeysWithValues: newActive.map { ($0.profile.id, $0) })

        // Compute transitions before any suspension point.
        let activated   = newActive.filter { active[$0.profile.id] == nil }
        let deactivated = active.values.filter { newIndex[$0.profile.id] == nil }

        // Update state NOW — before any await — so re-entrant calls during
        // action execution see the already-updated active set and don't
        // double-fire notifications.
        active = newIndex
        // Keep the shared effective-trust view in sync for guardrails and UI.
        EffectiveTrust.shared.update(activeProfiles: currentActive())
        onActiveProfilesChanged?(currentActive())

        // Fire actions after state is committed (suspension points are safe here).
        for ap in activated {
            log("Profile activated: \"\(ap.profile.name)\" (confidence \(String(format: "%.2f", ap.confidence)))", EnclaveLogger.profiles)
            try? await profileStore.recordActivation(ap.profile.id)
            Notifier.profileActivated(ap.profile)
            await runActions(for: ap.profile, trigger: .onActivate)
        }

        for ap in deactivated {
            log("Profile deactivated: \"\(ap.profile.name)\"", EnclaveLogger.profiles)
            try? await profileStore.recordDeactivation(ap.profile.id)
            Notifier.profileDeactivated(ap.profile)
            await runActions(for: ap.profile, trigger: .onDeactivate)
        }
    }

    /// Register a callback invoked whenever the active set changes.
    func setOnChange(_ handler: @escaping @Sendable ([ActiveProfile]) -> Void) {
        onActiveProfilesChanged = handler
    }

    /// Current snapshot for XPC queries.
    func currentActive() -> [ActiveProfile] {
        Array(active.values).sorted { $0.confidence > $1.confidence }
    }

    // MARK: - Private

    private func runActions(for profile: Profile, trigger: ActionTrigger) async {
        let actions: [ProfileAction]
        do {
            actions = try await actionStore.list(forProfile: profile.id)
        } catch {
            logError("Failed to load actions for profile \(profile.id): \(error)", EnclaveLogger.profiles)
            return
        }

        for action in actions where action.enabled && action.trigger == trigger {
            // Trust-zone gate: skip actions whose minTrustLevel is higher than
            // the profile's declared trustLevel. Untrusted < Unknown < Trusted.
            guard profile.trustLevel >= action.minTrustLevel else {
                log("Action \(action.id) [\(action.actionPluginID)] skipped for \"\(profile.name)\": profile trust=\(profile.trustLevel.rawValue) < required \(action.minTrustLevel.rawValue)", EnclaveLogger.actions)
                continue
            }
            guard let plugin = await actionRegistry.plugin(for: action.actionPluginID) else {
                log("Action plugin '\(action.actionPluginID)' not loaded — skipping action \(action.id)", EnclaveLogger.actions)
                continue
            }
            do {
                try await plugin.execute(trigger: trigger, profile: profile, config: action.config)
                try? await actionStore.recordTriggered(action.id)
                log("Action \(action.id) [\(action.actionPluginID)] executed for \"\(profile.name)\"", EnclaveLogger.actions)
            } catch {
                logError("Action \(action.id) failed: \(error)", EnclaveLogger.actions)
            }
        }
    }
}
