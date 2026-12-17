import Foundation
import EnclaveSDK

/// Tracks which profiles are active across evaluations (plus manual user pins)
/// and executes attached actions when a profile transitions in or out.
actor ProfileActivationManager {
    private var active: [UUID: ActiveProfile] = [:]
    private var lastEvaluated: [ActiveProfile] = []
    private var pinnedIDs: Set<UUID> = []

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

    /// Update with the latest rule-engine candidates, merged with any manually pinned profiles.
    func update(_ newEvaluated: [ActiveProfile]) async {
        lastEvaluated = newEvaluated
        await reconcile()
    }

    /// Pin or unpin a profile so it stays active regardless of sensor readings.
    func setPinned(_ profileID: UUID, pinned: Bool) async {
        if pinned {
            pinnedIDs.insert(profileID)
        } else {
            pinnedIDs.remove(profileID)
        }
        await reconcile()
    }

    /// Toggle manual pin state for a profile. Returns the new pin state.
    @discardableResult
    func togglePin(_ profileID: UUID) async -> Bool {
        let nowPinned: Bool
        if pinnedIDs.contains(profileID) {
            pinnedIDs.remove(profileID)
            nowPinned = false
        } else {
            pinnedIDs.insert(profileID)
            nowPinned = true
        }
        await reconcile()
        return nowPinned
    }

    func isPinned(_ profileID: UUID) -> Bool {
        pinnedIDs.contains(profileID)
    }

    /// Register a callback invoked whenever the active set changes.
    func setOnChange(_ handler: @escaping @Sendable ([ActiveProfile]) -> Void) {
        onActiveProfilesChanged = handler
    }

    /// Current snapshot for socket / UI queries.
    func currentActive() -> [ActiveProfile] {
        Array(active.values).sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned && !b.isPinned }
            return a.confidence > b.confidence
        }
    }

    // MARK: - Reconciliation

    private func reconcile() async {
        // Refresh profile metadata from store so trust/name edits are reflected immediately
        // even for pinned profiles or between rule evaluations.
        var merged: [UUID: ActiveProfile] = [:]

        for ap in lastEvaluated {
            let freshProfile = (try? await profileStore.get(ap.profile.id)) ?? ap.profile
            merged[freshProfile.id] = ActiveProfile(
                profile: freshProfile,
                confidence: ap.confidence,
                isPinned: pinnedIDs.contains(freshProfile.id)
            )
        }

        // Ensure all pinned profiles are present even if below rule threshold.
        var stalePins: [UUID] = []
        for pid in pinnedIDs where merged[pid] == nil {
            if let p = try? await profileStore.get(pid) {
                merged[pid] = ActiveProfile(profile: p, confidence: 1.0, isPinned: true)
            } else {
                stalePins.append(pid)
            }
        }
        for stale in stalePins { pinnedIDs.remove(stale) }

        // Compute transitions before any suspension point.
        let activated   = merged.values.filter { active[$0.profile.id] == nil }
        let deactivated = active.values.filter { merged[$0.profile.id] == nil }
        let didMetadataOrPinChange = merged != active

        // Commit state before any action execution awaits so re-entrant calls
        // never double-fire notifications or actions.
        active = merged
        EffectiveTrust.shared.update(activeProfiles: currentActive())
        if !activated.isEmpty || !deactivated.isEmpty || didMetadataOrPinChange {
            onActiveProfilesChanged?(currentActive())
        }

        let currentTrust = EffectiveTrust.shared.trust

        for ap in activated {
            log("Profile activated: \"\(ap.profile.name)\" (confidence \(String(format: "%.2f", ap.confidence))\(ap.isPinned ? ", pinned" : ""))", EnclaveLogger.profiles)
            try? await profileStore.recordActivation(ap.profile.id)
            Notifier.profileActivated(ap.profile)
            await runActions(for: ap.profile, trigger: .onActivate, environmentTrust: currentTrust)
        }

        for ap in deactivated {
            log("Profile deactivated: \"\(ap.profile.name)\"", EnclaveLogger.profiles)
            try? await profileStore.recordDeactivation(ap.profile.id)
            Notifier.profileDeactivated(ap.profile)
            await runActions(for: ap.profile, trigger: .onDeactivate, environmentTrust: currentTrust)
        }
    }

    // MARK: - Private

    private func runActions(for profile: Profile, trigger: ActionTrigger, environmentTrust: TrustLevel) async {
        let actions: [ProfileAction]
        do {
            actions = try await actionStore.list(forProfile: profile.id)
        } catch {
            logError("Failed to load actions for profile \(profile.id): \(error)", EnclaveLogger.profiles)
            return
        }

        let effectiveActionTrust = max(profile.trustLevel, environmentTrust)

        for action in actions where action.enabled && action.trigger == trigger {
            guard effectiveActionTrust >= action.minTrustLevel else {
                log("Action \(action.id) [\(action.actionPluginID)] skipped for \"\(profile.name)\": trust=\(effectiveActionTrust.rawValue) < required \(action.minTrustLevel.rawValue)", EnclaveLogger.actions)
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
