import SwiftUI
import EnclaveSDK

// MARK: - Sensor category grouping

/// A group of sensor IDs that share a semantic meaning ("Network", "Displays", etc.)
/// so the wizard doesn't confront the user with 18 checkboxes named by reverse-DNS.
private struct SensorCategory: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let sensorIDs: [String]
}

private let sensorCategories: [SensorCategory] = [
    SensorCategory(
        id: "network",
        title: "Network",
        symbol: "wifi",
        sensorIDs: [
            "com.mhds.enclave.sensors.wifi",
            "com.mhds.enclave.sensors.networklink",
            "com.mhds.enclave.sensors.ipaddress",
            "com.mhds.enclave.sensors.dns",
        ]
    ),
    SensorCategory(
        id: "location",
        title: "Location",
        symbol: "location",
        sensorIDs: [
            "com.mhds.enclave.sensors.location",
        ]
    ),
    SensorCategory(
        id: "displays",
        title: "Displays & Peripherals",
        symbol: "display",
        sensorIDs: [
            "com.mhds.enclave.sensors.monitor",
            "com.mhds.enclave.sensors.usb",
            "com.mhds.enclave.sensors.bluetooth",
            "com.mhds.enclave.sensors.audiooutput",
        ]
    ),
    SensorCategory(
        id: "power",
        title: "Power & Lid",
        symbol: "bolt",
        sensorIDs: [
            "com.mhds.enclave.sensors.power",
            "com.mhds.enclave.sensors.laptoplid",
        ]
    ),
    SensorCategory(
        id: "workspace",
        title: "Workspace",
        symbol: "app.badge",
        sensorIDs: [
            "com.mhds.enclave.sensors.activeapplication",
            "com.mhds.enclave.sensors.mountedvolume",
            "com.mhds.enclave.sensors.screenlock",
        ]
    ),
    SensorCategory(
        id: "time",
        title: "Time",
        symbol: "clock",
        sensorIDs: [
            "com.mhds.enclave.sensors.timeofday",
        ]
    ),
]

// MARK: - Snapshot picker model

/// One row in the wizard's picker. A candidate is either a raw sensor reading
/// (`.reading(...)`) that becomes a `sensor.reading = value` rule, or a
/// Place-based location choice (`.place(...)`) that becomes a
/// `currentPlace equals <name>` rule against the LocationSensor.
///
/// Splitting Location out of the generic reading list keeps the UI honest:
/// raw lat/long is a footgun (drift breaks equality) so we never expose it.
private enum CandidateReading: Identifiable {
    case reading(sensorID: String, sensorDisplayName: String,
                 readingKey: String, readingLabel: String, value: ObservationValue)
    case place(kind: PlaceCandidateKind)

    enum PlaceCandidateKind: Equatable {
        /// Match on an existing Place by name.
        case existing(Place)
        /// Save the current lat/lon as a new Place with the given radius,
        /// then match on it. `nameHint` is a suggested name (typed by the user).
        case captureCurrent(latitude: Double, longitude: Double,
                            defaultRadius: Double)
    }

    var id: String {
        switch self {
        case .reading(let sensorID, _, let key, _, _):
            return "reading::\(sensorID)::\(key)"
        case .place(.existing(let p)):
            return "place::existing::\(p.id.uuidString)"
        case .place(.captureCurrent):
            return "place::captureCurrent"
        }
    }

    /// Group heading in the picker list.
    var groupName: String {
        switch self {
        case .reading(_, let display, _, _, _): return display
        case .place: return "Location"
        }
    }

    /// The label shown as the row title.
    var rowLabel: String {
        switch self {
        case .reading(_, _, _, let label, _): return label
        case .place(.existing(let p)):        return p.name
        case .place(.captureCurrent):         return "Save current location as a new Place"
        }
    }

    /// Human-readable description of the value (subtitle in the picker).
    var rowValue: String {
        switch self {
        case .reading(_, _, _, _, let v):
            return v.description
        case .place(.existing(let p)):
            return String(format: "%.5f, %.5f  ·  radius %d m",
                          p.latitude, p.longitude, Int(p.radiusMetres))
        case .place(.captureCurrent(let lat, let lon, let r)):
            return String(format: "%.5f, %.5f  ·  radius %d m",
                          lat, lon, Int(r))
        }
    }
}

// MARK: - Wizard

/// Three-step wizard: pick categories → pick which readings to encode → name + trust.
struct CreateProfileWizardView: View {

    @ObservedObject var store: EnclaveStore
    /// Called after the profile + rules are created, with the new profile ID.
    let onCreated: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss

    // Step 1 state
    @State private var selectedCategoryIDs: Set<String> = ["network", "location"]

    // Step 2 state
    @State private var candidates: [CandidateReading] = []
    @State private var selectedReadingIDs: Set<String> = []

    // Step 3 state
    @State private var name = ""
    @State private var trustLevel: TrustLevel = .untrusted
    @State private var confidenceThreshold: Double = 1.0

    // Place-capture state (step 2). When the user picks
    // `.place(.captureCurrent(...))`, this holds the name to give the new
    // Place. Auto-seeded from the profile name if the user leaves it blank.
    @State private var newPlaceName: String = ""

    @State private var step = 0
    @State private var saving = false

    private var canProceed: Bool {
        switch step {
        case 0: return !selectedCategoryIDs.isEmpty
        case 1: return !selectedReadingIDs.isEmpty
        case 2: return !name.trimmingCharacters(in: .whitespaces).isEmpty
        default: return false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            Group {
                switch step {
                case 0: stepCategories
                case 1: stepReadings
                default: stepConfirm
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            footer
        }
        .frame(width: 620, height: 520)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("New Profile")
                    .font(.title2.weight(.semibold))
                Text(stepSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            StepIndicator(step: step, total: 3)
        }
        .padding()
    }

    private var stepSubtitle: String {
        switch step {
        case 0: return "Pick what makes this environment recognisable."
        case 1: return "Confirm the current values Enclave will match on."
        default: return "Name it and set its trust level."
        }
    }

    // MARK: Step 1 — pick sensor categories

    private var stepCategories: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(sensorCategories) { cat in
                    CategoryCard(
                        category: cat,
                        selected: selectedCategoryIDs.contains(cat.id)
                    ) {
                        toggleCategory(cat.id)
                    }
                }
            }
            .padding()
        }
    }

    private func toggleCategory(_ id: String) {
        if selectedCategoryIDs.contains(id) {
            selectedCategoryIDs.remove(id)
        } else {
            selectedCategoryIDs.insert(id)
        }
    }

    // MARK: Step 2 — pick readings

    private var stepReadings: some View {
        Group {
            if candidates.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.slash")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("No readings available from the selected sensors right now.")
                        .foregroundStyle(.secondary)
                    Text("Try selecting different categories, or wait a moment for sensors to warm up.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(groupedCandidates(), id: \.0) { sensorName, entries in
                        Section(sensorName) {
                            ForEach(entries) { c in
                                readingRow(c)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private func groupedCandidates() -> [(String, [CandidateReading])] {
        let grouped = Dictionary(grouping: candidates) { $0.groupName }
        return grouped
            .map { ($0.key, $0.value.sorted { $0.rowLabel < $1.rowLabel }) }
            .sorted { $0.0 < $1.0 }
    }

    @ViewBuilder
    private func readingRow(_ c: CandidateReading) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Toggle("", isOn: Binding(
                get: { selectedReadingIDs.contains(c.id) },
                set: { on in
                    if on { selectedReadingIDs.insert(c.id) } else { selectedReadingIDs.remove(c.id) }
                }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 2) {
                Text(c.rowLabel)
                    .font(.callout)
                Text(c.rowValue)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                // Only the "save current location" row exposes an inline name
                // field, and only when it's the selected choice. Keeping it
                // inline saves a wizard step.
                if case .place(.captureCurrent) = c, selectedReadingIDs.contains(c.id) {
                    TextField("Name this place (e.g. Home)", text: $newPlaceName)
                        .textFieldStyle(.roundedBorder)
                        .padding(.top, 4)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture {
            toggleSelection(c)
        }
    }

    /// Location-related selections are mutually exclusive — you can match on
    /// exactly one Place, or capture the current location, but not both.
    /// Non-location toggles behave normally.
    private func toggleSelection(_ c: CandidateReading) {
        if case .place = c {
            let placeIDs = candidates.compactMap { cand -> String? in
                if case .place = cand { return cand.id } else { return nil }
            }
            let wasSelected = selectedReadingIDs.contains(c.id)
            for id in placeIDs { selectedReadingIDs.remove(id) }
            if !wasSelected { selectedReadingIDs.insert(c.id) }
        } else {
            if selectedReadingIDs.contains(c.id) {
                selectedReadingIDs.remove(c.id)
            } else {
                selectedReadingIDs.insert(c.id)
            }
        }
    }

    /// Refresh the candidate reading list based on which categories are checked
    /// and which readings are currently interesting (skip empty strings, empty arrays).
    ///
    /// Location is special-cased: the raw lat/long/altitude/accuracy readings
    /// are never surfaced (they can't be matched reliably with equality). Instead
    /// we expose every user-defined Place plus a "save current location" option.
    private func rebuildCandidates() {
        let sensorIDs = Set(
            selectedCategoryIDs.flatMap { catID in
                sensorCategories.first { $0.id == catID }?.sensorIDs ?? []
            }
        )

        var out: [CandidateReading] = []
        for snapshot in store.snapshots where sensorIDs.contains(snapshot.sensorID) {
            guard snapshot.isActive else { continue }

            // Location gets its own picker: Places + capture-current, not raw readings.
            if snapshot.sensorID == "com.mhds.enclave.sensors.location" {
                for place in store.places {
                    out.append(.place(kind: .existing(place)))
                }
                if let (lat, lon) = currentLocationFix() {
                    out.append(.place(kind: .captureCurrent(
                        latitude: lat, longitude: lon, defaultRadius: 100
                    )))
                }
                continue
            }

            for reading in snapshot.readings {
                guard isInterestingValue(reading.value) else { continue }
                out.append(.reading(
                    sensorID: snapshot.sensorID,
                    sensorDisplayName: snapshot.displayName,
                    readingKey: reading.key,
                    readingLabel: reading.label,
                    value: reading.value
                ))
            }
        }
        candidates = out

        // Preselect sensible defaults so the user can just click Next.
        selectedReadingIDs = Set(out.filter { defaultSelected($0) }.map(\.id))
    }

    /// Latest lat/lon from the LocationSensor snapshot, or nil.
    /// Used to pre-fill the "save current location" candidate.
    private func currentLocationFix() -> (Double, Double)? {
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

    private func isInterestingValue(_ value: ObservationValue) -> Bool {
        switch value {
        case .string(let s):  return !s.isEmpty
        case .strings(let a): return !a.isEmpty
        case .boolean:        return true
        case .number:         return true
        }
    }

    /// Which candidates should be checked by default. Bias toward one signal
    /// per sensor rather than every reading — otherwise a fresh profile has
    /// 20 rules attached.
    ///
    /// Location pre-selection: prefer the currently-matched Place. If nothing
    /// matches but we do have a fix, pre-select the "save current location"
    /// option so a single click captures a new Place.
    private func defaultSelected(_ c: CandidateReading) -> Bool {
        switch c {
        case .reading(let sensorID, _, let key, _, _):
            switch sensorID {
            case "com.mhds.enclave.sensors.wifi":         return key == "ssid"
            case "com.mhds.enclave.sensors.audiooutput":  return key == "outputDevice"
            case "com.mhds.enclave.sensors.monitor":      return key == "displays"
            default: return false
            }
        case .place(.existing(let p)):
            return p.name == currentlyMatchedPlaceName()
        case .place(.captureCurrent):
            // Only pre-select capture if no existing Place is currently matched.
            return currentlyMatchedPlaceName() == nil
        }
    }

    /// The `currentPlace` value from the LocationSensor's latest snapshot,
    /// or nil when no place matches (empty string counts as nil).
    private func currentlyMatchedPlaceName() -> String? {
        guard let snap = store.snapshot(for: "com.mhds.enclave.sensors.location") else { return nil }
        for r in snap.readings where r.key == "currentPlace" {
            if case .string(let name) = r.value, !name.isEmpty {
                return name
            }
        }
        return nil
    }

    // MARK: Step 3 — name + trust

    private var stepConfirm: some View {
        Form {
            Section("Name") {
                TextField("e.g. Home, Office, Coffee Shop", text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            Section("Trust Level") {
                Picker("Trust", selection: $trustLevel) {
                    ForEach(TrustLevel.allCases, id: \.self) { level in
                        Label(level.displayName, systemImage: level.symbolName).tag(level)
                    }
                }
                .pickerStyle(.segmented)

                Text(trustLevelHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Activation Threshold") {
                HStack {
                    Slider(value: $confidenceThreshold, in: 0.1...5.0, step: 0.1)
                    Text(String(format: "%.1f", confidenceThreshold))
                        .monospacedDigit()
                        .frame(width: 34, alignment: .trailing)
                }
                Text("Sum of matching rule weights required to activate this profile. Lower means easier to trigger.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Summary") {
                LabeledContent("Rules to create", value: "\(selectedReadingIDs.count)")
                LabeledContent("Trust", value: trustLevel.displayName)
            }
        }
        .formStyle(.grouped)
    }

    private var trustLevelHelp: String {
        switch trustLevel {
        case .trusted:   return "Sensitive actions (like unlocking a password vault) will be allowed to run when this profile is active. Only mark a profile Trusted for environments you fully control."
        case .untrusted: return "Sensitive actions will be blocked. This is the safe default — leave it here unless you know you need Trusted."
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)

            Spacer()

            if step > 0 {
                Button("Back") { step -= 1 }
            }

            if step < 2 {
                Button("Next") {
                    if step == 0 { rebuildCandidates() }
                    step += 1
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canProceed)
                .buttonStyle(.borderedProminent)
            } else {
                Button(saving ? "Creating…" : "Create Profile") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canProceed || saving)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }

    // MARK: Save

    private func save() {
        let trimmedProfileName = name.trimmingCharacters(in: .whitespaces)
        guard !trimmedProfileName.isEmpty else { return }
        let picked = candidates.filter { selectedReadingIDs.contains($0.id) }
        saving = true

        Task {
            guard let profile = await store.createProfile(
                name: trimmedProfileName,
                confidenceThreshold: confidenceThreshold,
                exclusive: false,
                trustLevel: trustLevel
            ) else {
                saving = false
                return
            }

            // Divide weight evenly so any single rule matching contributes meaningfully
            // but the profile still requires most of them to activate.
            let ruleWeight = pickedWeight(count: picked.count, threshold: confidenceThreshold)

            for candidate in picked {
                await emitRule(for: candidate, profile: profile, weight: ruleWeight,
                                fallbackName: trimmedProfileName)
            }

            saving = false
            onCreated(profile.id)
            dismiss()
        }
    }

    /// Translate a single picker choice into one Place creation + one Rule.
    /// Location choices go via `currentPlace`; everything else is a normal
    /// `sensor.reading = value` rule.
    private func emitRule(for c: CandidateReading, profile: Profile, weight: Double,
                          fallbackName: String) async {
        switch c {
        case .reading(let sensorID, let display, let key, let label, let value):
            await store.createRule(
                name: "\(display): \(label)",
                profileID: profile.id,
                sensorID: sensorID,
                readingKey: key,
                operatorID: defaultOperator(for: value),
                comparand: value,
                weight: weight
            )

        case .place(.existing(let place)):
            await store.createRule(
                name: "Location: \(place.name)",
                profileID: profile.id,
                sensorID: "com.mhds.enclave.sensors.location",
                readingKey: "currentPlace",
                operatorID: "equals",
                comparand: .string(place.name),
                weight: weight
            )

        case .place(.captureCurrent(let lat, let lon, let radius)):
            // Use the typed name if the user filled it in; otherwise fall back
            // to the profile name so we always end up with a labeled Place.
            let placeName = newPlaceName.trimmingCharacters(in: .whitespaces).isEmpty
                ? fallbackName
                : newPlaceName.trimmingCharacters(in: .whitespaces)
            await store.createPlace(name: placeName, latitude: lat, longitude: lon,
                                     radiusMetres: radius)
            await store.createRule(
                name: "Location: \(placeName)",
                profileID: profile.id,
                sensorID: "com.mhds.enclave.sensors.location",
                readingKey: "currentPlace",
                operatorID: "equals",
                comparand: .string(placeName),
                weight: weight
            )
        }
    }

    /// Choose per-rule weight so that ~half the rules matching brings the profile
    /// close to the threshold. Simple heuristic — the user can tune it later.
    private func pickedWeight(count: Int, threshold: Double) -> Double {
        guard count > 0 else { return 1.0 }
        let raw = threshold / Double(max(count, 1))
        return min(max(raw, 0.1), 1.0)
    }

    /// Pick the most user-obvious operator based on the reading's type.
    private func defaultOperator(for value: ObservationValue) -> String {
        switch value {
        case .strings: return "contains"
        default:       return "equals"
        }
    }
}

// MARK: - Category card

private struct CategoryCard: View {
    let category: SensorCategory
    let selected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: category.symbol)
                    .font(.title2)
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.title)
                        .font(.headline)
                    Text("\(category.sensorIDs.count) sensor\(category.sensorIDs.count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected
                          ? Color.accentColor.opacity(0.10)
                          : Color.secondary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.accentColor.opacity(0.5) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Step indicator

private struct StepIndicator: View {
    let step: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { i in
                Capsule()
                    .fill(i <= step ? Color.accentColor : Color.secondary.opacity(0.25))
                    .frame(width: i == step ? 18 : 8, height: 5)
                    .animation(.easeInOut(duration: 0.15), value: step)
            }
        }
    }
}
