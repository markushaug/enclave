import SwiftUI
import EnclaveSDK

/// Sheet for creating or editing a Place.
///
/// Same pattern as CreateGuardrailView: `existing: nil` = create, non-nil = edit.
/// The "Use Current Location" button pulls the most recent fix from the
/// LocationSensor's snapshot, so users don't have to know their coordinates.
struct PlaceEditorView: View {

    @ObservedObject var store: EnclaveStore
    let existing: Place?
    let onSaved: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var latitude: Double = 0
    @State private var longitude: Double = 0
    @State private var radius: Double = 100

    private var isEditing: Bool { existing != nil }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
        && latitude != 0 && longitude != 0
        && radius >= 20
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(isEditing ? "Edit Place" : "New Place")
                .font(.title2.weight(.semibold))
                .padding(.top, 20)
                .padding(.horizontal, 20)

            Form {
                Section("Name") {
                    TextField("e.g. Home, Office, Coffee Shop", text: $name)
                }

                Section("Coordinate") {
                    HStack {
                        Text("Latitude")
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        TextField("", value: $latitude, format: .number.precision(.fractionLength(6)))
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospacedDigit())
                    }
                    HStack {
                        Text("Longitude")
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        TextField("", value: $longitude, format: .number.precision(.fractionLength(6)))
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospacedDigit())
                    }
                    Button {
                        useCurrentLocation()
                    } label: {
                        Label("Use Current Location", systemImage: "location.fill")
                    }
                    .disabled(currentFix() == nil)
                    Text(currentFix() == nil
                         ? "No location fix available yet — waiting for the sensor."
                         : "Fills the fields with your latest CoreLocation fix.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Radius") {
                    HStack {
                        Slider(value: $radius, in: 20...5000, step: 10)
                        Text("\(Int(radius)) m")
                            .font(.callout.monospacedDigit())
                            .frame(width: 70, alignment: .trailing)
                    }
                    Text("How far you can wander before the place no longer matches. 100 m absorbs typical Wi-Fi triangulation drift.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isEditing ? "Save" : "Create") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
            .padding()
        }
        .frame(width: 500, height: 500)
        .onAppear(perform: loadInitial)
    }

    private func loadInitial() {
        if let e = existing {
            name = e.name
            latitude = e.latitude
            longitude = e.longitude
            radius = e.radiusMetres
        } else {
            // For new places, pre-fill with the current fix if we have one.
            if let (lat, lon) = currentFix() {
                latitude = lat
                longitude = lon
            }
        }
    }

    /// Latest lat/lon from the LocationSensor snapshot, or nil.
    private func currentFix() -> (Double, Double)? {
        guard let snap = store.snapshot(for: "com.mhds.enclave.sensors.location") else { return nil }
        var lat: Double? = nil
        var lon: Double? = nil
        for r in snap.readings {
            switch (r.key, r.value) {
            case ("latitude", .number(let v)):  lat = v
            case ("longitude", .number(let v)): lon = v
            default: break
            }
        }
        guard let lat, let lon, lat != 0 || lon != 0 else { return nil }
        return (lat, lon)
    }

    private func useCurrentLocation() {
        if let (lat, lon) = currentFix() {
            latitude = lat
            longitude = lon
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        Task {
            if let e = existing {
                await store.updatePlace(e, name: trimmed, latitude: latitude,
                                         longitude: longitude, radiusMetres: radius)
                onSaved(e.id)
            } else {
                await store.createPlace(name: trimmed, latitude: latitude,
                                         longitude: longitude, radiusMetres: radius)
                if let last = store.places.last {
                    onSaved(last.id)
                }
            }
            dismiss()
        }
    }
}
