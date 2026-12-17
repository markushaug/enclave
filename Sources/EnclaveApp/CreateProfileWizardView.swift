import SwiftUI
import EnclaveSDK

// MARK: - Sensor category grouping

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

private enum CandidateReading: Identifiable {
    case reading(sensorID: String, sensorDisplayName: String,
                 readingKey: String, readingLabel: String, value: ObservationValue)
    case place(kind: PlaceCandidateKind)

    enum PlaceCandidateKind: Equatable {
        case existing(Place)
        case captureCurrent(latitude: Double, longitude: Double, defaultRadius: Double)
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

    var groupName: String {
        switch self {
        case .reading(_, let display, _, _, _): return display
        case .place: return "Location"
        }
    }

    var rowLabel: String {
        switch self {
        case .reading(_, _, _, let label, _): return label
        case .place(.existing(let p)):        return p.name
        case .place(.captureCurrent):         return "Save current location as a new Place"
        }
    }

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

// MARK: - Match mode

private enum WizardMatchMode: String, CaseIterable, Identifiable {
    case all
    case any

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All selected signals"
        case .any: return "Any single signal"
        }
    }
}

// MARK: - Wizard

/// Three-step wizard: pick signal groups → confirm current values → name + trust.
struct CreateProfileWizardView: View {

    @ObservedObject var store: EnclaveStore
    let onCreated: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss

    // Step 1 state
    @State private var selectedCategoryIDs: Set<String> = ["network", "location"]

    // Step 2 state
    @State private var candidates: [CandidateReading] = []
    @State private var selectedReadingIDs: Set<String> = []
    @State private var newPlaceName: String = ""

    // Step 3 state
    @State private var name = ""
    @State private var trustLevel: TrustLevel = .untrusted
    @State private var matchMode: WizardMatchMode = .all
    @FocusState private var nameFocused: Bool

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
        .frame(width: 600, height: 480)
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
        case 0: return "Choose what identifies this environment."
        case 1: return "Select the current signals Enclave should match."
        default: return "Name this profile and choose its trust posture."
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
                    Text("No active signals in the selected categories.")
                        .foregroundStyle(.secondary)
                    Text("Go back to include other categories, or wait a moment for sensors to finish warming up.")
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
                set: { _ in toggleSelection(c) }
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

                if case .place(.captureCurrent) = c, selectedReadingIDs.contains(c.id) {
                    TextField("Place name (defaults to profile name)", text: $newPlaceName)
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

    private func rebuildCandidates() {
        let sensorIDs = Set(
            selectedCategoryIDs.flatMap { catID in
                sensorCategories.first { $0.id == catID }?.sensorIDs ?? []
            }
        )

        var out: [CandidateReading] = []
        for snapshot in store.snapshots where sensorIDs.contains(snapshot.sensorID) {
            guard snapshot.isActive else { continue }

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
        selectedReadingIDs = Set(out.filter { defaultSelected($0) }.map(\.id))
    }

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

    private func defaultSelected(_ c: CandidateReading) -> Bool {
        switch c {
        case .reading(let sensorID, _, let key, _, _):
            switch sensorID {
            case "com.mhds.enclave.sensors.wifi":        return key == "ssid"
            case "com.mhds.enclave.sensors.audiooutput": return key == "outputDevice"
            case "com.mhds.enclave.sensors.monitor":     return key == "displays"
            default: return false
            }
        case .place(.existing(let p)):
            return p.name == currentlyMatchedPlaceName()
        case .place(.captureCurrent):
            return currentlyMatchedPlaceName() == nil
        }
    }

    private func currentlyMatchedPlaceName() -> String? {
        guard let snap = store.snapshot(for: "com.mhds.enclave.sensors.location") else { return nil }
        for r in snap.readings where r.key == "currentPlace" {
            if case .string(let name) = r.value, !name.isEmpty {
                return name
            }
        }
        return nil
    }

    // MARK: Step 3 — Name + Trust (+ Match Mode when 2+ signals)

    private var stepConfirm: some View {
        Form {
            Section("Profile Name") {
                TextField("e.g. Home, Office, Café", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
            }

            Section("Trust Posture") {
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

            if selectedReadingIDs.count > 1 {
                Section("When to Activate") {
                    Picker("Require", selection: $matchMode) {
                        ForEach(WizardMatchMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(matchMode == .all
                         ? "Activates only when all \(selectedReadingIDs.count) selected signals match together."
                         : "Activates as soon as any one of the \(selectedReadingIDs.count) selected signals matches.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { nameFocused = true }
    }

    private var trustLevelHelp: String {
        switch trustLevel {
        case .trusted:
            return "Allows trust-gated actions to run while active. Reserve Trusted for environments you control."
        case .untrusted:
            return "Safe default — blocks trust-gated actions while still running normal automation."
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
        let combinator: LogicalCombinator = (matchMode == .all) ? .all : .any
        saving = true

        Task {
            var nodes: [ConditionNode] = []
            for candidate in picked {
                if let cond = await buildCondition(for: candidate, fallbackName: trimmedProfileName) {
                    nodes.append(.leaf(cond))
                }
            }
            let tree = ConditionGroup(combinator: combinator, children: nodes)

            guard let profile = await store.createProfile(
                name: trimmedProfileName,
                exclusive: false,
                trustLevel: trustLevel,
                conditionTree: tree
            ) else {
                saving = false
                return
            }

            saving = false
            onCreated(profile.id)
            dismiss()
        }
    }

    private func buildCondition(
        for c: CandidateReading,
        fallbackName: String
    ) async -> RuleCondition? {
        switch c {
        case .reading(let sensorID, _, let key, _, let value):
            return RuleCondition(
                sensorID: sensorID,
                readingKey: key,
                operatorID: defaultOperator(for: value),
                comparand: value
            )

        case .place(.existing(let place)):
            return RuleCondition(
                sensorID: "com.mhds.enclave.sensors.location",
                readingKey: "currentPlace",
                operatorID: "equals",
                comparand: .string(place.name)
            )

        case .place(.captureCurrent(let lat, let lon, let radius)):
            let placeName = newPlaceName.trimmingCharacters(in: .whitespaces).isEmpty
                ? fallbackName
                : newPlaceName.trimmingCharacters(in: .whitespaces)
            await store.createPlace(
                name: placeName,
                latitude: lat,
                longitude: lon,
                radiusMetres: radius
            )
            return RuleCondition(
                sensorID: "com.mhds.enclave.sensors.location",
                readingKey: "currentPlace",
                operatorID: "equals",
                comparand: .string(placeName)
            )
        }
    }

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
