import Foundation

/// The trust-transition that fires a guardrail.
public enum GuardrailTrigger: String, Codable, Sendable, CaseIterable {
    /// Fires when the environment's effective trust flips from Untrusted → Trusted.
    case becomesTrusted
    /// Fires when the environment's effective trust flips from Trusted → Untrusted.
    case becomesUntrusted

    public var displayName: String {
        switch self {
        case .becomesTrusted:   return "When environment becomes Trusted"
        case .becomesUntrusted: return "When environment becomes Untrusted"
        }
    }

    public var symbolName: String {
        switch self {
        case .becomesTrusted:   return "checkmark.shield.fill"
        case .becomesUntrusted: return "lock.shield.fill"
        }
    }
}

/// A global trust-transition trigger.
///
/// Unlike profile actions — which fire when a specific profile activates or
/// deactivates — a guardrail fires whenever the *environment's effective
/// trust* changes to the target level, regardless of which profile caused the
/// transition. This makes guardrails the natural home for security-flavoured
/// automation:
///
///   - "Whenever we become Untrusted, lock 1Password."
///   - "Whenever we become Trusted, run a Shortcut that enables VPN split-tunnel."
///
/// **Edge-triggered.** Fires once per transition. If the environment stays
/// Trusted through multiple profile changes, the guardrail does not re-fire.
///
/// Guardrails have no sensor / reading / operator — those live on profile
/// rules. The whole point of guardrails is to abstract *why* the environment
/// became (un)trusted and just react to the transition.
public struct Guardrail: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    /// Which trust transition fires this guardrail.
    public var trigger: GuardrailTrigger
    /// Plugin identifier of the action to run when the transition happens.
    public var actionPluginID: String
    /// Plugin-specific key/value configuration passed to the action.
    public var actionConfig: [String: String]
    public var enabled: Bool
    public let createdAt: Date
    public var updatedAt: Date
    /// When this guardrail last fired. Nil until first firing.
    public var lastTriggeredAt: Date?

    public init(
        id: UUID = UUID(),
        name: String,
        trigger: GuardrailTrigger,
        actionPluginID: String,
        actionConfig: [String: String] = [:],
        enabled: Bool = true,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastTriggeredAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.trigger = trigger
        self.actionPluginID = actionPluginID
        self.actionConfig = actionConfig
        self.enabled = enabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastTriggeredAt = lastTriggeredAt
    }
}

// MARK: - Wire types

public struct GuardrailCreateRequest: Codable, Sendable {
    public var name: String
    public var trigger: GuardrailTrigger
    public var actionPluginID: String
    public var actionConfig: [String: String]

    public init(
        name: String,
        trigger: GuardrailTrigger,
        actionPluginID: String,
        actionConfig: [String: String] = [:]
    ) {
        self.name = name
        self.trigger = trigger
        self.actionPluginID = actionPluginID
        self.actionConfig = actionConfig
    }
}

public struct GuardrailUpdateRequest: Codable, Sendable {
    public var name: String
    public var trigger: GuardrailTrigger
    public var actionPluginID: String
    public var actionConfig: [String: String]
    public var enabled: Bool

    public init(
        name: String,
        trigger: GuardrailTrigger,
        actionPluginID: String,
        actionConfig: [String: String] = [:],
        enabled: Bool = true
    ) {
        self.name = name
        self.trigger = trigger
        self.actionPluginID = actionPluginID
        self.actionConfig = actionConfig
        self.enabled = enabled
    }
}
