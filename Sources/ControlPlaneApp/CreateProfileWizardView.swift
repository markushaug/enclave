import SwiftUI
import ControlPlaneSDK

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
            "com.controlplane.sensors.wifi",
            "com.controlplane.sensors.networklink",
            "com.controlplane.sensors.ipaddress",
            "com.controlplane.sensors.dns",
        ]
    ),
    SensorCategory(
        id: "location",
        title: "Location",
        symbol: "location",
        sensorIDs: [
            "com.controlplane.sensors.location",
        ]
    ),
    SensorCategory(
        id: "displays",
        title: "Displays & Peripherals",
        symbol: "display",
        sensorIDs: [
            "com.controlplane.sensors.monitor",
            "com.controlplane.sensors.usb",
            "com.controlplane.sensors.bluetooth",
            "com.controlplane.sensors.audiooutput",
        ]
    ),
    SensorCategory(
        id: "power",
        title: "Power & Lid",
        symbol: "bolt",
        sensorIDs: [
            "com.controlplane.sensors.power",
            "com.controlplane.sensors.laptoplid",
        ]
    ),
    SensorCategory(
        id: "workspace",
        title: "Workspace",
        symbol: "app.badge",
        sensorIDs: [
            "com.controlplane.sensors.activeapplication",
            "com.controlplane.sensors.mountedvolume",
            "com.controlplane.sensors.screenlock",
        ]
    ),
    SensorCategory(
        id: "time",
        title: "Time",
        symbol: "clock",
        sensorIDs: [
            "com.controlplane.sensors.timeofday",
        ]
    ),
]

// MARK: - Snapshot picker model

/// One captured reading the user might choose to turn into a rule.
private struct CandidateReading: Identifiable {
    var id: String { "\(sensorID)::\(readingKey)" }
    let sensorID: String
    let sensorDisplayName: String
    let readingKey: String
    let readingLabel: String
    let value: ObservationValue
}

// MARK: - Wizard

/// Three-step wizard: pick categories → pick which readings to encode → name + trust.
struct CreateProfileWizardView: View {

    @ObservedObject var store: ControlPlaneStore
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
    @State private var trustLevel: TrustLevel = .unknown
    @State private var confidenceThreshold: Double = 1.0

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
        case 1: return "Confirm the current values ControlPlane will match on."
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
        let grouped = Dictionary(grouping: candidates) { $0.sensorDisplayName }
        return grouped
            .map { ($0.key, $0.value.sorted { $0.readingLabel < $1.readingLabel }) }
            .sorted { $0.0 < $1.0 }
    }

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
                Text(c.readingLabel)
                    .font(.callout)
                Text(c.value.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if selectedReadingIDs.contains(c.id) {
                selectedReadingIDs.remove(c.id)
            } else {
                selectedReadingIDs.insert(c.id)
            }
        }
    }

    /// Refresh the candidate reading list based on which categories are checked
    /// and which readings are currently interesting (skip empty strings, empty arrays).
    private func rebuildCandidates() {
        let sensorIDs = Set(
            selectedCategoryIDs.flatMap { catID in
                sensorCategories.first { $0.id == catID }?.sensorIDs ?? []
            }
        )

        var out: [CandidateReading] = []
        for snapshot in store.snapshots where sensorIDs.contains(snapshot.sensorID) {
            guard snapshot.isActive else { continue }
            for reading in snapshot.readings {
                guard isInterestingValue(reading.value) else { continue }
                out.append(CandidateReading(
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

    private func isInterestingValue(_ value: ObservationValue) -> Bool {
        switch value {
        case .string(let s):  return !s.isEmpty
        case .strings(let a): return !a.isEmpty
        case .boolean:        return true
        case .number:         return true
        }
    }

    /// Which readings should be checked by default. Bias toward one signal per sensor
    /// rather than every reading — otherwise a fresh profile has 20 rules attached.
    private func defaultSelected(_ c: CandidateReading) -> Bool {
        switch c.sensorID {
        case "com.controlplane.sensors.wifi":
            return c.readingKey == "ssid"
        case "com.controlplane.sensors.location":
            return c.readingKey == "coordinate"
        case "com.controlplane.sensors.audiooutput":
            return c.readingKey == "outputDevice"
        case "com.controlplane.sensors.monitor":
            return c.readingKey == "displays"
        default:
            return false
        }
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
        case .trusted:   return "Sensitive actions (like unlocking a password vault) will be allowed to run when this profile is active."
        case .untrusted: return "Sensitive actions will be blocked. Use this for public networks or unknown environments."
        case .unknown:   return "No opinion. Sensitive actions gated on trust will not run."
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
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let picked = candidates.filter { selectedReadingIDs.contains($0.id) }
        saving = true

        Task {
            guard let profile = await store.createProfile(
                name: trimmed,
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
                await store.createRule(
                    name: "\(candidate.sensorDisplayName): \(candidate.readingLabel)",
                    profileID: profile.id,
                    sensorID: candidate.sensorID,
                    readingKey: candidate.readingKey,
                    operatorID: defaultOperator(for: candidate.value),
                    comparand: candidate.value,
                    weight: ruleWeight
                )
            }

            saving = false
            onCreated(profile.id)
            dismiss()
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
