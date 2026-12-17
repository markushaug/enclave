import SwiftUI
import AppKit
import EnclaveSDK

/// Sheet for creating or editing a boolean `RuleCondition` inside a profile or notification rule.
struct CreateRuleView: View {

    @ObservedObject var store: EnclaveStore
    let existingCondition: RuleCondition?
    let onCommit: (RuleCondition) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var sensorID        = ""
    @State private var readingKey      = ""
    @State private var operatorID      = ""
    @State private var comparandString = ""
    @State private var negate          = false
    @State private var condEnabled     = true

    private var isEditing: Bool { existingCondition != nil }

    init(
        store: EnclaveStore,
        existingCondition: RuleCondition? = nil,
        onCommit: @escaping (RuleCondition) -> Void
    ) {
        self.store             = store
        self.existingCondition = existingCondition
        self.onCommit          = onCommit

        if let c = existingCondition {
            _sensorID        = State(initialValue: c.sensorID)
            _readingKey      = State(initialValue: c.readingKey)
            _operatorID      = State(initialValue: c.operatorID)
            _comparandString = State(initialValue: Self.comparandToString(c.comparand))
            _negate          = State(initialValue: c.negate)
            _condEnabled     = State(initialValue: c.enabled)
        }
    }

    private static func comparandToString(_ value: ObservationValue) -> String {
        switch value {
        case .boolean(let b): return b ? "true" : "false"
        case .number(let n):
            return n.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(n)) : String(n)
        case .strings(let arr): return arr.joined(separator: ", ")
        case .string(let s): return s
        }
    }

    // MARK: - Derived

    private var isDynamic: Bool            { store.dynamicSensorIDs.contains(sensorID) }
    private var isFilePresence: Bool       { sensorID == "com.mhds.enclave.sensors.filepresence" }
    private var isBluetooth: Bool          { sensorID == "com.mhds.enclave.sensors.bluetooth" }
    private var isRunningApplication: Bool { sensorID == "com.mhds.enclave.sensors.runningapplication" }
    private var isBonjourSensor: Bool      { sensorID == "com.mhds.enclave.sensors.hostavailability" }
    private var isPlaceReading: Bool       { sensorID == "com.mhds.enclave.sensors.location" && readingKey == "currentPlace" }

    private var discoveredBonjourDevices: [String] {
        guard isBonjourSensor else { return [] }
        return (selectedSnapshot?.readings.map(\.label) ?? []).sorted()
    }

    private var runningUserApps: [(name: String, bundleID: String)] {
        NSWorkspace.shared.runningApplications
            .compactMap { app -> (String, String)? in
                guard app.activationPolicy == .regular,
                      let name = app.localizedName,
                      let bid  = app.bundleIdentifier else { return nil }
                return (name, bid)
            }
            .sorted { $0.0 < $1.0 }
    }

    private var bluetoothDeviceReadings: [SensorReading] {
        guard isBluetooth, let snap = selectedSnapshot else { return [] }
        return snap.readings.filter { $0.key != "devices" && $0.key != "powered" }
    }

    private var selectedSnapshot: SensorSnapshot? {
        store.snapshot(for: sensorID)
    }

    private var selectedReading: SensorReading? {
        selectedSnapshot?.readings.first { $0.key == readingKey }
    }

    private var valueType: String {
        if let r = selectedReading { return store.valueType(r.value) }
        if isDynamic { return "boolean" }
        if let existing = existingCondition { return store.valueType(existing.comparand) }
        return "string"
    }

    private var availableOperators: [OperatorDescriptor] {
        store.operators(for: valueType)
    }

    private var requiresComparand: Bool {
        operatorID != "isTrue" && operatorID != "isFalse"
    }

    private var canSave: Bool {
        !sensorID.isEmpty
            && !readingKey.trimmingCharacters(in: .whitespaces).isEmpty
            && !operatorID.isEmpty
            && (!requiresComparand || !comparandString.isEmpty)
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isEditing ? "Edit Condition" : "Add Condition")
                .font(.title3.weight(.semibold))

            Form {
                sensorSection
                readingKeySection
                if !readingKey.trimmingCharacters(in: .whitespaces).isEmpty {
                    conditionSection
                }
                if isEditing {
                    Section("Status") {
                        Toggle("Condition enabled", isOn: $condEnabled)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isEditing ? "Save" : "Add Condition") { commit() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 470, height: isEditing ? 460 : 420)
        .onAppear { if !isEditing { seedInitialSensor() } }
    }

    // MARK: - Sections

    private var sensorSection: some View {
        Section("Sensor") {
            Picker("Source", selection: $sensorID) {
                Text("Choose…").tag("")
                ForEach(store.snapshots.sorted(by: { $0.displayName < $1.displayName }), id: \.sensorID) { snap in
                    Text(snap.displayName).tag(snap.sensorID)
                }
            }
            .onChange(of: sensorID) { oldVal, newVal in
                guard oldVal != newVal else { return }
                resetBelowSensor()
            }
        }
    }

    @ViewBuilder
    private var readingKeySection: some View {
        if !sensorID.isEmpty {
            Section("Signal") {
                if isBluetooth {
                    bluetoothDevicePicker
                } else if isRunningApplication {
                    runningApplicationPicker
                } else if isBonjourSensor {
                    bonjourDevicePicker
                } else if isDynamic {
                    dynamicKeyField
                } else if let snap = selectedSnapshot {
                    staticKeyPicker(snap)
                }
            }
        }
    }

    @ViewBuilder
    private var bluetoothDevicePicker: some View {
        if bluetoothDeviceReadings.isEmpty {
            Text("No paired Bluetooth devices found.")
                .foregroundStyle(.secondary)
                .font(.callout)
        } else {
            Picker("Device", selection: $readingKey) {
                Text("Choose…").tag("")
                ForEach(bluetoothDeviceReadings, id: \.key) { reading in
                    let isConnected = reading.value == .boolean(true)
                    Text("\(reading.label) (\(isConnected ? "Connected" : "Disconnected"))")
                        .tag(reading.key)
                }
            }
            .onChange(of: readingKey) { oldVal, newVal in
                guard oldVal != newVal else { return }
                resetBelowKey()
                comparandString = "true"
                seedOperator()
            }
        }
    }

    @ViewBuilder
    private var runningApplicationPicker: some View {
        let apps = runningUserApps
        if !apps.isEmpty {
            Picker("Running App", selection: $readingKey) {
                Text("Choose…").tag("")
                ForEach(apps, id: \.bundleID) { app in
                    Text(app.name).tag(app.bundleID)
                }
            }
            .onChange(of: readingKey) { oldVal, newVal in
                guard oldVal != newVal else { return }
                resetBelowKey()
                if !newVal.isEmpty {
                    comparandString = "true"
                    seedOperator()
                }
            }
        }

        LabeledContent("Bundle ID") {
            TextField("com.apple.Safari", text: $readingKey)
                .textFieldStyle(.roundedBorder)
                .onChange(of: readingKey) { _, newVal in
                    if operatorID.isEmpty && !newVal.isEmpty {
                        comparandString = "true"
                        seedOperator()
                    }
                }
        }
    }

    @ViewBuilder
    private var bonjourDevicePicker: some View {
        let devices = discoveredBonjourDevices
        if !devices.isEmpty {
            Picker("Discovered", selection: $readingKey) {
                Text("Choose…").tag("")
                ForEach(devices, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            .onChange(of: readingKey) { oldVal, newVal in
                guard oldVal != newVal else { return }
                resetBelowKey()
                if !newVal.isEmpty {
                    comparandString = "true"
                    seedOperator()
                }
            }
        }

        LabeledContent("Device Name") {
            TextField("My NAS", text: $readingKey)
                .textFieldStyle(.roundedBorder)
                .onChange(of: readingKey) { _, newVal in
                    if operatorID.isEmpty && !newVal.isEmpty {
                        comparandString = "true"
                        seedOperator()
                    }
                }
        }
    }

    private var dynamicKeyField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField(dynamicKeyPlaceholder, text: $readingKey)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: readingKey) { _, newVal in
                        if operatorID.isEmpty && !newVal.isEmpty {
                            comparandString = "true"
                            seedOperator()
                        }
                    }

                if isFilePresence {
                    Button("Browse…") { browseForFile() }
                        .controlSize(.small)
                }
            }
            Text(dynamicKeyHint)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func staticKeyPicker(_ snap: SensorSnapshot) -> some View {
        Group {
            Picker("Property", selection: $readingKey) {
                Text("Choose…").tag("")
                ForEach(snap.readings, id: \.key) { r in
                    Text(r.label).tag(r.key)
                }
            }
            .onChange(of: readingKey) { oldVal, newVal in
                guard oldVal != newVal else { return }
                resetBelowKey()
                if let r = selectedReading {
                    if isPlaceReading, comparandString.isEmpty, let firstPlace = store.places.first {
                        comparandString = firstPlace.name
                    } else {
                        comparandString = r.value.description
                    }
                    operatorID = store.operators(for: store.valueType(r.value)).first?.id ?? ""
                }
            }

            if let r = selectedReading, !r.value.description.isEmpty {
                LabeledContent("Current") {
                    Text(r.value.description)
                        .foregroundStyle(.secondary)
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var conditionSection: some View {
        Section("Comparison") {
            if !availableOperators.isEmpty {
                Picker("Operator", selection: $operatorID) {
                    ForEach(availableOperators) { op in
                        Text(friendlyOperatorName(op)).tag(op.id)
                    }
                }
                .onAppear { seedOperator() }
            }

            if requiresComparand {
                comparandField
            }

            Toggle("Invert match (NOT)", isOn: $negate)
        }
    }

    private func friendlyOperatorName(_ op: OperatorDescriptor) -> String {
        switch op.id {
        case "equals":             return "Equals (=)"
        case "notEquals":          return "Does not equal (≠)"
        case "greaterThan":        return "Greater than (>)"
        case "lessThan":           return "Less than (<)"
        case "greaterThanOrEqual": return "At least (≥)"
        case "lessThanOrEqual":    return "At most (≤)"
        default:                   return op.label
        }
    }

    private var booleanLabels: (trueLabel: String, falseLabel: String) {
        switch sensorID {
        case "com.mhds.enclave.sensors.networklink",
             "com.mhds.enclave.sensors.usb":
            return ("Connected", "Not connected")
        case "com.mhds.enclave.sensors.bluetooth":
            return readingKey == "powered"
                ? ("Powered on", "Powered off")
                : ("Connected", "Not connected")
        case "com.mhds.enclave.sensors.mountedvolume":
            return ("Mounted", "Not mounted")
        case "com.mhds.enclave.sensors.filepresence",
             "com.mhds.enclave.sensors.hostavailability":
            return ("Present", "Not present")
        case "com.mhds.enclave.sensors.runningapplication":
            return ("Running", "Not running")
        case "com.mhds.enclave.sensors.screenlock":
            return ("Locked", "Unlocked")
        case "com.mhds.enclave.sensors.laptoplid":
            return ("Closed", "Open")
        case "com.mhds.enclave.sensors.camera",
             "com.mhds.enclave.sensors.microphone":
            return ("Active", "Inactive")
        case "com.mhds.enclave.sensors.arpwatch":
            return ("Anomaly", "Normal")
        default:
            return ("True", "False")
        }
    }

    private var enumeratedStringOptions: [(label: String, value: String)]? {
        switch (sensorID, readingKey) {
        case ("com.mhds.enclave.sensors.power", "source"):
            return [("AC Power (plugged in)", "ac"),
                    ("Battery (unplugged)",   "battery")]
        default:
            return nil
        }
    }

    @ViewBuilder
    private var comparandField: some View {
        if isPlaceReading && !store.places.isEmpty {
            Picker("Place", selection: $comparandString) {
                if !store.places.contains(where: { $0.name == comparandString }) && !comparandString.isEmpty {
                    Text(comparandString).tag(comparandString)
                }
                ForEach(store.places) { place in
                    Text(place.name).tag(place.name)
                }
            }
            .onAppear {
                if comparandString.isEmpty, let first = store.places.first {
                    comparandString = first.name
                }
            }
        } else if let options = enumeratedStringOptions {
            Picker("Value", selection: $comparandString) {
                ForEach(options, id: \.value) { opt in
                    Text(opt.label).tag(opt.value)
                }
            }
            .pickerStyle(.radioGroup)
            .onAppear { if comparandString.isEmpty { comparandString = options.first?.value ?? "" } }
        } else {
            switch valueType {
            case "boolean":
                let labels = booleanLabels
                Picker("State", selection: $comparandString) {
                    Text(labels.trueLabel).tag("true")
                    Text(labels.falseLabel).tag("false")
                }
                .pickerStyle(.segmented)
                .onAppear { if comparandString.isEmpty { comparandString = "true" } }

            case "number":
                LabeledContent("Value") {
                    TextField("0", text: $comparandString)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 140)
                }

            default:
                LabeledContent("Value") {
                    TextField("Expected value", text: $comparandString)
                        .textFieldStyle(.roundedBorder)
                }
            }
        }
    }

    private var dynamicKeyPlaceholder: String {
        switch sensorID {
        case "com.mhds.enclave.sensors.filepresence":
            return "/path/to/file"
        case "com.mhds.enclave.sensors.usb":
            return "vendorID:productID (e.g. 05ac:12a8)"
        default:
            return "key"
        }
    }

    private var dynamicKeyHint: String {
        switch sensorID {
        case "com.mhds.enclave.sensors.filepresence":
            return "Absolute path to the file or folder to watch."
        case "com.mhds.enclave.sensors.usb":
            return "USB vendor and product ID in hex, separated by a colon."
        default:
            return "Reading key for this sensor."
        }
    }

    private func browseForFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose a file or folder to watch"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            readingKey = url.path
            comparandString = "true"
            seedOperator()
        }
    }

    private func resetBelowSensor() {
        readingKey = ""
        operatorID = ""
        comparandString = ""
    }

    private func resetBelowKey() {
        operatorID = ""
        comparandString = ""
    }

    private func seedOperator() {
        if operatorID.isEmpty || !availableOperators.contains(where: { $0.id == operatorID }) {
            operatorID = availableOperators.first?.id ?? ""
        }
    }

    private func seedInitialSensor() {
        if sensorID.isEmpty,
           let wifi = store.snapshots.first(where: { $0.sensorID == "com.mhds.enclave.sensors.wifi" }) ?? store.snapshots.first {
            sensorID = wifi.sensorID
        }
    }

    private func commit() {
        let trimmedKey = readingKey.trimmingCharacters(in: .whitespaces)
        guard let comparand = makeComparand() else { return }

        let result = RuleCondition(
            id: existingCondition?.id ?? UUID(),
            sensorID: sensorID,
            readingKey: trimmedKey,
            operatorID: operatorID,
            comparand: comparand,
            evaluatorID: existingCondition?.evaluatorID ?? "com.mhds.enclave.evaluator.basic",
            negate: negate,
            enabled: condEnabled
        )
        onCommit(result)
        dismiss()
    }

    private func makeComparand() -> ObservationValue? {
        if !requiresComparand {
            return .boolean(operatorID == "isTrue")
        }
        switch valueType {
        case "boolean":
            return .boolean(comparandString == "true")
        case "number":
            guard let d = Double(comparandString) else { return nil }
            return .number(d)
        case "strings":
            let parts = comparandString
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if (operatorID == "contains" || operatorID == "notContains"), parts.count == 1 {
                return .string(parts[0])
            }
            return .strings(parts)
        default:
            return .string(comparandString)
        }
    }
}

extension OperatorDescriptor: Identifiable {}
