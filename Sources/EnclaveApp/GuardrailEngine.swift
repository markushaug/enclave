import Foundation
import EnclaveSDK

/// Fires guardrails on effective-trust transitions.
///
/// Not a sensor-driven engine — the trigger is a change in
/// `EffectiveTrust.shared.trust`. The engine registers a transition callback
/// during `start()` and receives `(oldLevel, newLevel)` whenever the
/// composed trust value flips. It then looks up matching guardrails and
/// executes their actions.
///
/// Transitions are naturally edge-triggered: no per-guardrail edge cache is
/// needed here because `EffectiveTrust` already deduplicates same-value
/// updates.
actor GuardrailEngine {
    private let store: GuardrailStore
    private let actionRegistry: ActionRegistry

    init(store: GuardrailStore, actionRegistry: ActionRegistry) {
        self.store = store
        self.actionRegistry = actionRegistry
    }

    /// Wire the transition observer. Call once during backend startup.
    func start() {
        EffectiveTrust.shared.addObserver { [weak self] from, to in
            guard let self else { return }
            Task { await self.handleTransition(from: from, to: to) }
        }
        log("GuardrailEngine listening for trust transitions", EnclaveLogger.rules)
    }

    // MARK: - Transition handling

    private func handleTransition(from: TrustLevel, to: TrustLevel) async {
        let trigger: GuardrailTrigger
        switch (from, to) {
        case (.untrusted, .trusted): trigger = .becomesTrusted
        case (.trusted, .untrusted): trigger = .becomesUntrusted
        default:
            return  // same-level "transitions" shouldn't happen but guard anyway.
        }
        log("Trust transition: \(from.rawValue) → \(to.rawValue); firing guardrails for \(trigger.rawValue)", EnclaveLogger.actions)

        let guardrails: [Guardrail]
        do {
            guardrails = try await store.list()
        } catch {
            logError("Failed to load guardrails for transition: \(error)", EnclaveLogger.rules)
            return
        }
        for g in guardrails where g.enabled && g.trigger == trigger {
            await fire(g)
        }
    }

    private func fire(_ g: Guardrail) async {
        guard let plugin = await actionRegistry.plugin(for: g.actionPluginID) else {
            log("Guardrail '\(g.name)' — action plugin \(g.actionPluginID) not loaded", EnclaveLogger.actions)
            return
        }
        // Actions expect a Profile. We synthesise one that reflects the new
        // trust level so plugins that read `profile.name` or `profile.trustLevel`
        // still see something coherent.
        let synthetic = Profile(
            name: "Guardrail: \(g.name)",
            trustLevel: g.trigger == .becomesTrusted ? .trusted : .untrusted
        )
        do {
            try await plugin.execute(trigger: .onActivate, profile: synthetic, config: g.actionConfig)
            try? await store.recordTriggered(g.id)
            log("Guardrail '\(g.name)' fired [\(g.actionPluginID)]", EnclaveLogger.actions)
        } catch {
            logError("Guardrail '\(g.name)' action failed: \(error)", EnclaveLogger.actions)
        }
    }
}
