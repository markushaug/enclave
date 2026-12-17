import Foundation
import Combine
import EnclaveSDK

/// Observable data model that bridges the actor-based backend + YAML ConfigSyncManager to SwiftUI.
@MainActor
final class EnclaveStore: ObservableObject {

    // MARK: - Published state

    @Published var profiles: [Profile] = []
    @Published var rules: [Rule] = []
    @Published var places: [Place] = []
    @Published var profileActions: [ProfileAction] = []
    @Published var snapshots: [SensorSnapshot] = []
    @Published var actionTypes: [ActionTypeInfo] = []
    @Published var operators: [OperatorDescriptor] = []
    @Published var activeProfiles: [ActiveProfile] = []
    @Published var effectiveTrust: TrustLevel = .untrusted
    @Published var customNotificationRules: [NotificationRule] = AlertSettings.shared.customRules
    @Published var recentAlerts: [RecentAlertEvent] = []
    @Published var errorMessage: String?

    /// Live per-condition and per-group boolean match state from the last evaluation.
    @Published var ruleMatches: [UUID: Bool] = [:]

    /// Per-profile progress score (`1.0` when active, partial fraction when unmatched).
    @Published var profileConfidences: [UUID: Double] = [:]

    @Published var dynamicSensorIDs: Set<String> = []

    // MARK: - Internal

    let backend: Backend
    private var snapshotRefreshTask: Task<Void, Never>?

    init(backend: Backend) {
        self.backend = backend
    }

    // MARK: - Setup

    func setup() async {
        await backend.profileActivationManager.setOnChange { [weak self] active in
            Task { @MainActor [weak self] in
                self?.activeProfiles = active
                self?.effectiveTrust = EffectiveTrust.shared.trust
            }
        }

        EffectiveTrust.shared.addObserver { [weak self] _, to in
            Task { @MainActor [weak self] in
                self?.effectiveTrust = to
            }
        }

        await backend.ruleEngine.setOnEvaluated { [weak self] matches, confidences in
            Task { @MainActor [weak self] in
                self?.ruleMatches = matches
                self?.profileConfidences = confidences
            }
        }

        Notifier.addEventsObserver { [weak self] events in
            Task { @MainActor [weak self] in
                self?.recentAlerts = events
            }
        }

        backend.onExternalConfigReloaded = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.refresh()
            }
        }

        await refresh()
        startSnapshotRefresh()
    }

    // MARK: - Data refresh

    func refresh() async {
        do { profiles = try await backend.profileStore.list() }
        catch { errorMessage = error.localizedDescription }

        do { rules = try await backend.ruleStore.list() }
        catch { errorMessage = error.localizedDescription }

        do { places = try await backend.placeStore.list() }
        catch { errorMessage = error.localizedDescription }

        customNotificationRules = AlertSettings.shared.customRules
        effectiveTrust = EffectiveTrust.shared.trust
        actionTypes = await backend.actionRegistry.list()

        let evals = await backend.evaluatorRegistry.list()
        operators = evals.flatMap { $0.operators }

        let dynIDs = await backend.sensorCoordinator.dynamicSensorIDs()
        dynamicSensorIDs = Set(dynIDs)

        await refreshSnapshots()
        await refreshProfileActions()
    }

    func refreshSnapshots() async {
        snapshots = await backend.sensorCoordinator.allSnapshots()
    }

    func refreshProfileActions() async {
        do {
            var all: [ProfileAction] = []
            for p in profiles {
                let actions = try await backend.profileActionStore.list(forProfile: p.id)
                all += actions
            }
            profileActions = all
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startSnapshotRefresh() {
        snapshotRefreshTask?.cancel()
        snapshotRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                await self?.refreshSnapshots()
            }
        }
    }

    // MARK: - Profile & Boolean Condition Tree CRUD

    func createProfile(
        name: String,
        confidenceThreshold: Double = 1.0,
        exclusive: Bool = false,
        trustLevel: TrustLevel = .untrusted,
        conditionTree: ConditionGroup? = nil
    ) async -> Profile? {
        do {
            let p = try await backend.profileStore.create(
                name: name,
                parentID: nil,
                exclusive: exclusive,
                confidenceThreshold: confidenceThreshold,
                trustLevel: trustLevel,
                conditionTree: conditionTree ?? ConditionGroup(combinator: .all, children: [])
            )
            profiles.append(p)
            await backend.configSync.writeProfile(p)
            await backend.refreshDynamicSensorKeys()
            return p
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func updateProfile(
        _ profile: Profile,
        name: String,
        confidenceThreshold: Double = 1.0,
        exclusive: Bool,
        trustLevel: TrustLevel,
        conditionTree: ConditionGroup? = nil
    ) async {
        do {
            let updated = try await backend.profileStore.update(
                id: profile.id,
                name: name,
                parentID: profile.parentID,
                exclusive: exclusive,
                confidenceThreshold: confidenceThreshold,
                trustLevel: trustLevel,
                conditionTree: conditionTree ?? profile.conditionTree
            )
            if let idx = profiles.firstIndex(where: { $0.id == profile.id }) {
                profiles[idx] = updated
            }
            await backend.configSync.writeProfile(updated)
            await backend.refreshDynamicSensorKeys()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateProfileConditionTree(_ profile: Profile, tree: ConditionGroup) async {
        await updateProfile(
            profile,
            name: profile.name,
            confidenceThreshold: profile.confidenceThreshold,
            exclusive: profile.exclusive,
            trustLevel: profile.trustLevel,
            conditionTree: tree
        )
    }

    func deleteProfile(_ profile: Profile) async {
        do {
            try await backend.profileStore.delete(profile.id)
            await backend.configSync.removeProfileFile(id: profile.id, name: profile.name)
            await backend.profileActivationManager.setPinned(profile.id, pinned: false)
            profiles.removeAll { $0.id == profile.id }
            rules.removeAll { $0.profileID == profile.id }
            profileActions.removeAll { $0.profileID == profile.id }
            await backend.refreshDynamicSensorKeys()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func duplicateProfile(_ profile: Profile) async {
        do {
            let newName = "\(profile.name) (Copy)"
            let copiedTree = reseedIDs(in: conditionTree(for: profile))
            let newProfile = try await backend.profileStore.create(
                name: newName,
                parentID: profile.parentID,
                exclusive: profile.exclusive,
                confidenceThreshold: profile.confidenceThreshold,
                trustLevel: profile.trustLevel,
                conditionTree: copiedTree
            )
            profiles.append(newProfile)

            let existingActions = actions(for: profile.id)
            for a in existingActions {
                _ = try await backend.profileActionStore.create(
                    profileID: newProfile.id,
                    actionPluginID: a.actionPluginID,
                    trigger: a.trigger,
                    config: a.config,
                    minTrustLevel: a.minTrustLevel
                )
            }

            await backend.configSync.writeProfile(newProfile)
            await refresh()
            await backend.refreshDynamicSensorKeys()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reseedIDs(in group: ConditionGroup) -> ConditionGroup {
        ConditionGroup(
            id: UUID(),
            combinator: group.combinator,
            children: group.children.map { child in
                switch child {
                case .leaf(var c):
                    c.id = UUID()
                    return .leaf(c)
                case .group(let sub):
                    return .group(reseedIDs(in: sub))
                }
            }
        )
    }

    func togglePin(_ profile: Profile) async {
        await backend.profileActivationManager.togglePin(profile.id)
    }

    func setPinned(_ profile: Profile, pinned: Bool) async {
        await backend.profileActivationManager.setPinned(profile.id, pinned: pinned)
    }

    // MARK: - YAML Configuration-as-Code Helpers

    func conditionTree(for profile: Profile) -> ConditionGroup {
        if let tree = profile.conditionTree {
            return tree
        }
        return ConditionGroup.fromLegacyRules(rules(for: profile.id))
    }

    func profileYAML(for profile: Profile) -> String {
        ConfigCodeCodec.encodeProfile(
            profile,
            actions: actions(for: profile.id),
            fallbackRules: rules(for: profile.id)
        )
    }

    func profileFileURL(for profile: Profile) async -> URL {
        await backend.configSync.fileURL(for: profile)
    }

    func applyProfileYAML(_ yamlText: String, for profile: Profile) async throws -> Profile {
        let saved = try await backend.configSync.applyProfileYAML(yamlText, targetProfileID: profile.id)
        await refresh()
        await backend.refreshDynamicSensorKeys()
        return saved
    }

    func notificationsYAML() -> String {
        ConfigCodeCodec.encodeNotifications(AlertSettings.shared.toYAMLDocument())
    }

    var notificationsFileURL: URL {
        backend.configSync.notificationsFileURL
    }

    var configDirectoryURL: URL {
        backend.configSync.rootDirectoryURL
    }

    func applyNotificationsYAML(_ yamlText: String) async throws {
        try await backend.configSync.applyNotificationsYAML(yamlText)
        await refresh()
        await backend.refreshDynamicSensorKeys()
    }

    func syncNotificationsToYAML() {
        customNotificationRules = AlertSettings.shared.customRules
        Task {
            await backend.configSync.writeNotifications()
            await backend.refreshDynamicSensorKeys()
        }
    }

    func reloadConfigFromDisk() async {
        do {
            try await backend.configSync.reloadAllFromDisk()
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func exportConfigToDisk() async {
        await backend.configSync.exportAll()
    }

    // MARK: - Custom Notification Rules CRUD

    func saveCustomNotificationRule(_ rule: NotificationRule) {
        var current = AlertSettings.shared.customRules
        if let idx = current.firstIndex(where: { $0.id == rule.id }) {
            current[idx] = rule
        } else {
            current.append(rule)
        }
        AlertSettings.shared.customRules = current
        syncNotificationsToYAML()
    }

    func deleteCustomNotificationRule(_ rule: NotificationRule) {
        var current = AlertSettings.shared.customRules
        current.removeAll { $0.id == rule.id }
        AlertSettings.shared.customRules = current
        syncNotificationsToYAML()
    }

    func setCustomNotificationRuleEnabled(_ rule: NotificationRule, enabled: Bool) {
        var copy = rule
        copy.enabled = enabled
        saveCustomNotificationRule(copy)
    }

    func sendTestAlert(title: String, body: String, source: String = "Test") {
        let renderedTitle = NotificationTemplateEngine.render(title, snapshots: snapshots, trust: effectiveTrust)
        let renderedBody  = NotificationTemplateEngine.render(body, snapshots: snapshots, trust: effectiveTrust)
        Notifier.send(title: renderedTitle, body: renderedBody, source: source)
    }

    func clearRecentAlerts() {
        Notifier.clearRecentEvents()
    }

    // MARK: - ProfileAction CRUD

    func createProfileAction(
        profileID: UUID,
        actionPluginID: String,
        trigger: ActionTrigger,
        config: [String: String],
        minTrustLevel: TrustLevel = .untrusted
    ) async {
        do {
            let a = try await backend.profileActionStore.create(
                profileID: profileID, actionPluginID: actionPluginID,
                trigger: trigger, config: config, minTrustLevel: minTrustLevel
            )
            profileActions.append(a)
            if let p = profiles.first(where: { $0.id == profileID }) {
                await backend.configSync.writeProfile(p)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteProfileAction(_ action: ProfileAction) async {
        do {
            try await backend.profileActionStore.delete(action.id)
            profileActions.removeAll { $0.id == action.id }
            if let p = profiles.first(where: { $0.id == action.profileID }) {
                await backend.configSync.writeProfile(p)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setProfileActionEnabled(_ action: ProfileAction, enabled: Bool) async {
        do {
            let updated = try await backend.profileActionStore.update(
                id: action.id, actionPluginID: action.actionPluginID,
                trigger: action.trigger, config: action.config,
                minTrustLevel: action.minTrustLevel, enabled: enabled
            )
            if let idx = profileActions.firstIndex(where: { $0.id == action.id }) {
                profileActions[idx] = updated
            }
            if let p = profiles.first(where: { $0.id == action.profileID }) {
                await backend.configSync.writeProfile(p)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateProfileAction(
        _ action: ProfileAction,
        actionPluginID: String? = nil,
        trigger: ActionTrigger,
        config: [String: String],
        minTrustLevel: TrustLevel
    ) async {
        do {
            let updated = try await backend.profileActionStore.update(
                id: action.id, actionPluginID: actionPluginID ?? action.actionPluginID,
                trigger: trigger, config: config, minTrustLevel: minTrustLevel,
                enabled: action.enabled
            )
            if let idx = profileActions.firstIndex(where: { $0.id == action.id }) {
                profileActions[idx] = updated
            }
            if let p = profiles.first(where: { $0.id == action.profileID }) {
                await backend.configSync.writeProfile(p)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func runProfileAction(_ action: ProfileAction) async {
        guard let profile = profiles.first(where: { $0.id == action.profileID }) else { return }
        guard let plugin = await backend.actionRegistry.plugin(for: action.actionPluginID) else {
            errorMessage = "Action plugin '\(action.actionPluginID)' is not available."
            return
        }
        do {
            try await plugin.execute(trigger: action.trigger, profile: profile, config: action.config)
            try? await backend.profileActionStore.recordTriggered(action.id)
            await refreshProfileActions()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Place CRUD

    func createPlace(name: String, latitude: Double, longitude: Double, radiusMetres: Double) async {
        do {
            let p = try await backend.placeStore.create(
                name: name, latitude: latitude, longitude: longitude, radiusMetres: radiusMetres
            )
            places.append(p)
            places.sort { $0.name < $1.name }
            await backend.configSync.writePlaces()
            await backend.sensorCoordinator.refreshAllSensors()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updatePlace(_ p: Place, name: String, latitude: Double, longitude: Double, radiusMetres: Double) async {
        do {
            let updated = try await backend.placeStore.update(
                id: p.id, name: name, latitude: latitude, longitude: longitude, radiusMetres: radiusMetres
            )
            if let idx = places.firstIndex(where: { $0.id == p.id }) {
                places[idx] = updated
                places.sort { $0.name < $1.name }
            }
            await backend.configSync.writePlaces()
            await backend.sensorCoordinator.refreshAllSensors()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deletePlace(_ p: Place) async {
        do {
            try await backend.placeStore.delete(p.id)
            places.removeAll { $0.id == p.id }
            await backend.configSync.writePlaces()
            await backend.sensorCoordinator.refreshAllSensors()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Derived helpers

    func rules(for profileID: UUID) -> [Rule] {
        rules.filter { $0.profileID == profileID }.sorted { $0.createdAt < $1.createdAt }
    }

    func actions(for profileID: UUID) -> [ProfileAction] {
        profileActions.filter { $0.profileID == profileID }.sorted { $0.createdAt < $1.createdAt }
    }

    func isActive(_ profileID: UUID) -> Bool {
        activeProfiles.contains { $0.profile.id == profileID }
    }

    func isPinned(_ profileID: UUID) -> Bool {
        activeProfiles.first { $0.profile.id == profileID }?.isPinned ?? false
    }

    func confidence(for profileID: UUID) -> Double? {
        activeProfiles.first { $0.profile.id == profileID }?.confidence
    }

    func currentConfidence(for profileID: UUID) -> Double {
        profileConfidences[profileID] ?? 0.0
    }

    func actionType(for id: String) -> ActionTypeInfo? {
        actionTypes.first { $0.id == id }
    }

    func snapshot(for sensorID: String) -> SensorSnapshot? {
        snapshots.first { $0.sensorID == sensorID }
    }

    /// Current live reading value for `(sensorID, readingKey)`.
    func liveReadingValue(sensorID: String, readingKey: String) -> ObservationValue? {
        guard let snap = snapshot(for: sensorID) else { return nil }
        return snap.readings.first(where: { $0.key == readingKey })?.value
            ?? snap.readings.first(where: { $0.key.caseInsensitiveCompare(readingKey) == .orderedSame })?.value
    }

    func valueType(_ value: ObservationValue) -> String {
        switch value {
        case .string:  return "string"
        case .boolean: return "boolean"
        case .number:  return "number"
        case .strings: return "strings"
        }
    }

    func operators(for valueType: String) -> [OperatorDescriptor] {
        operators.filter { $0.applicableTypes.contains(valueType) }
    }
}
