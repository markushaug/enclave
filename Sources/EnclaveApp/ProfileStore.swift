import Foundation
import GRDB
import EnclaveSDK

/// Persists profiles (including their boolean `ConditionGroup` tree) to SQLite via GRDB.
actor ProfileStore {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    // MARK: - CRUD

    func create(
        id: UUID = UUID(),
        name: String,
        parentID: UUID?,
        exclusive: Bool,
        confidenceThreshold: Double = 1.0,
        trustLevel: TrustLevel = .untrusted,
        conditionTree: ConditionGroup? = nil
    ) async throws -> Profile {
        try await assertNameAvailable(name, excludingID: nil)
        let profile = Profile(
            id: id,
            name: name,
            parentID: parentID,
            exclusive: exclusive,
            confidenceThreshold: confidenceThreshold,
            trustLevel: trustLevel,
            conditionTree: conditionTree ?? ConditionGroup(combinator: .all, children: [])
        )
        let record = ProfileRecord(profile)
        try await db.dbQueue.write { db in try record.insert(db) }
        log("Profile created: \(profile.id) \"\(profile.name)\" trust=\(trustLevel.rawValue)", EnclaveLogger.profiles)
        return profile
    }

    func get(_ id: UUID) async throws -> Profile {
        guard let record = try await db.dbQueue.read({ db in
            try ProfileRecord.fetchOne(db, key: id.uuidString)
        }) else {
            throw EnclaveError.profileNotFound(id)
        }
        return record.toProfile()
    }

    func update(
        id: UUID,
        name: String,
        parentID: UUID?,
        exclusive: Bool,
        confidenceThreshold: Double,
        trustLevel: TrustLevel,
        conditionTree: ConditionGroup? = nil
    ) async throws -> Profile {
        try await assertNameAvailable(name, excludingID: id)
        let existing = try await get(id)
        let updated = Profile(
            id: existing.id,
            name: name,
            parentID: parentID,
            exclusive: exclusive,
            confidenceThreshold: confidenceThreshold,
            trustLevel: trustLevel,
            conditionTree: conditionTree ?? existing.conditionTree,
            createdAt: existing.createdAt,
            updatedAt: Date(),
            lastActivatedAt: existing.lastActivatedAt,
            lastDeactivatedAt: existing.lastDeactivatedAt
        )
        let record = ProfileRecord(updated)
        try await db.dbQueue.write { db in
            try record.update(db)
        }
        log("Profile updated: \(id) \"\(updated.name)\" trust=\(trustLevel.rawValue)", EnclaveLogger.profiles)
        return updated
    }

    func delete(_ id: UUID) async throws {
        try await db.dbQueue.write { db in
            guard try ProfileRecord.fetchOne(db, key: id.uuidString) != nil else {
                throw EnclaveError.profileNotFound(id)
            }
            try ProfileRecord.deleteOne(db, key: id.uuidString)
        }
        log("Profile deleted: \(id)", EnclaveLogger.profiles)
    }

    func findByName(_ name: String) async throws -> Profile? {
        guard let record = try await db.dbQueue.read({ db in
            try ProfileRecord
                .filter(Column("name") == name)
                .fetchOne(db)
        }) else { return nil }
        return record.toProfile()
    }

    func list() async throws -> [Profile] {
        let records = try await db.dbQueue.read { db in
            try ProfileRecord
                .order(Column("createdAt"))
                .fetchAll(db)
        }
        return records.map { $0.toProfile() }
    }

    // MARK: - Transition timestamps

    func recordActivation(_ id: UUID) async throws {
        let ts = ISO8601DateFormatter().string(from: Date())
        try await db.dbQueue.write { db in
            try db.execute(
                sql: "UPDATE profiles SET lastActivatedAt = ? WHERE id = ?",
                arguments: [ts, id.uuidString]
            )
        }
    }

    func recordDeactivation(_ id: UUID) async throws {
        let ts = ISO8601DateFormatter().string(from: Date())
        try await db.dbQueue.write { db in
            try db.execute(
                sql: "UPDATE profiles SET lastDeactivatedAt = ? WHERE id = ?",
                arguments: [ts, id.uuidString]
            )
        }
    }

    // MARK: - Private helpers

    private func assertNameAvailable(_ name: String, excludingID: UUID?) async throws {
        if let existing = try await findByName(name), existing.id != excludingID {
            throw EnclaveError.invalidData("A profile named '\(name)' already exists.")
        }
    }
}

// MARK: - Record type

private struct ProfileRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "profiles"

    var id: String
    var name: String
    var parentId: String?
    var exclusive: Bool
    var confidenceThreshold: Double
    var trustLevel: String
    var conditionTreeJson: String?
    var createdAt: String
    var updatedAt: String
    var lastActivatedAt: String?
    var lastDeactivatedAt: String?

    private static let iso = ISO8601DateFormatter()

    init(_ profile: Profile) {
        id = profile.id.uuidString
        name = profile.name
        parentId = profile.parentID?.uuidString
        exclusive = profile.exclusive
        confidenceThreshold = profile.confidenceThreshold
        trustLevel = profile.trustLevel.rawValue
        if let tree = profile.conditionTree,
           let data = try? JSONEncoder().encode(tree) {
            conditionTreeJson = String(data: data, encoding: .utf8)
        } else {
            conditionTreeJson = nil
        }
        createdAt = Self.iso.string(from: profile.createdAt)
        updatedAt = Self.iso.string(from: profile.updatedAt)
        lastActivatedAt   = profile.lastActivatedAt.map   { Self.iso.string(from: $0) }
        lastDeactivatedAt = profile.lastDeactivatedAt.map { Self.iso.string(from: $0) }
    }

    func toProfile() -> Profile {
        let decodedTree: ConditionGroup?
        if let json = conditionTreeJson,
           let data = json.data(using: .utf8) {
            decodedTree = try? JSONDecoder().decode(ConditionGroup.self, from: data)
        } else {
            decodedTree = nil
        }
        return Profile(
            id: UUID(uuidString: id)!,
            name: name,
            parentID: parentId.flatMap(UUID.init(uuidString:)),
            exclusive: exclusive,
            confidenceThreshold: confidenceThreshold,
            trustLevel: TrustLevel.parseLegacy(trustLevel),
            conditionTree: decodedTree,
            createdAt: Self.iso.date(from: createdAt) ?? Date(),
            updatedAt: Self.iso.date(from: updatedAt) ?? Date(),
            lastActivatedAt:   lastActivatedAt.flatMap   { Self.iso.date(from: $0) },
            lastDeactivatedAt: lastDeactivatedAt.flatMap { Self.iso.date(from: $0) }
        )
    }
}
