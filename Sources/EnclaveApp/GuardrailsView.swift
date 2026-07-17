import SwiftUI
import EnclaveSDK

/// Manage global guardrails — always-on triggers that fire an action when the
/// environment's effective trust flips. Independent of profiles.
///
/// Editing model: a single sheet drives both "create" and "edit". The
/// `editorTarget` state carries an optional descriptor: `.new` opens the
/// sheet with empty fields, `.existing(g)` opens it pre-filled and saves in place.
struct GuardrailsView: View {

    @ObservedObject var store: EnclaveStore
    @State private var selectedID: UUID?
    @State private var editorTarget: EditorTarget?

    /// Discriminator for the shared create/edit sheet.
    /// Using an enum with `Identifiable` conformance lets us drive the sheet
    /// with `item:` rather than a Bool, which avoids stale-state races when
    /// the user closes and re-opens the editor quickly.
    private enum EditorTarget: Identifiable {
        case new
        case existing(Guardrail)

        var id: String {
            switch self {
            case .new: return "new"
            case .existing(let g): return g.id.uuidString
            }
        }

        var guardrail: Guardrail? {
            if case .existing(let g) = self { return g }
            return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if store.guardrails.isEmpty {
                empty
            } else {
                list
            }
        }
        .sheet(item: $editorTarget) { target in
            CreateGuardrailView(
                store: store,
                existing: target.guardrail
            ) { savedID in
                selectedID = savedID
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("Guardrails")
                    .font(.title2.weight(.semibold))
                Text("Actions that fire when the environment's trust level flips.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                editorTarget = .new
            } label: {
                Label("New Guardrail", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .padding()
    }

    // MARK: - Empty

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "shield")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text("No guardrails yet")
                .font(.title3.weight(.semibold))
            Text("Add one to react instantly when the environment becomes Trusted or Untrusted.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button {
                editorTarget = .new
            } label: {
                Label("New Guardrail", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - List

    private var list: some View {
        List(store.guardrails, id: \.id, selection: $selectedID) { g in
            row(g)
                // Double-click opens the editor. This is the primary edit
                // affordance because it matches how users edit rows in
                // Finder / Contacts / most macOS list-detail apps.
                .onTapGesture(count: 2) {
                    editorTarget = .existing(g)
                }
                .contextMenu {
                    Button("Edit…") { editorTarget = .existing(g) }
                    Button(g.enabled ? "Disable" : "Enable") {
                        Task { await store.setGuardrailEnabled(g, enabled: !g.enabled) }
                    }
                    Divider()
                    Button("Delete", role: .destructive) {
                        Task { await store.deleteGuardrail(g) }
                    }
                }
        }
        .listStyle(.inset)
    }

    private func row(_ g: Guardrail) -> some View {
        HStack(spacing: 12) {
            Image(systemName: g.trigger.symbolName)
                .foregroundStyle(g.enabled ? triggerColor(g.trigger) : .secondary)
                .font(.title3)

            VStack(alignment: .leading, spacing: 3) {
                Text(g.name)
                    .font(.body.weight(.medium))
                Text("\(g.trigger.displayName) → \(displayName(actionID: g.actionPluginID))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let last = g.lastTriggeredAt {
                    Text("Last fired \(last.formatted(.relative(presentation: .named)))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()

            // Explicit edit button on hover-visible area so users who don't
            // discover double-click still have an obvious affordance.
            Button {
                editorTarget = .existing(g)
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Edit guardrail")

            Toggle("", isOn: Binding(
                get: { g.enabled },
                set: { on in Task { await store.setGuardrailEnabled(g, enabled: on) } }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())  // full-row hit target for double-click
    }

    private func triggerColor(_ trigger: GuardrailTrigger) -> Color {
        switch trigger {
        case .becomesTrusted:   return .green
        case .becomesUntrusted: return .orange
        }
    }

    private func displayName(actionID: String) -> String {
        store.actionType(for: actionID)?.displayName ?? actionID
    }
}
