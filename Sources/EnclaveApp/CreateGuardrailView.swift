import SwiftUI
import EnclaveSDK

/// Sheet for creating a new trust-transition guardrail.
///
/// Reduced to three concerns:
///   1. When — Becomes Trusted / Becomes Untrusted.
///   2. Do   — pick an action plugin.
///   3. Configure — fill in the plugin's config fields.
///
/// No sensor picker, no comparand, no separate trust gate. The trigger IS the trust condition.
struct CreateGuardrailView: View {

    @ObservedObject var store: EnclaveStore
    let onCreated: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var trigger: GuardrailTrigger = .becomesUntrusted
    @State private var actionPluginID = ""
    @State private var actionConfig: [String: String] = [:]

    private var selectedActionType: ActionTypeInfo? {
        store.actionType(for: actionPluginID)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
        && !actionPluginID.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("New Guardrail")
                .font(.title2.weight(.semibold))
                .padding(.top, 20)
                .padding(.horizontal, 20)

            Form {
                Section("Name") {
                    TextField("e.g. Lock 1Password when leaving trusted network", text: $name)
                }

                Section("When") {
                    Picker("Trigger", selection: $trigger) {
                        ForEach(GuardrailTrigger.allCases, id: \.self) { t in
                            Label(t.displayName, systemImage: t.symbolName).tag(t)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Do") {
                    Picker("Action", selection: $actionPluginID) {
                        Text("Choose…").tag("")
                        ForEach(store.actionTypes.sorted(by: { $0.displayName < $1.displayName })) { t in
                            Text(t.displayName).tag(t.id)
                        }
                    }
                    .onChange(of: actionPluginID) { _ in
                        actionConfig = [:]
                        for d in selectedActionType?.configDescriptors ?? [] {
                            if let def = d.defaultValue { actionConfig[d.key] = def }
                        }
                    }

                    if let type = selectedActionType {
                        ForEach(type.configDescriptors, id: \.key) { desc in
                            VStack(alignment: .leading, spacing: 2) {
                                TextField(
                                    desc.label,
                                    text: Binding(
                                        get: { actionConfig[desc.key] ?? "" },
                                        set: { actionConfig[desc.key] = $0 }
                                    )
                                )
                                if !desc.description.isEmpty {
                                    Text(desc.description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
            .padding()
        }
        .frame(width: 560, height: 480)
    }

    private func save() {
        Task {
            await store.createGuardrail(
                name: name.trimmingCharacters(in: .whitespaces),
                trigger: trigger,
                actionPluginID: actionPluginID,
                actionConfig: actionConfig.filter { !$0.value.isEmpty }
            )
            if let last = store.guardrails.last {
                onCreated(last.id)
            }
            dismiss()
        }
    }
}
