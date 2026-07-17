import Foundation
import GRDB
import EnclaveSDK

/// Persists user-defined Places to SQLite.
///
/// The store is queried by the LocationSensor on every snapshot (synchronously,
/// via `PlaceLookupBridge`) so writes cache the current list into a plain
/// array behind an NSLock. The lock is nanoseconds fast — writes are rare,
/// reads are hot.
actor PlaceStore {
    private let db: AppDatabase

    /// Cached list of places for the synchronous PlaceLookup path.
    /// Protected by `cacheLock`, not the actor — the sensor calls
    /// `syncAllPlaces()` from a non-async context and cannot await the actor.
    private nonisolated(unsafe) var cache: [Place] = []
    private nonisolated let cacheLock = NSLock()

    init(db: AppDatabase) {
        self.db = db
    }

    // MARK: - Cache warmup

    /// Load the current row set into the sync cache. Call once at backend startup.
    func warmCache() async {
        do {
            let all = try await list()
            updateCache(all)
        } catch {
            logError("PlaceStore warmCache failed: \(error)", EnclaveLogger.setup)
        }
    }

    /// Synchronous read for the LocationSensor. Returns whatever we last
    /// cached; may be a beat stale after a write but that's harmless — a
    /// new place doesn't need to be visible within nanoseconds.
    nonisolated func syncAllPlaces() -> [Place] {
        cacheLock.withLock { cache }
    }

    private func updateCache(_ places: [Place]) {
        cacheLock.withLock { cache = places }
    }

    // MARK: - CRUD

    func create(name: String, latitude: Double, longitude: Double, radiusMetres: Double = 100) async throws -> Place {
        try await assertNameAvailable(name, excludingID: nil)
        let clamped = clampRadius(radiusMetres)
        let place = Place(name: name, latitude: latitude, longitude: longitude, radiusMetres: clamped)
        let record = PlaceRecord(place)
        try await db.dbQueue.write { db in try record.insert(db) }
        log("Place created: \(place.id) \"\(place.name)\" r=\(place.radiusMetres)m", EnclaveLogger.setup)
        updateCache(try await list())
        return place
    }

    func get(_ id: UUID) async throws -> Place {
        guard let record = try await db.dbQueue.read({ db in
            try PlaceRecord.fetchOne(db, key: id.uuidString)
        }) else {
            throw EnclaveError.invalidData("Place not found: \(id)")
        }
        return record.toPlace()
    }

    func findByName(_ name: String) async throws -> Place? {
        let record = try await db.dbQueue.read { db in
            try PlaceRecord.filter(Column("name") == name).fetchOne(db)
        }
        return record?.toPlace()
    }

    func update(id: UUID, name: String, latitude: Double, longitude: Double, radiusMetres: Double) async throws -> Place {
        try await assertNameAvailable(name, excludingID: id)
        let existing = try await get(id)
        let updated = Place(
            id: existing.id,
            name: name,
            latitude: latitude,
            longitude: longitude,
            radiusMetres: clampRadius(radiusMetres),
            createdAt: existing.createdAt,
            updatedAt: Date()
        )
        let record = PlaceRecord(updated)
        try await db.dbQueue.write { db in try record.update(db) }
        log("Place updated: \(id) \"\(updated.name)\"", EnclaveLogger.setup)
        updateCache(try await list())
        return updated
    }

    func delete(_ id: UUID) async throws {
        try await db.dbQueue.write { db in
            guard try PlaceRecord.fetchOne(db, key: id.uuidString) != nil else {
                throw EnclaveError.invalidData("Place not found: \(id)")
            }
            try PlaceRecord.deleteOne(db, key: id.uuidString)
        }
        log("Place deleted: \(id)", EnclaveLogger.setup)
        updateCache(try await list())
    }

    func list() async throws -> [Place] {
        let records = try await db.dbQueue.read { db in
            try PlaceRecord.order(Column("name")).fetchAll(db)
        }
        return records.map { $0.toPlace() }
    }

    // MARK: - Helpers

    private func assertNameAvailable(_ name: String, excludingID: UUID?) async throws {
        if let existing = try await findByName(name), existing.id != excludingID {
            throw EnclaveError.invalidData("A place named '\(name)' already exists.")
        }
    }

    private func clampRadius(_ raw: Double) -> Double {
        max(20, min(raw, 5000))
    }
}

// MARK: - PlaceLookup adapter

/// Trivial adapter that exposes the actor's synchronous cache to the
/// SDK-side `PlaceLookup` protocol. The bridge is installed by Backend
/// at startup.
final class PlaceStoreLookupAdapter: PlaceLookup, @unchecked Sendable {
    private let store: PlaceStore
    init(_ store: PlaceStore) { self.store = store }
    func allPlaces() -> [Place] { store.syncAllPlaces() }
}

// MARK: - Record

private struct PlaceRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "places"

    var id: String
    var name: String
    var latitude: Double
    var longitude: Double
    var radiusMetres: Double
    var createdAt: String
    var updatedAt: String

    private static let iso = ISO8601DateFormatter()

    init(_ p: Place) {
        id = p.id.uuidString
        name = p.name
        latitude = p.latitude
        longitude = p.longitude
        radiusMetres = p.radiusMetres
        createdAt = Self.iso.string(from: p.createdAt)
        updatedAt = Self.iso.string(from: p.updatedAt)
    }

    func toPlace() -> Place {
        Place(
            id: UUID(uuidString: id)!,
            name: name,
            latitude: latitude,
            longitude: longitude,
            radiusMetres: radiusMetres,
            createdAt: Self.iso.date(from: createdAt) ?? Date(),
            updatedAt: Self.iso.date(from: updatedAt) ?? Date()
        )
    }
}
