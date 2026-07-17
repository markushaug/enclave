import Foundation
import CoreLocation
import EnclaveSDK
import os

private let locationLogger = Logger(subsystem: "com.mhds.enclave.app", category: "LocationSensor")

/// Sensor that observes the current geographical location using Core Location.
///
/// Emits: latitude, longitude, altitude, horizontalAccuracy, verticalAccuracy.
public final class LocationSensor: BaseSensor {
    public override var pluginIdentifier: String { "com.mhds.enclave.sensors.location" }
    public override var pluginDisplayName: String { "Location" }

    private var locationManager: CLLocationManager?
    private var lastLocation: CLLocation?

    public required init() {
        super.init()
    }

    public static override func isApplicable() -> Bool {
        return true
    }

    public override func start() async {
        locationLogger.debug("[LocationSensor] starting")
        await MainActor.run {
            if locationManager == nil {
                let mgr = CLLocationManager()
                mgr.delegate = self
                mgr.desiredAccuracy = kCLLocationAccuracyBest
                locationManager = mgr
            }
            locationManager?.requestAlwaysAuthorization()
            locationManager?.startUpdatingLocation()
        }
        refreshSnapshot()
    }

    public override func stop() async {
        locationLogger.debug("[LocationSensor] stopping")
        await MainActor.run {
            locationManager?.stopUpdatingLocation()
        }
        publishInactive()
    }

    public override func refresh() async {
        refreshSnapshot()
    }

    private func refreshSnapshot() {
        var readings: [SensorReading] = []

        if let location = lastLocation {
            readings.append(SensorReading(key: "latitude", label: "Latitude", value: .number(location.coordinate.latitude)))
            readings.append(SensorReading(key: "longitude", label: "Longitude", value: .number(location.coordinate.longitude)))
            readings.append(SensorReading(key: "altitude", label: "Altitude (m)", value: .number(location.altitude)))
            readings.append(SensorReading(key: "horizontalAccuracy", label: "Horizontal Accuracy (m)", value: .number(location.horizontalAccuracy)))
            readings.append(SensorReading(key: "verticalAccuracy", label: "Vertical Accuracy (m)", value: .number(location.verticalAccuracy)))

            // Also provide a combined string for easier rule matching if needed
            let coordString = String(format: "%.6f, %.6f", location.coordinate.latitude, location.coordinate.longitude)
            readings.append(SensorReading(key: "coordinate", label: "Coordinate", value: .string(coordString)))

            // Resolve the current fix against user-defined places. `currentPlace`
            // is the name of the closest place whose radius contains the fix,
            // or the empty string if none match. Rules should prefer this over
            // raw coordinate comparisons — it absorbs normal GPS drift.
            let matched = matchPlace(latitude: location.coordinate.latitude,
                                     longitude: location.coordinate.longitude)
            readings.append(SensorReading(
                key: "currentPlace",
                label: "Current Place",
                value: .string(matched?.name ?? "")
            ))
        } else {
            locationLogger.debug("[LocationSensor] no location available yet")
            // Emit empty currentPlace even without a fix so rules don't stay stuck.
            readings.append(SensorReading(
                key: "currentPlace",
                label: "Current Place",
                value: .string("")
            ))
        }

        publishSnapshot(readings: readings, isActive: true)
    }

    /// Nearest place whose radius contains `(lat, lon)`, or nil.
    /// Ties broken by smaller radius (more specific place wins).
    private func matchPlace(latitude: Double, longitude: Double) -> Place? {
        let places = PlaceLookupBridge.shared.allPlaces()
        guard !places.isEmpty else { return nil }
        return places
            .filter { $0.contains(latitude: latitude, longitude: longitude) }
            .min(by: { a, b in
                let da = a.distance(toLatitude: latitude, longitude: longitude)
                let db = b.distance(toLatitude: latitude, longitude: longitude)
                if da == db { return a.radiusMetres < b.radiusMetres }
                return da < db
            })
    }
}

// MARK: - CLLocationManagerDelegate

extension LocationSensor: CLLocationManagerDelegate {
    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        lastLocation = location
        refreshSnapshot()
    }

    public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        locationLogger.error("[LocationSensor] didFailWithError: \(error.localizedDescription)")
    }

    public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        locationLogger.debug("[LocationSensor] Location authorization changed: \(status.rawValue)")
        if status == .authorizedAlways || status == .authorized {
            locationManager?.startUpdatingLocation()
        }
    }
}
