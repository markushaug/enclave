import Foundation
import EnclaveSDK

/// Evaluates boolean condition trees (`ALL` / `ANY` / `NONE`) against current sensor snapshots.
///
/// Every profile owns a `ConditionGroup` tree (`profile.conditionTree`, falling back to
/// `ConditionGroup.fromLegacyRules(...)` if absent). Evaluation populates `currentRuleMatches`
/// with live `Bool` match state for every leaf condition AND every boolean group UUID.
actor RuleEngine {
    private let ruleStore: RuleStore
    private let profileStore: ProfileStore
    private let evaluatorRegistry: EvaluatorRegistry

    private(set) var currentActiveProfiles: [ActiveProfile] = []

    /// Most recent per-condition and per-group evaluation result, keyed by node UUID.
    private(set) var currentRuleMatches: [UUID: Bool] = [:]

    private var onEvaluated: (@Sendable ([UUID: Bool], [UUID: Double]) -> Void)?

    func setOnEvaluated(_ callback: @escaping @Sendable ([UUID: Bool], [UUID: Double]) -> Void) {
        onEvaluated = callback
    }

    init(
        ruleStore: RuleStore,
        profileStore: ProfileStore,
        evaluatorRegistry: EvaluatorRegistry
    ) {
        self.ruleStore = ruleStore
        self.profileStore = profileStore
        self.evaluatorRegistry = evaluatorRegistry
    }

    // MARK: - Profile Evaluation

    @discardableResult
    func evaluate(snapshots: [SensorSnapshot]) async throws -> [ActiveProfile] {
        let profiles = try await profileStore.list()
        let legacyRules = try await ruleStore.list()
        let legacyByProfile = Dictionary(grouping: legacyRules, by: \.profileID)
        let snapshotIndex = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.sensorID, $0) })

        var nodeMatches: [UUID: Bool] = [:]
        var profileScores: [UUID: Double] = [:]
        var candidates: [ActiveProfile] = []

        for profile in profiles {
            let tree = profile.conditionTree ?? ConditionGroup.fromLegacyRules(legacyByProfile[profile.id] ?? [])
            let (matched, progressScore) = await evaluateRootGroup(
                tree,
                snapshotIndex: snapshotIndex,
                matchesOut: &nodeMatches
            )
            profileScores[profile.id] = matched ? 1.0 : progressScore
            if matched {
                candidates.append(ActiveProfile(profile: profile, confidence: 1.0))
            }
        }

        // Also evaluate custom notification rule trees so their live match dots stay current in the UI!
        let customNotificationRules = AlertSettings.shared.customRules
        for nRule in customNotificationRules {
            let (matched, _) = await evaluateRootGroup(
                nRule.when,
                snapshotIndex: snapshotIndex,
                matchesOut: &nodeMatches
            )
            nodeMatches[nRule.id] = matched
        }

        currentRuleMatches = nodeMatches

        // Resolve `exclusive` profiles within each sibling group (same parentID).
        let groupedByParent = Dictionary(grouping: candidates) { $0.profile.parentID }
        var resolved: [ActiveProfile] = []
        for (_, siblings) in groupedByParent {
            let exclusives = siblings.filter { $0.profile.exclusive }
            if let winner = exclusives.first {
                resolved.append(winner)
            } else {
                resolved.append(contentsOf: siblings)
            }
        }
        let active = resolved.sorted { $0.profile.name < $1.profile.name }

        currentActiveProfiles = active
        onEvaluated?(nodeMatches, profileScores)
        return active
    }

    // MARK: - Arbitrary Group Evaluation (used by Custom Notifications too)

    func evaluateStandaloneGroup(_ group: ConditionGroup, snapshots: [SensorSnapshot]) async -> Bool {
        let snapshotIndex = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.sensorID, $0) })
        var scratch: [UUID: Bool] = [:]
        let (matched, _) = await evaluateRootGroup(group, snapshotIndex: snapshotIndex, matchesOut: &scratch)
        return matched
    }

    // MARK: - Recursive Boolean Evaluator

    private func evaluateRootGroup(
        _ group: ConditionGroup,
        snapshotIndex: [String: SensorSnapshot],
        matchesOut: inout [UUID: Bool]
    ) async -> (matched: Bool, progressScore: Double) {
        var enabledChildResults: [Bool] = []

        for child in group.children {
            switch child {
            case .leaf(let cond):
                guard cond.enabled else { continue }
                let leafMatched = await evaluateLeaf(cond, snapshotIndex: snapshotIndex)
                matchesOut[cond.id] = leafMatched
                enabledChildResults.append(leafMatched)

            case .group(let sub):
                guard sub.hasEnabledConditions else { continue }
                let (subMatched, _) = await evaluateRootGroup(sub, snapshotIndex: snapshotIndex, matchesOut: &matchesOut)
                enabledChildResults.append(subMatched)
            }
        }

        guard !enabledChildResults.isEmpty else {
            matchesOut[group.id] = false
            return (false, 0.0)
        }

        let matched: Bool
        let progress: Double
        let trueCount = enabledChildResults.filter { $0 }.count
        let total = enabledChildResults.count

        switch group.combinator {
        case .all:
            matched = (trueCount == total)
            progress = matched ? 1.0 : min(0.95, Double(trueCount) / Double(total))
        case .any:
            matched = (trueCount > 0)
            progress = matched ? 1.0 : 0.0
        case .none:
            matched = (trueCount == 0)
            progress = matched ? 1.0 : 0.0
        }

        matchesOut[group.id] = matched
        return (matched, progress)
    }

    private func evaluateLeaf(
        _ cond: RuleCondition,
        snapshotIndex: [String: SensorSnapshot]
    ) async -> Bool {
        guard let snapshot = snapshotIndex[cond.sensorID] else {
            return false
        }
        // Match reading key exact first, then case-insensitively as a gentle fallback
        // (e.g. "SSID" vs "ssid" from older hand-entered rules).
        let reading = snapshot.readings.first(where: { $0.key == cond.readingKey })?.value
            ?? snapshot.readings.first(where: { $0.key.caseInsensitiveCompare(cond.readingKey) == .orderedSame })?.value

        // If a static sensor hasn't emitted this reading yet (e.g. Location waiting for GPS fix),
        // treat the condition as unresolved (false) rather than letting negation falsely match.
        guard let reading else {
            return false
        }

        guard let evaluator = await evaluatorRegistry.evaluator(for: cond.evaluatorID) else {
            return false
        }
        let rawMatch = evaluator.evaluate(
            reading: reading,
            operatorID: cond.operatorID,
            comparand: cond.comparand
        )
        return cond.negate ? !rawMatch : rawMatch
    }
}
