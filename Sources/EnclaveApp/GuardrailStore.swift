import Foundation
import GRDB
import EnclaveSDK

/// Persists guardrails to SQLite via GRDB.
///
/// Schema-v9 shape: no sensor/reading/operator columns. A guardrail is just
/// `(trigger, action)`. See `Guardrail` in EnclaveSDK for semantics.
actor GuardrailStore {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    // MARK: - CRUD

    func create(
        name: String,
        trigger: GuardrailTrigger,
        actionPluginID: String,
        actionConfig: [String: String] = [:]
    ) async throws -> Guardrail {
        let g = Guardrail(
            name: name,
            trigger: trigger,
            actionPluginID: actionPluginID,
            actionConfig: actionConfig
        )
        let record = try GuardrailRecord(g)
        try await db.dbQueue.write { db in try record.insert(db) }
        log("Guardrail created: \(g.id) \"\(g.name)\" trigger=\(trigger.rawValue)", EnclaveLogger.rules)
        return g
    }

    func get(_ id: UUID) async throws -> Guardrail {
        guard let record = try await db.dbQueue.read({ db in
            try GuardrailRecord.fetchOne(db, key: id.uuidString)
        }) else {
            throw EnclaveError.invalidData("Guardrail not found: \(id)")
        }
        return try record.toGuardrail()
    }

    func update(
        id: UUID,
        name: String,
        trigger: GuardrailTrigger,
        actionPluginID: String,
        actionConfig: [String: String],
        enabled: Bool
    ) async throws -> Guardrail {
        let existing = try await get(id)
        let updated = Guardrail(
            id: existing.id,
            name: name,
            trigger: trigger,
            actionPluginID: actionPluginID,
            actionConfig: actionConfig,
            enabled: enabled,
            createdAt: existing.createdAt,
            updatedAt: Date(),
            lastTriggeredAt: existing.lastTriggeredAt
        )
        let record = try GuardrailRecord(updated)
        try await db.dbQueue.write { db in try record.update(db) }
        log("Guardrail updated: \(id)", EnclaveLogger.rules)
        return updated
    }

    func delete(_ id: UUID) async throws {
        try await db.dbQueue.write { db in
            guard try GuardrailRecord.fetchOne(db, key: id.uuidString) != nil else {
                throw EnclaveError.invalidData("Guardrail not found: \(id)")
            }
            try GuardrailRecord.deleteOne(db, key: id.uuidString)
        }
        log("Guardrail deleted: \(id)", EnclaveLogger.rules)
    }

    func list() async throws -> [Guardrail] {
        let records = try await db.dbQueue.read { db in
            try GuardrailRecord.order(Column("createdAt")).fetchAll(db)
        }
        return try records.map { try $0.toGuardrail() }
    }

    func recordTriggered(_ id: UUID) async throws {
        let ts = ISO8601DateFormatter().string(from: Date())
        try await db.dbQueue.write { db in
            try db.execute(
                sql: "UPDATE guardrails SET lastTriggeredAt = ? WHERE id = ?",
                arguments: [ts, id.uuidString]
            )
        }
    }
}

// MARK: - Record

private struct GuardrailRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "guardrails"

    var id: String
    var name: String
    var trigger: String
    var actionPluginId: String
    var actionConfig: String       // JSON-encoded [String: String]
    var enabled: Bool
    var createdAt: String
    var updatedAt: String
    var lastTriggeredAt: String?

    private static let iso = ISO8601DateFormatter()
    private static let jsonEncoder = JSONEncoder()
    private static let jsonDecoder = JSONDecoder()

    init(_ g: Guardrail) throws {
        id             = g.id.uuidString
        name           = g.name
        trigger        = g.trigger.rawValue
        actionPluginId = g.actionPluginID
        let cfgData    = try Self.jsonEncoder.encode(g.actionConfig)
        actionConfig   = String(data: cfgData, encoding: .utf8) ?? "{}"
        enabled        = g.enabled
        createdAt      = Self.iso.string(from: g.createdAt)
        updatedAt      = Self.iso.string(from: g.updatedAt)
        lastTriggeredAt = g.lastTriggeredAt.map { Self.iso.string(from: $0) }
    }

    func toGuardrail() throws -> Guardrail {
        guard let trig = GuardrailTrigger(rawValue: trigger) else {
            throw EnclaveError.invalidData("Unknown guardrail trigger: \(trigger)")
        }
        let cfgData = actionConfig.data(using: .utf8) ?? Data()
        let cfg     = (try? Self.jsonDecoder.decode([String: String].self, from: cfgData)) ?? [:]
        return Guardrail(
            id: UUID(uuidString: id)!,
            name: name,
            trigger: trig,
            actionPluginID: actionPluginId,
            actionConfig: cfg,
            enabled: enabled,
            createdAt: Self.iso.date(from: createdAt) ?? Date(),
            updatedAt: Self.iso.date(from: updatedAt) ?? Date(),
            lastTriggeredAt: lastTriggeredAt.flatMap { Self.iso.date(from: $0) }
        )
    }
}
