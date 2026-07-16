import Foundation
import CoreLocation
import ControlPlaneSDK
import os

private let locationLogger = Logger(subsystem: "com.controlplane.app", category: "LocationSensor")

/// Sensor that observes the current geographical location using Core Location.
///
/// Emits: latitude, longitude, altitude, horizontalAccuracy, verticalAccuracy.
public final class LocationSensor: BaseSensor {
    public override var pluginIdentifier: String { "com.controlplane.sensors.location" }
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
        } else {
            locationLogger.debug("[LocationSensor] no location available yet")
        }

        publishSnapshot(readings: readings, isActive: true)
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
