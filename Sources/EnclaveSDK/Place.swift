import Foundation

/// A named geographic location with a fuzz radius.
///
/// Places replace raw lat/lon comparisons in Location-based rules. The
/// LocationSensor resolves the current fix against every place, emits the
/// name of the closest place whose distance is within its radius as its
/// `currentPlace` reading, and rules then compare place names by string
/// equality. This makes location-based automation robust against normal
/// GPS drift and lets users move around a room / floor / building without
/// their profile flipping off.
///
/// Design constraints:
///   - `radiusMetres` is minimum 20 m and maximum 5000 m. Below 20 m,
///     macOS's Wi-Fi triangulation drift makes matches unreliable; above
///     5 km, "near" stops being meaningful.
///   - `name` is unique per user (enforced by a unique index on the DB
///     column). This lets rules reference places by name from the wire
///     protocol without needing UUIDs everywhere.
///   - Places are backend-owned data: created, edited, and deleted via the
///     socket. They live in SQLite next to profiles and rules.
public struct Place: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public var radiusMetres: Double
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        latitude: Double,
        longitude: Double,
        radiusMetres: Double = 100,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMetres = radiusMetres
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Haversine distance in metres between this place and another
    /// coordinate. Uses the mean Earth radius (6,371 km). Accurate to a
    /// few metres at the scales we care about.
    public func distance(toLatitude lat: Double, longitude lon: Double) -> Double {
        let earthRadius: Double = 6_371_000
        let dLat = (lat - latitude) * .pi / 180
        let dLon = (lon - longitude) * .pi / 180
        let lat1 = latitude * .pi / 180
        let lat2 = lat * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
              + sin(dLon / 2) * sin(dLon / 2) * cos(lat1) * cos(lat2)
        let c = 2 * atan2(sqrt(a), sqrt(1 - a))
        return earthRadius * c
    }

    /// True when the point (lat, lon) is within this place's radius.
    public func contains(latitude lat: Double, longitude lon: Double) -> Bool {
        distance(toLatitude: lat, longitude: lon) <= radiusMetres
    }
}

// MARK: - Wire types

public struct PlaceCreateRequest: Codable, Sendable {
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public var radiusMetres: Double

    public init(name: String, latitude: Double, longitude: Double, radiusMetres: Double = 100) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMetres = radiusMetres
    }
}

public struct PlaceUpdateRequest: Codable, Sendable {
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public var radiusMetres: Double

    public init(name: String, latitude: Double, longitude: Double, radiusMetres: Double) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMetres = radiusMetres
    }
}
