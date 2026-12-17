import Foundation
import EnclaveSDK

/// Two-way Configuration-as-Code manager for Enclave.
///
/// Mirrors profiles (`~/.config/enclave/profiles/<slug>.yaml`), named places
/// (`places.yaml`), and watchdog + custom notification rules (`notifications.yaml`)
/// as clean human-editable YAML files on disk, and hot-reloads external edits
/// from editors, scripts, or Git checkouts.
actor ConfigSyncManager {

    private let profileStore: ProfileStore
    private let ruleStore: RuleStore
    private let placeStore: PlaceStore
    private let actionStore: ProfileActionStore

    private var profileFilesByID: [UUID: URL] = [:]
    private var knownContents: [String: String] = [:]
    private var watchTask: Task<Void, Never>?

    var onExternalReload: (@Sendable () async -> Void)?

    init(
        profileStore: ProfileStore,
        ruleStore: RuleStore,
        placeStore: PlaceStore,
        actionStore: ProfileActionStore
    ) {
        self.profileStore = profileStore
        self.ruleStore    = ruleStore
        self.placeStore   = placeStore
        self.actionStore  = actionStore
    }

    func setOnExternalReload(_ callback: @escaping @Sendable () async -> Void) {
        onExternalReload = callback
    }

    // MARK: - Paths

    nonisolated var rootDirectoryURL: URL {
        AlertSettings.shared.configDirectoryURL
    }

    nonisolated var profilesDirectoryURL: URL {
        rootDirectoryURL.appendingPathComponent("profiles", isDirectory: true)
    }

    nonisolated var placesFileURL: URL {
        rootDirectoryURL.appendingPathComponent("places.yaml", isDirectory: false)
    }

    nonisolated var notificationsFileURL: URL {
        rootDirectoryURL.appendingPathComponent("notifications.yaml", isDirectory: false)
    }

    func fileURL(for profile: Profile) -> URL {
        if let tracked = profileFilesByID[profile.id] {
            return tracked
        }
        let slug = ConfigCodeCodec.slugify(profile.name)
        return profilesDirectoryURL.appendingPathComponent("\(slug).yaml")
    }

    // MARK: - Bootstrap & File Watcher

    func bootstrap() async {
        ensureDirectories()

        let fm = FileManager.default
        let existingProfileYAMLs = listYAMLFiles(in: profilesDirectoryURL)

        if existingProfileYAMLs.isEmpty {
            await exportAllProfiles()
        } else {
            await importProfileFiles(existingProfileYAMLs)
            // Also export any DB profiles that don't yet have a file on disk
            await exportAllProfiles()
        }

        if fm.fileExists(atPath: placesFileURL.path) {
            await importPlacesFileIfValid()
        } else {
            await writePlaces()
        }

        if fm.fileExists(atPath: notificationsFileURL.path) {
            await importNotificationsFileIfValid()
        } else {
            writeNotifications()
        }

        startWatching()
        log("Config-as-Code active at \(rootDirectoryURL.path)", EnclaveLogger.setup)
    }

    func reloadAllFromDisk() async throws {
        ensureDirectories()
        let files = listYAMLFiles(in: profilesDirectoryURL)
        if !files.isEmpty {
            await importProfileFiles(files, removeMissingFromDB: true)
        }
        if FileManager.default.fileExists(atPath: placesFileURL.path) {
            await importPlacesFileIfValid()
        }
        if FileManager.default.fileExists(atPath: notificationsFileURL.path) {
            await importNotificationsFileIfValid()
        }
        await onExternalReload?()
    }

    func exportAll() async {
        ensureDirectories()
        await exportAllProfiles()
        await writePlaces()
        writeNotifications()
    }

    // MARK: - Write Single Entities (GUI / CLI → Disk)

    func writeProfile(_ profile: Profile) async {
        ensureDirectories()
        let actions = (try? await actionStore.list(forProfile: profile.id)) ?? []
        let legacyRules = (try? await ruleStore.list(forProfile: profile.id)) ?? []
        let yaml = ConfigCodeCodec.encodeProfile(profile, actions: actions, fallbackRules: legacyRules)

        let slug = ConfigCodeCodec.slugify(profile.name)
        var candidate = profilesDirectoryURL.appendingPathComponent("\(slug).yaml")

        // Avoid colliding with another profile that happens to slugify identically
        if let owner = profileFilesByID.first(where: { $0.key != profile.id && $0.value.standardizedFileURL == candidate.standardizedFileURL }) {
            _ = owner
            let shortID = String(profile.id.uuidString.prefix(8)).lowercased()
            candidate = profilesDirectoryURL.appendingPathComponent("\(slug)-\(shortID).yaml")
        }

        // Remove previous file if profile was renamed
        if let oldURL = profileFilesByID[profile.id],
           oldURL.standardizedFileURL != candidate.standardizedFileURL {
            try? FileManager.default.removeItem(at: oldURL)
            knownContents.removeValue(forKey: oldURL.standardizedFileURL.path)
        }

        do {
            try yaml.write(to: candidate, atomically: true, encoding: .utf8)
            profileFilesByID[profile.id] = candidate
            knownContents[candidate.standardizedFileURL.path] = yaml
        } catch {
            logError("Failed to write profile YAML \(candidate.path): \(error)", EnclaveLogger.profiles)
        }
    }

    func removeProfileFile(id: UUID, name: String) {
        let url = profileFilesByID[id] ?? profilesDirectoryURL.appendingPathComponent("\(ConfigCodeCodec.slugify(name)).yaml")
        try? FileManager.default.removeItem(at: url)
        profileFilesByID.removeValue(forKey: id)
        knownContents.removeValue(forKey: url.standardizedFileURL.path)
    }

    func writePlaces() async {
        ensureDirectories()
        guard let places = try? await placeStore.list() else { return }
        let yaml = ConfigCodeCodec.encodePlaces(places)
        do {
            try yaml.write(to: placesFileURL, atomically: true, encoding: .utf8)
            knownContents[placesFileURL.standardizedFileURL.path] = yaml
        } catch {
            logError("Failed to write places.yaml: \(error)", EnclaveLogger.setup)
        }
    }

    func writeNotifications() {
        ensureDirectories()
        let doc = AlertSettings.shared.toYAMLDocument()
        let yaml = ConfigCodeCodec.encodeNotifications(doc)
        do {
            try yaml.write(to: notificationsFileURL, atomically: true, encoding: .utf8)
            knownContents[notificationsFileURL.standardizedFileURL.path] = yaml
        } catch {
            logError("Failed to write notifications.yaml: \(error)", EnclaveLogger.setup)
        }
    }

    // MARK: - In-App Code Editor Apply (YAML → Store + Disk)

    func applyProfileYAML(_ yamlText: String, targetProfileID: UUID?) async throws -> Profile {
        let bundle = try ConfigCodeCodec.decodeProfile(yamlText)
        let saved = try await upsertProfile(from: bundle, forcedID: targetProfileID)
        await writeProfile(saved)
        await onExternalReload?()
        return saved
    }

    func applyNotificationsYAML(_ yamlText: String) async throws {
        let doc = try ConfigCodeCodec.decodeNotifications(yamlText)
        AlertSettings.shared.applyYAMLDocument(doc)
        writeNotifications()
        await onExternalReload?()
    }

    // MARK: - Internal Import & Export

    private func exportAllProfiles() async {
        guard let profiles = try? await profileStore.list() else { return }
        for profile in profiles {
            await writeProfile(profile)
        }
    }

    private func importProfileFiles(_ files: [URL], removeMissingFromDB: Bool = false) async {
        var importedIDs: Set<UUID> = []

        for fileURL in files {
            let stdPath = fileURL.standardizedFileURL.path
            guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
            do {
                let bundle = try ConfigCodeCodec.decodeProfile(text)
                let saved = try await upsertProfile(from: bundle, forcedID: nil)
                importedIDs.insert(saved.id)
                profileFilesByID[saved.id] = fileURL
                knownContents[stdPath] = text
            } catch {
                logError("Skipping invalid profile YAML \(fileURL.lastPathComponent): \(error.localizedDescription)", EnclaveLogger.profiles)
                // Record content anyway so we don't spam error logs every 2.5s until edited again
                knownContents[stdPath] = text
            }
        }

        if removeMissingFromDB, let allDB = try? await profileStore.list() {
            for p in allDB where !importedIDs.contains(p.id) {
                try? await profileStore.delete(p.id)
                profileFilesByID.removeValue(forKey: p.id)
            }
        }
    }

    private func upsertProfile(from bundle: ProfileYAMLBundle, forcedID: UUID?) async throws -> Profile {
        let targetID = forcedID ?? bundle.id
        var existing: Profile?
        if let targetID {
            existing = try? await profileStore.get(targetID)
        }
        if existing == nil {
            existing = try? await profileStore.findByName(bundle.name)
        }

        let saved: Profile
        if let existing {
            saved = try await profileStore.update(
                id: existing.id,
                name: bundle.name,
                parentID: existing.parentID,
                exclusive: bundle.exclusive,
                confidenceThreshold: 1.0,
                trustLevel: bundle.trustLevel,
                conditionTree: bundle.when
            )
        } else {
            saved = try await profileStore.create(
                id: targetID ?? UUID(),
                name: bundle.name,
                parentID: nil,
                exclusive: bundle.exclusive,
                confidenceThreshold: 1.0,
                trustLevel: bundle.trustLevel,
                conditionTree: bundle.when
            )
        }

        // Replace actions for this profile with the YAML's action list
        let oldActions = (try? await actionStore.list(forProfile: saved.id)) ?? []
        for old in oldActions {
            try? await actionStore.delete(old.id)
        }
        for draft in bundle.actions {
            let created = try await actionStore.create(
                profileID: saved.id,
                actionPluginID: draft.actionPluginID,
                trigger: draft.trigger,
                config: draft.config,
                minTrustLevel: draft.minTrustLevel
            )
            if !draft.enabled {
                _ = try? await actionStore.update(
                    id: created.id,
                    actionPluginID: created.actionPluginID,
                    trigger: created.trigger,
                    config: created.config,
                    minTrustLevel: created.minTrustLevel,
                    enabled: false
                )
            }
        }

        return saved
    }

    private func importPlacesFileIfValid() async {
        let stdPath = placesFileURL.standardizedFileURL.path
        guard let text = try? String(contentsOf: placesFileURL, encoding: .utf8) else { return }
        knownContents[stdPath] = text
        guard let parsed = try? ConfigCodeCodec.decodePlaces(text) else { return }
        let existing = (try? await placeStore.list()) ?? []
        let byName = Dictionary(uniqueKeysWithValues: existing.map { ($0.name, $0) })
        let incomingNames = Set(parsed.map(\.name))

        for item in parsed {
            if let old = byName[item.name] {
                _ = try? await placeStore.update(
                    id: old.id,
                    name: item.name,
                    latitude: item.latitude,
                    longitude: item.longitude,
                    radiusMetres: item.radiusMetres
                )
            } else {
                _ = try? await placeStore.create(
                    name: item.name,
                    latitude: item.latitude,
                    longitude: item.longitude,
                    radiusMetres: item.radiusMetres
                )
            }
        }
        for old in existing where !incomingNames.contains(old.name) {
            try? await placeStore.delete(old.id)
        }
    }

    private func importNotificationsFileIfValid() async {
        let stdPath = notificationsFileURL.standardizedFileURL.path
        guard let text = try? String(contentsOf: notificationsFileURL, encoding: .utf8) else { return }
        knownContents[stdPath] = text
        if let doc = try? ConfigCodeCodec.decodeNotifications(text) {
            AlertSettings.shared.applyYAMLDocument(doc)
        }
    }

    // MARK: - External File Watcher (handles atomic editor saves & git pull)

    private func startWatching() {
        watchTask?.cancel()
        watchTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled else { return }
                await self.pollExternalChanges()
            }
        }
    }

    private func pollExternalChanges() async {
        var changed = false

        // 1. Check profile YAML files (additions, edits, deletions)
        let diskFiles = listYAMLFiles(in: profilesDirectoryURL)
        let diskPaths = Set(diskFiles.map { $0.standardizedFileURL.path })

        // Detect deleted profile YAML files
        for (pid, trackedURL) in profileFilesByID {
            let stdPath = trackedURL.standardizedFileURL.path
            if !diskPaths.contains(stdPath) {
                try? await profileStore.delete(pid)
                profileFilesByID.removeValue(forKey: pid)
                knownContents.removeValue(forKey: stdPath)
                changed = true
            }
        }

        // Detect added or modified profile YAML files
        var modifiedProfileURLs: [URL] = []
        for fileURL in diskFiles {
            let stdPath = fileURL.standardizedFileURL.path
            guard let diskText = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
            if knownContents[stdPath] != diskText {
                modifiedProfileURLs.append(fileURL)
            }
        }
        if !modifiedProfileURLs.isEmpty {
            await importProfileFiles(modifiedProfileURLs)
            changed = true
        }

        // 2. Check places.yaml
        let placesPath = placesFileURL.standardizedFileURL.path
        if let diskPlaces = try? String(contentsOf: placesFileURL, encoding: .utf8),
           knownContents[placesPath] != diskPlaces {
            await importPlacesFileIfValid()
            changed = true
        }

        // 3. Check notifications.yaml
        let notifPath = notificationsFileURL.standardizedFileURL.path
        if let diskNotif = try? String(contentsOf: notificationsFileURL, encoding: .utf8),
           knownContents[notifPath] != diskNotif {
            await importNotificationsFileIfValid()
            changed = true
        }

        if changed {
            log("Hot-reloaded external YAML configuration changes", EnclaveLogger.setup)
            await onExternalReload?()
        }
    }

    // MARK: - Filesystem Helpers

    private func ensureDirectories() {
        try? FileManager.default.createDirectory(
            at: profilesDirectoryURL,
            withIntermediateDirectories: true
        )
    }

    private func listYAMLFiles(in dir: URL) -> [URL] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return items
            .filter {
                let ext = $0.pathExtension.lowercased()
                return ext == "yaml" || ext == "yml"
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
