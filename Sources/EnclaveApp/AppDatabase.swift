import Foundation
import GRDB
import EnclaveSDK

/// Owns the SQLite database connection and runs schema migrations.
///
/// The database file lives in ~/Library/Application Support/Enclave/enclave.db
/// (or inside the sandbox container when the app is sandboxed — FileManager
/// resolves the correct path automatically in both cases).
///
/// On first run the factory looks for a legacy ControlPlane database at the old
/// path and imports it, rewriting stale plugin identifiers as part of the copy.
/// The original file is left in place so users can revert.
///
/// Pass this to any store that needs database access. A single shared instance
/// is created by Backend at startup and kept alive for the process lifetime.
final class AppDatabase {
    let dbQueue: DatabaseQueue

    // MARK: - Factory

    static func openShared() throws -> AppDatabase {
        let dir = try appSupportDirectory()
        let dbURL = dir.appendingPathComponent("enclave.db")

        // First-run import from legacy ~/Library/Application Support/ControlPlane/controlplane.db.
        // Rewrites plugin IDs from com.controlplane.* to com.mhds.enclave.* so existing rules
        // continue to match sensors after the rebrand.
        try migrateLegacyDatabaseIfNeeded(to: dbURL)

        var config = Configuration()
        // WAL mode: readers don't block writers and vice-versa.
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA journal_mode=WAL")
            try db.execute(sql: "PRAGMA foreign_keys=ON")
        }

        let queue = try DatabaseQueue(path: dbURL.path, configuration: config)
        let appDB = AppDatabase(queue)
        try appDB.runMigrations()
        log("Database open: \(dbURL.path)", EnclaveLogger.setup)
        return appDB
    }

    // MARK: - Private init

    private init(_ queue: DatabaseQueue) {
        self.dbQueue = queue
    }

    // MARK: - Migrations

    private func runMigrations() throws {
        var migrator = DatabaseMigrator()

        // Note: we deliberately do NOT set `eraseDatabaseOnSchemaChange` even in
        // DEBUG builds. It would wipe imported legacy data whenever we register
        // a new migration, defeating the point of `migrateLegacyDatabaseIfNeeded`.
        // Use `make clean` or delete ~/Library/Application Support/Enclave/ by
        // hand if you actually want a fresh DB.

        migrator.registerMigration("v1_profiles") { db in
            try db.create(table: "profiles") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("parentId", .text)
                t.column("exclusive", .boolean).notNull().defaults(to: false)
                // Stored as ISO8601 text for readability and portability.
                t.column("createdAt", .text).notNull()
                t.column("updatedAt", .text).notNull()
            }
        }

        migrator.registerMigration("v2_rules") { db in
            try db.alter(table: "profiles") { t in
                t.add(column: "confidenceThreshold", .double).notNull().defaults(to: 1.0)
            }
            try db.create(table: "rules") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("profileId", .text).notNull()
                    .references("profiles", onDelete: .cascade)
                t.column("sensorId", .text).notNull()
                t.column("readingKey", .text).notNull()
                t.column("operatorId", .text).notNull()
                // comparand is split into type + value to allow indexed queries later.
                t.column("comparandType", .text).notNull()
                t.column("comparandValue", .text).notNull()
                t.column("evaluatorId", .text).notNull()
                    .defaults(to: "com.mhds.enclave.evaluator.basic")
                t.column("weight", .double).notNull().defaults(to: 1.0)
                t.column("enabled", .boolean).notNull().defaults(to: true)
                t.column("createdAt", .text).notNull()
                t.column("updatedAt", .text).notNull()
            }
        }

        migrator.registerMigration("v3_profile_actions") { db in
            try db.create(table: "profileActions") { t in
                t.column("id", .text).primaryKey()
                t.column("profileId", .text).notNull()
                    .references("profiles", onDelete: .cascade)
                t.column("actionPluginId", .text).notNull()
                // "onActivate" or "onDeactivate"
                t.column("trigger", .text).notNull()
                // JSON-encoded [String: String] config dictionary
                t.column("config", .text).notNull().defaults(to: "{}")
                t.column("enabled", .boolean).notNull().defaults(to: true)
                t.column("createdAt", .text).notNull()
                t.column("updatedAt", .text).notNull()
            }
        }

        migrator.registerMigration("v4_unique_profile_names") { db in
            // SQLite can't ADD UNIQUE via ALTER TABLE; create a unique index instead.
            // The index enforces the constraint and also speeds up name lookups.
            try db.create(index: "idx_profiles_name",
                          on: "profiles",
                          columns: ["name"],
                          unique: true)
        }

        migrator.registerMigration("v5_transition_timestamps") { db in
            // Track when each profile last activated / deactivated.
            try db.alter(table: "profiles") { t in
                t.add(column: "lastActivatedAt",   .text)
                t.add(column: "lastDeactivatedAt", .text)
            }
            // Track when each action was last triggered.
            try db.alter(table: "profileActions") { t in
                t.add(column: "lastTriggeredAt", .text)
            }
        }

        migrator.registerMigration("v6_rule_negation") { db in
            // Add the negate flag to existing rules; defaults to false (no change in behaviour).
            try db.alter(table: "rules") { t in
                t.add(column: "negate", .boolean).notNull().defaults(to: false)
            }
        }

        migrator.registerMigration("v7_trust_zones") { db in
            // Every profile carries a user-declared trust classification.
            // Legacy default was "unknown"; v9 collapses that to "untrusted".
            try db.alter(table: "profiles") { t in
                t.add(column: "trustLevel", .text).notNull().defaults(to: "untrusted")
            }
            // Actions can require a minimum trust level to run.
            try db.alter(table: "profileActions") { t in
                t.add(column: "minTrustLevel", .text).notNull().defaults(to: "untrusted")
            }
        }

        migrator.registerMigration("v8_guardrails_transition") { db in
            // Trust-transition guardrails: no sensor/reading columns. A guardrail
            // fires when EffectiveTrust flips to the given target trust level.
            try db.create(table: "guardrails") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                // "becomesTrusted" or "becomesUntrusted"
                t.column("trigger", .text).notNull()
                t.column("actionPluginId", .text).notNull()
                // JSON-encoded [String: String]
                t.column("actionConfig", .text).notNull().defaults(to: "{}")
                t.column("enabled", .boolean).notNull().defaults(to: true)
                t.column("createdAt", .text).notNull()
                t.column("updatedAt", .text).notNull()
                t.column("lastTriggeredAt", .text)
            }
        }

        migrator.registerMigration("v9_two_state_trust") { db in
            // Two-state TrustLevel: collapse legacy "unknown" values to "untrusted"
            // in every column that stores a TrustLevel. Safe because .untrusted
            // is the new default and is the strictest posture.
            try db.execute(sql: """
                UPDATE profiles SET trustLevel = 'untrusted' WHERE trustLevel = 'unknown'
            """)
            try db.execute(sql: """
                UPDATE profileActions SET minTrustLevel = 'untrusted' WHERE minTrustLevel = 'unknown'
            """)
        }

        try migrator.migrate(dbQueue)
    }

    // MARK: - Helpers

    private static func appSupportDirectory() throws -> URL {
        guard let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else {
            throw EnclaveError.invalidData("Could not locate Application Support directory")
        }
        let dir = base.appendingPathComponent("Enclave")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - Legacy import

    /// Copies the pre-rebrand ControlPlane database into the new location, then
    /// rewrites plugin identifiers in the copy so existing rules keep matching
    /// sensors under the new bundle prefix.
    ///
    /// - Runs only when the new file does not exist yet and the legacy file does.
    /// - Leaves the legacy file untouched — users can delete or ignore it.
    /// - Any error is logged and swallowed; the app still starts with a fresh DB.
    private static func migrateLegacyDatabaseIfNeeded(to newURL: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: newURL.path) { return }

        guard let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return }
        let legacy = base
            .appendingPathComponent("ControlPlane")
            .appendingPathComponent("controlplane.db")
        guard fm.fileExists(atPath: legacy.path) else { return }

        do {
            try fm.copyItem(at: legacy, to: newURL)
            log("Imported legacy ControlPlane database → \(newURL.path)", EnclaveLogger.setup)

            // Rewrite plugin IDs in the copy. Use a short-lived queue so the main
            // openShared() call opens a fresh handle after this returns.
            let queue = try DatabaseQueue(path: newURL.path)
            try queue.write { db in
                try db.execute(sql: """
                    UPDATE rules
                       SET sensorId = REPLACE(sensorId, 'com.controlplane.', 'com.mhds.enclave.')
                     WHERE sensorId LIKE 'com.controlplane.%'
                """)
                try db.execute(sql: """
                    UPDATE rules
                       SET evaluatorId = REPLACE(evaluatorId, 'com.controlplane.', 'com.mhds.enclave.')
                     WHERE evaluatorId LIKE 'com.controlplane.%'
                """)
                try db.execute(sql: """
                    UPDATE profileActions
                       SET actionPluginId = REPLACE(actionPluginId, 'com.controlplane.', 'com.mhds.enclave.')
                     WHERE actionPluginId LIKE 'com.controlplane.%'
                """)
            }
            log("Rewrote legacy plugin IDs in imported database", EnclaveLogger.setup)
        } catch {
            logError("Legacy database import failed: \(error)", EnclaveLogger.setup)
            // If the import partially succeeded (file copied but rewrite failed),
            // remove the incomplete copy so runMigrations() doesn't run against it.
            try? fm.removeItem(at: newURL)
        }
    }
}
