import Foundation

// MARK: - Boolean Combinator

/// How a `ConditionGroup` combines its child nodes.
public enum LogicalCombinator: String, Codable, Sendable, CaseIterable {
    /// Logical AND — every enabled child must evaluate to `true`.
    case all
    /// Logical OR — at least one enabled child must evaluate to `true`.
    case any
    /// Logical NOR / NOT — evaluates to `true` only when *zero* enabled children match.
    case none

    public var shortTitle: String {
        switch self {
        case .all:  return "ALL (AND)"
        case .any:  return "ANY (OR)"
        case .none: return "NONE (NOT)"
        }
    }

    public var sentenceDescription: String {
        switch self {
        case .all:  return "All of the following are true"
        case .any:  return "Any of the following is true"
        case .none: return "None of the following are true"
        }
    }

    public static func parse(_ key: String) -> LogicalCombinator? {
        switch key.lowercased() {
        case "all", "and":         return .all
        case "any", "or":          return .any
        case "none", "not", "nor": return LogicalCombinator.none
        default:                   return nil
        }
    }
}

// MARK: - Leaf Condition

/// A single atomic sensor comparison inside a boolean `ConditionGroup`.
public struct RuleCondition: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var sensorID: String
    public var readingKey: String
    public var operatorID: String
    public var comparand: ObservationValue
    public var evaluatorID: String
    public var negate: Bool
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        sensorID: String,
        readingKey: String,
        operatorID: String,
        comparand: ObservationValue,
        evaluatorID: String = "com.mhds.enclave.evaluator.basic",
        negate: Bool = false,
        enabled: Bool = true
    ) {
        self.id          = id
        self.sensorID    = sensorID
        self.readingKey  = readingKey
        self.operatorID  = operatorID
        self.comparand   = comparand
        self.evaluatorID = evaluatorID
        self.negate      = negate
        self.enabled     = enabled
    }

    public init(fromLegacyRule r: Rule) {
        self.id          = r.id
        self.sensorID    = r.sensorID
        self.readingKey  = r.readingKey
        self.operatorID  = r.operatorID
        self.comparand   = r.comparand
        self.evaluatorID = r.evaluatorID
        self.negate      = r.negate
        self.enabled     = r.enabled
    }
}

// MARK: - Recursive Group & Node

/// A boolean clause combining leaf sensor conditions and/or nested subgroups.
public struct ConditionGroup: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var combinator: LogicalCombinator
    public var children: [ConditionNode]

    public init(
        id: UUID = UUID(),
        combinator: LogicalCombinator = .all,
        children: [ConditionNode] = []
    ) {
        self.id         = id
        self.combinator = combinator
        self.children   = children
    }

    /// Recursively collects all leaf conditions in this tree.
    public func allLeaves(enabledOnly: Bool = false) -> [RuleCondition] {
        var result: [RuleCondition] = []
        for child in children {
            switch child {
            case .leaf(let cond):
                if !enabledOnly || cond.enabled {
                    result.append(cond)
                }
            case .group(let sub):
                result.append(contentsOf: sub.allLeaves(enabledOnly: enabledOnly))
            }
        }
        return result
    }

    public var hasEnabledConditions: Bool {
        !allLeaves(enabledOnly: true).isEmpty
    }

    // MARK: - Immutable Tree Editing Helpers

    /// Appends a leaf or group inside the group matching `targetGroupID`.
    public func appending(_ node: ConditionNode, toGroup targetGroupID: UUID) -> ConditionGroup {
        if id == targetGroupID {
            var copy = self
            copy.children.append(node)
            return copy
        }
        var copy = self
        copy.children = children.map { child in
            switch child {
            case .leaf:
                return child
            case .group(let g):
                return .group(g.appending(node, toGroup: targetGroupID))
            }
        }
        return copy
    }

    /// Updates a group's combinator by group UUID.
    public func settingCombinator(_ newCombinator: LogicalCombinator, forGroup targetGroupID: UUID) -> ConditionGroup {
        var copy = self
        if id == targetGroupID {
            copy.combinator = newCombinator
            return copy
        }
        copy.children = children.map { child in
            switch child {
            case .leaf:
                return child
            case .group(let g):
                return .group(g.settingCombinator(newCombinator, forGroup: targetGroupID))
            }
        }
        return copy
    }

    /// Replaces a leaf condition matching `updated.id`.
    public func updatingLeaf(_ updated: RuleCondition) -> ConditionGroup {
        var copy = self
        copy.children = children.map { child in
            switch child {
            case .leaf(let c):
                return c.id == updated.id ? .leaf(updated) : child
            case .group(let g):
                return .group(g.updatingLeaf(updated))
            }
        }
        return copy
    }

    /// Removes any leaf or subgroup matching `nodeID`.
    public func removingNode(_ nodeID: UUID) -> ConditionGroup {
        var copy = self
        copy.children = children.compactMap { child in
            switch child {
            case .leaf(let c):
                return c.id == nodeID ? nil : child
            case .group(let g):
                return g.id == nodeID ? nil : .group(g.removingNode(nodeID))
            }
        }
        return copy
    }

    /// Finds a leaf condition by ID anywhere in the tree.
    public func findLeaf(_ leafID: UUID) -> RuleCondition? {
        for child in children {
            switch child {
            case .leaf(let c) where c.id == leafID:
                return c
            case .group(let g):
                if let found = g.findLeaf(leafID) { return found }
            default:
                break
            }
        }
        return nil
    }

    // MARK: - Smart Legacy Migration

    /// Converts flat legacy `[Rule]` rows into an intuitive boolean `ConditionGroup`.
    ///
    /// Rules that positively test `equals` on the *same* `(sensorID, readingKey)`
    /// (for example, two different Wi-Fi SSIDs `HomeWiFi-2G` and `HomeWiFi-5G`) cannot
    /// simultaneously hold, so they are grouped into an `ANY` (OR) subgroup inside
    /// a root `ALL` (AND) group. Distinct or negated conditions (such as
    /// `currentPlace != Home` AND `currentPlace != Office`) become `ALL` (AND) peers.
    public static func fromLegacyRules(_ rules: [Rule]) -> ConditionGroup {
        guard !rules.isEmpty else {
            return ConditionGroup(combinator: .all, children: [])
        }

        struct PositiveKey: Hashable {
            let sensorID: String
            let readingKey: String
        }

        // Count positive non-negated `equals` rules per (sensorID, readingKey)
        var positiveEqualsCounts: [PositiveKey: Int] = [:]
        for r in rules where !r.negate && r.operatorID == "equals" {
            let k = PositiveKey(sensorID: r.sensorID.lowercased(), readingKey: r.readingKey.lowercased())
            positiveEqualsCounts[k, default: 0] += 1
        }

        var orBuckets: [PositiveKey: [RuleCondition]] = [:]
        var bucketOrder: [PositiveKey] = []
        var directNodes: [ConditionNode] = []

        for r in rules {
            let cond = RuleCondition(fromLegacyRule: r)
            let k = PositiveKey(sensorID: r.sensorID.lowercased(), readingKey: r.readingKey.lowercased())
            if !r.negate && r.operatorID == "equals", (positiveEqualsCounts[k] ?? 0) > 1 {
                if orBuckets[k] == nil { bucketOrder.append(k) }
                orBuckets[k, default: []].append(cond)
            } else {
                directNodes.append(.leaf(cond))
            }
        }

        // If every rule was in a single OR bucket and there are no other conditions,
        // make the root group `.any` directly without extra nesting.
        if directNodes.isEmpty && bucketOrder.count == 1, let onlyKey = bucketOrder.first, let items = orBuckets[onlyKey] {
            return ConditionGroup(combinator: .any, children: items.map { .leaf($0) })
        }

        var rootChildren: [ConditionNode] = directNodes
        for key in bucketOrder {
            if let items = orBuckets[key] {
                let sub = ConditionGroup(combinator: .any, children: items.map { .leaf($0) })
                rootChildren.append(.group(sub))
            }
        }

        return ConditionGroup(combinator: .all, children: rootChildren)
    }
}

public indirect enum ConditionNode: Identifiable, Codable, Sendable, Equatable {
    case group(ConditionGroup)
    case leaf(RuleCondition)

    public var id: UUID {
        switch self {
        case .group(let g): return g.id
        case .leaf(let c):  return c.id
        }
    }
}
