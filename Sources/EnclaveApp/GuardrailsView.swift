import SwiftUI
import EnclaveSDK

/// Manage global guardrails — always-on triggers that fire an action when a
/// sensor condition first becomes true. Independent of profiles.
struct GuardrailsView: View {

    @ObservedObject var store: EnclaveStore
    @State private var showingCreate = false
    @State private var selectedID: UUID?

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
        .sheet(isPresented: $showingCreate) {
            CreateGuardrailView(store: store) { newID in
                selectedID = newID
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
                Text("Global triggers that fire an action when a sensor condition first becomes true.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showingCreate = true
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
            Text("Add one to react instantly when your lid closes, a camera turns on, or an unknown device connects.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button {
                showingCreate = true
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
                .contextMenu {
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

            Toggle("", isOn: Binding(
                get: { g.enabled },
                set: { on in Task { await store.setGuardrailEnabled(g, enabled: on) } }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
        }
        .padding(.vertical, 4)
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
