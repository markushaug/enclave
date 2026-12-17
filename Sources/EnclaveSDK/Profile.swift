import Foundation

/// A named environment state the system can be in.
///
/// Each profile carries a user-declared `trustLevel` (`Trusted` or `Untrusted`,
/// defaulting to `.untrusted`) and a boolean `conditionTree` (`ALL` / `ANY` / `NONE`
/// with optional nested groups).
public struct Profile: Identifiable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var parentID: UUID?
    public var exclusive: Bool
    /// Legacy confidence threshold (retained for backward compatibility; boolean `conditionTree` supersedes it).
    public var confidenceThreshold: Double
    /// The environment's declared trust classification. Default `.untrusted`.
    public var trustLevel: TrustLevel
    /// Boolean condition tree (`ALL` / `ANY` / `NONE`). When non-nil, evaluated with exact boolean logic.
    public var conditionTree: ConditionGroup?
    public let createdAt: Date
    public var updatedAt: Date
    public var lastActivatedAt: Date?
    public var lastDeactivatedAt: Date?

    public init(
        id: UUID = UUID(),
        name: String,
        parentID: UUID? = nil,
        exclusive: Bool = false,
        confidenceThreshold: Double = 1.0,
        trustLevel: TrustLevel = .untrusted,
        conditionTree: ConditionGroup? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastActivatedAt: Date? = nil,
        lastDeactivatedAt: Date? = nil
    ) {
        self.id                  = id
        self.name                = name
        self.parentID            = parentID
        self.exclusive           = exclusive
        self.confidenceThreshold = confidenceThreshold
        self.trustLevel          = trustLevel
        self.conditionTree       = conditionTree
        self.createdAt           = createdAt
        self.updatedAt           = updatedAt
        self.lastActivatedAt     = lastActivatedAt
        self.lastDeactivatedAt   = lastDeactivatedAt
    }
}

extension Profile: Codable {
    enum CodingKeys: String, CodingKey {
        case id, name, parentID, exclusive, confidenceThreshold, trustLevel, conditionTree
        case createdAt, updatedAt, lastActivatedAt, lastDeactivatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id                  = try c.decode(UUID.self,   forKey: .id)
        name                = try c.decode(String.self, forKey: .name)
        parentID            = try c.decodeIfPresent(UUID.self,   forKey: .parentID)
        exclusive           = try c.decode(Bool.self,   forKey: .exclusive)
        confidenceThreshold = try c.decodeIfPresent(Double.self, forKey: .confidenceThreshold) ?? 1.0
        if let raw = try c.decodeIfPresent(String.self, forKey: .trustLevel) {
            trustLevel = TrustLevel.parseLegacy(raw)
        } else {
            trustLevel = .untrusted
        }
        conditionTree       = try c.decodeIfPresent(ConditionGroup.self, forKey: .conditionTree)
        createdAt           = try c.decode(Date.self,   forKey: .createdAt)
        updatedAt           = try c.decode(Date.self,   forKey: .updatedAt)
        lastActivatedAt     = try c.decodeIfPresent(Date.self,   forKey: .lastActivatedAt)
        lastDeactivatedAt   = try c.decodeIfPresent(Date.self,   forKey: .lastDeactivatedAt)
    }
}

// MARK: - Wire types

public struct ProfileCreateRequest: Codable, Sendable {
    public var name: String
    public var parentID: UUID?
    public var exclusive: Bool
    public var confidenceThreshold: Double
    public var trustLevel: TrustLevel
    public var conditionTree: ConditionGroup?

    public init(
        name: String,
        parentID: UUID? = nil,
        exclusive: Bool = false,
        confidenceThreshold: Double = 1.0,
        trustLevel: TrustLevel = .untrusted,
        conditionTree: ConditionGroup? = nil
    ) {
        self.name                = name
        self.parentID            = parentID
        self.exclusive           = exclusive
        self.confidenceThreshold = confidenceThreshold
        self.trustLevel          = trustLevel
        self.conditionTree       = conditionTree
    }
}

public struct ProfileUpdateRequest: Codable, Sendable {
    public var name: String
    public var parentID: UUID?
    public var exclusive: Bool
    public var confidenceThreshold: Double
    public var trustLevel: TrustLevel
    public var conditionTree: ConditionGroup?

    public init(
        name: String,
        parentID: UUID? = nil,
        exclusive: Bool = false,
        confidenceThreshold: Double = 1.0,
        trustLevel: TrustLevel = .untrusted,
        conditionTree: ConditionGroup? = nil
    ) {
        self.name                = name
        self.parentID            = parentID
        self.exclusive           = exclusive
        self.confidenceThreshold = confidenceThreshold
        self.trustLevel          = trustLevel
        self.conditionTree       = conditionTree
    }
}
