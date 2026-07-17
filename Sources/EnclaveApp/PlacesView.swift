import SwiftUI
import CoreLocation
import EnclaveSDK

/// Manage user-defined Places: named geographic locations with a fuzz radius.
///
/// Places replace raw coordinate comparisons in Location-based rules. A rule
/// says `currentPlace equals "Home"` instead of doing floating-point maths
/// against a moving GPS fix, so walking around a room / floor / building
/// doesn't flip your profile off.
struct PlacesView: View {

    @ObservedObject var store: EnclaveStore
    @State private var editorTarget: EditorTarget?
    @State private var selectedID: UUID?

    private enum EditorTarget: Identifiable {
        case new
        case existing(Place)

        var id: String {
            switch self {
            case .new: return "new"
            case .existing(let p): return p.id.uuidString
            }
        }

        var place: Place? {
            if case .existing(let p) = self { return p }
            return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if store.places.isEmpty {
                empty
            } else {
                list
            }
        }
        .sheet(item: $editorTarget) { target in
            PlaceEditorView(store: store, existing: target.place) { savedID in
                selectedID = savedID
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.and.ellipse")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("Places")
                    .font(.title2.weight(.semibold))
                Text("Named locations with a fuzz radius. Rules match on 'currentPlace' rather than raw coordinates.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                editorTarget = .new
            } label: {
                Label("New Place", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    // MARK: - Empty state

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "mappin.slash")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text("No places yet")
                .font(.title3.weight(.semibold))
            Text("Add a place to make location-based rules robust against GPS drift.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button {
                editorTarget = .new
            } label: {
                Label("New Place from Current Location", systemImage: "location")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - List

    private var list: some View {
        List(store.places, id: \.id, selection: $selectedID) { p in
            row(p)
                .onTapGesture(count: 2) { editorTarget = .existing(p) }
                .contextMenu {
                    Button("Edit…") { editorTarget = .existing(p) }
                    Divider()
                    Button("Delete", role: .destructive) {
                        Task { await store.deletePlace(p) }
                    }
                }
        }
        .listStyle(.inset)
    }

    private func row(_ p: Place) -> some View {
        let isMatched = currentlyMatched(p)
        return HStack(spacing: 12) {
            Image(systemName: isMatched ? "mappin.circle.fill" : "mappin.circle")
                .font(.title3)
                .foregroundStyle(isMatched ? Color.accentColor : .secondary)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(p.name)
                        .font(.body.weight(.medium))
                    if isMatched {
                        Text("You're here")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(String(format: "%.5f, %.5f  ·  radius %d m",
                            p.latitude, p.longitude, Int(p.radiusMetres)))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()

            Button {
                editorTarget = .existing(p)
            } label: {
                Image(systemName: "pencil").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Edit place")
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    /// True when the LocationSensor's latest snapshot reports this place as
    /// the current match. Reads from the store's cached snapshot list.
    private func currentlyMatched(_ p: Place) -> Bool {
        guard let snap = store.snapshot(for: "com.mhds.enclave.sensors.location") else { return false }
        guard let reading = snap.readings.first(where: { $0.key == "currentPlace" }) else { return false }
        if case .string(let name) = reading.value {
            return name == p.name
        }
        return false
    }
}
