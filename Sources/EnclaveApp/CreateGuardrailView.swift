import SwiftUI
import EnclaveSDK

/// Sheet for creating or editing a trust-transition guardrail.
///
/// Reduced to three concerns:
///   1. When — Becomes Trusted / Becomes Untrusted.
///   2. Do   — pick an action plugin.
///   3. Configure — fill in the plugin's config fields.
///
/// No sensor picker, no comparand, no separate trust gate. The trigger IS the
/// trust condition.
///
/// The same view backs both flows: pass `existing: nil` for create, or a
/// concrete `Guardrail` to edit. The button label and dismiss action change
/// accordingly; everything else is shared.
struct CreateGuardrailView: View {

    @ObservedObject var store: EnclaveStore
    /// If non-nil, the sheet edits this guardrail in place instead of creating.
    let existing: Guardrail?
    /// Called after a successful save with the resulting guardrail's ID.
    let onSaved: (UUID) -> Void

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

    private var isEditing: Bool { existing != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(isEditing ? "Edit Guardrail" : "New Guardrail")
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
                    .onChange(of: actionPluginID) { newValue in
                        // Only reset config on genuine user changes — don't
                        // wipe the values we just loaded from `existing`.
                        if newValue != existing?.actionPluginID {
                            actionConfig = [:]
                            for d in selectedActionType?.configDescriptors ?? [] {
                                if let def = d.defaultValue { actionConfig[d.key] = def }
                            }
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
                Button(isEditing ? "Save" : "Create") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
            .padding()
        }
        .frame(width: 560, height: 480)
        .onAppear(perform: loadExisting)
    }

    /// Populate all fields from `existing` on first appearance. No-op for create.
    private func loadExisting() {
        guard let g = existing else { return }
        name           = g.name
        trigger        = g.trigger
        actionPluginID = g.actionPluginID
        actionConfig   = g.actionConfig
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let cleanedConfig = actionConfig.filter { !$0.value.isEmpty }

        Task {
            if let existing {
                await store.updateGuardrail(
                    existing,
                    name: trimmedName,
                    trigger: trigger,
                    actionPluginID: actionPluginID,
                    actionConfig: cleanedConfig
                )
                onSaved(existing.id)
            } else {
                await store.createGuardrail(
                    name: trimmedName,
                    trigger: trigger,
                    actionPluginID: actionPluginID,
                    actionConfig: cleanedConfig
                )
                if let last = store.guardrails.last {
                    onSaved(last.id)
                }
            }
            dismiss()
        }
    }
}
