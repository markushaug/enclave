import SwiftUI
import EnclaveSDK

extension SensorReading: Identifiable {
    public var id: String { key }
}

/// Displays all loaded sensors and live readings for inspection.
struct SensorsTabView: View {

    @ObservedObject var store: EnclaveStore
    @State private var selectedSensorID: String?
    @State private var filterText = ""

    private var sortedSnapshots: [SensorSnapshot] {
        let base = store.snapshots.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        let q = filterText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.displayName.localizedCaseInsensitiveContains(q)
            || $0.readings.contains {
                $0.label.localizedCaseInsensitiveContains(q)
                || $0.value.description.localizedCaseInsensitiveContains(q)
            }
        }
    }

    var body: some View {
        HSplitView {
            sensorList
                .frame(minWidth: 195, idealWidth: 220, maxWidth: 260)

            if let id = selectedSensorID, let snapshot = store.snapshot(for: id) {
                sensorDetail(snapshot)
            } else {
                Text("Select a sensor to inspect live readings")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if selectedSensorID == nil {
                selectedSensorID = sortedSnapshots.first?.sensorID
            }
        }
        .onChange(of: store.snapshots.count) { _, _ in
            if let id = selectedSensorID, store.snapshot(for: id) == nil {
                selectedSensorID = sortedSnapshots.first?.sensorID
            } else if selectedSensorID == nil {
                selectedSensorID = sortedSnapshots.first?.sensorID
            }
        }
    }

    // MARK: - Sensor list

    private var sensorList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                TextField("Filter sensors", text: $filterText)
                    .textFieldStyle(.plain)
                    .font(.callout)
                if !filterText.isEmpty {
                    Button {
                        filterText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)

            Divider()

            List(sortedSnapshots, id: \.sensorID, selection: $selectedSensorID) { snapshot in
                HStack(spacing: 8) {
                    Circle()
                        .fill(snapshot.isActive ? Color.green : Color.secondary.opacity(0.4))
                        .frame(width: 7, height: 7)
                    Text(snapshot.displayName)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .listStyle(.sidebar)

            Divider()
            HStack {
                Text("\(store.snapshots.count) sensors")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: { Task { await store.refreshSnapshots() } }) {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh sensor readings")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
    }

    // MARK: - Sensor detail

    private func sensorDetail(_ snapshot: SensorSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(snapshot.displayName)
                    .font(.title3.weight(.semibold))
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(snapshot.isActive ? Color.green : Color.secondary.opacity(0.4))
                        .frame(width: 8, height: 8)
                    Text(snapshot.isActive ? "Active" : "Inactive")
                        .font(.caption)
                        .foregroundStyle(snapshot.isActive ? .primary : .secondary)
                }
            }
            .padding(14)

            Divider()

            if snapshot.readings.isEmpty {
                VStack(spacing: 6) {
                    Text("No readings yet")
                        .foregroundStyle(.secondary)
                    if store.dynamicSensorIDs.contains(snapshot.sensorID) {
                        Text("This sensor begins reporting once a profile rule references a specific target.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(snapshot.readings) {
                    TableColumn("Signal") { r in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.label)
                            Text(r.key)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .width(min: 140, ideal: 190, max: 260)

                    TableColumn("Current Value") { r in
                        Text(r.value.description.isEmpty ? "—" : r.value.description)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }

            Divider()
            HStack {
                Text("Updated \(snapshot.capturedAt.formatted(date: .omitted, time: .standard))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(snapshot.sensorID)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
    }
}
