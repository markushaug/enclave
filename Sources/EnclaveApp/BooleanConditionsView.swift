import SwiftUI
import EnclaveSDK

/// Visual editor for a boolean `ConditionGroup` tree (`ALL (AND)` / `ANY (OR)` / `NONE (NOT)`),
/// supporting arbitrary nested subgroups, live per-condition green/red evaluation badges,
/// and live sensor value previews.
struct BooleanConditionsEditorView: View {

    let rootGroup: ConditionGroup
    @ObservedObject var store: EnclaveStore
    let onChange: (ConditionGroup) -> Void

    @State private var addTargetGroupID: UUID?
    @State private var editingCondition: RuleCondition?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                groupCard(rootGroup, depth: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .sheet(isPresented: Binding(
            get: { addTargetGroupID != nil },
            set: { if !$0 { addTargetGroupID = nil } }
        )) {
            if let targetID = addTargetGroupID {
                CreateRuleView(store: store, existingCondition: nil) { newCondition in
                    let updated = rootGroup.appending(.leaf(newCondition), toGroup: targetID)
                    onChange(updated)
                }
            }
        }
        .sheet(item: $editingCondition) { cond in
            CreateRuleView(store: store, existingCondition: cond) { updatedCond in
                let updated = rootGroup.updatingLeaf(updatedCond)
                onChange(updated)
            }
        }
    }

    // MARK: - Recursive Group Renderer

    private func groupCard(_ group: ConditionGroup, depth: Int) -> AnyView {
        let groupMatched = store.ruleMatches[group.id]
        let borderColor: Color = {
            switch group.combinator {
            case .all:  return .accentColor.opacity(0.28)
            case .any:  return .purple.opacity(0.32)
            case .none: return .orange.opacity(0.35)
            }
        }()

        return AnyView(
            VStack(alignment: .leading, spacing: 10) {
                // Group Header
                HStack(spacing: 8) {
                    Menu {
                        ForEach(LogicalCombinator.allCases, id: \.self) { comb in
                            Button {
                                onChange(rootGroup.settingCombinator(comb, forGroup: group.id))
                            } label: {
                                Label(
                                    comb.sentenceDescription,
                                    systemImage: group.combinator == comb ? "checkmark" : "circle"
                                )
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(group.combinator.shortTitle)
                                .font(.caption.weight(.bold))
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(combinatorTint(group.combinator).opacity(0.15))
                        )
                        .foregroundStyle(combinatorTint(group.combinator))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Text(group.combinator.sentenceDescription)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if group.hasEnabledConditions, let matched = groupMatched {
                        HStack(spacing: 4) {
                            Image(systemName: matched ? "checkmark.circle.fill" : "xmark.circle.fill")
                            Text(matched ? "True" : "False")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(matched ? .green : .secondary)
                    }

                    Spacer()

                    Button {
                        addTargetGroupID = group.id
                    } label: {
                        Label("Condition", systemImage: "plus")
                            .font(.caption)
                    }
                    .controlSize(.small)

                    if depth < 3 {
                        Button {
                            let defaultSubComb: LogicalCombinator = (group.combinator == .all) ? .any : .all
                            let sub = ConditionGroup(combinator: defaultSubComb, children: [])
                            onChange(rootGroup.appending(.group(sub), toGroup: group.id))
                        } label: {
                            Label("Group", systemImage: "rectangle.stack.badge.plus")
                                .font(.caption)
                        }
                        .controlSize(.small)
                        .help("Add a nested AND / OR / NOT subgroup")
                    }

                    if depth > 0 {
                        Button(role: .destructive) {
                            onChange(rootGroup.removingNode(group.id))
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Remove subgroup")
                    }
                }

                if group.children.isEmpty {
                    emptyGroupPlaceholder(groupID: group.id, isRoot: depth == 0)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(group.children.enumerated()), id: \.element.id) { index, child in
                            if index > 0 {
                                HStack {
                                    Text(connectorWord(for: group.combinator))
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(combinatorTint(group.combinator).opacity(0.85))
                                        .padding(.leading, 28)
                                    Spacer()
                                }
                            }
                            switch child {
                            case .leaf(let cond):
                                conditionRow(cond)
                            case .group(let sub):
                                groupCard(sub, depth: depth + 1)
                                    .padding(.leading, 14)
                            }
                        }
                    }
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(depth == 0 ? Color.secondary.opacity(0.05) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            )
        )
    }

    private func emptyGroupPlaceholder(groupID: UUID, isRoot: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checklist")
                .foregroundStyle(.secondary)
            Text(isRoot
                 ? "No conditions yet — add sensor conditions or edit in the YAML tab."
                 : "Empty subgroup — add conditions to activate this clause.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Add Condition") {
                addTargetGroupID = groupID
            }
            .controlSize(.small)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
    }

    // MARK: - Leaf Condition Row

    private func conditionRow(_ cond: RuleCondition) -> some View {
        let matched = store.ruleMatches[cond.id]
        let liveValue = store.liveReadingValue(sensorID: cond.sensorID, readingKey: cond.readingKey)

        return HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { cond.enabled },
                set: { newVal in
                    var copy = cond
                    copy.enabled = newVal
                    onChange(rootGroup.updatingLeaf(copy))
                }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            if !cond.enabled {
                Image(systemName: "minus.circle")
                    .foregroundStyle(.tertiary)
                    .frame(width: 16)
            } else if let matched {
                Image(systemName: matched ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(matched ? .green : .red.opacity(0.75))
                    .frame(width: 16)
                    .help(matched ? "Condition is currently true" : "Condition is currently false")
            } else {
                Image(systemName: "circle.dotted")
                    .foregroundStyle(.tertiary)
                    .frame(width: 16)
            }

            // Sensor + Reading + Operator + Value
            HStack(spacing: 5) {
                Text(sensorName(for: cond.sensorID))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )

                Text(readingLabel(for: cond))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Text(displayOperator(for: cond))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(isNegatedDisplay(cond) ? .orange : .primary)

                if cond.operatorID != "isTrue" && cond.operatorID != "isFalse" {
                    Text(cond.comparand.description)
                        .font(.system(.callout, design: .monospaced))
                        .fontWeight(.medium)
                        .lineLimit(1)
                }
            }
            .opacity(cond.enabled ? 1.0 : 0.5)

            Spacer(minLength: 8)

            // Live current reading readout
            if let liveValue {
                let text = liveValue.description.isEmpty ? "empty" : liveValue.description
                Text("now: \(text)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .frame(maxWidth: 160, alignment: .trailing)
                    .help("Current live sensor reading: \(text)")
            }

            Button {
                editingCondition = cond
            } label: {
                Image(systemName: "pencil")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .help("Edit condition")

            Button {
                onChange(rootGroup.removingNode(cond.id))
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .help("Remove condition")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            editingCondition = cond
        }
    }

    // MARK: - Formatting Helpers

    private func combinatorTint(_ comb: LogicalCombinator) -> Color {
        switch comb {
        case .all:  return .accentColor
        case .any:  return .purple
        case .none: return .orange
        }
    }

    private func connectorWord(for comb: LogicalCombinator) -> String {
        switch comb {
        case .all:  return "AND"
        case .any:  return "OR"
        case .none: return "NOR"
        }
    }

    private func sensorName(for sensorID: String) -> String {
        store.snapshot(for: sensorID)?.displayName ?? ConfigCodeCodec.shortSensorID(sensorID)
    }

    private func readingLabel(for cond: RuleCondition) -> String {
        if let snap = store.snapshot(for: cond.sensorID),
           let r = snap.readings.first(where: { $0.key == cond.readingKey })
                ?? snap.readings.first(where: { $0.key.caseInsensitiveCompare(cond.readingKey) == .orderedSame }) {
            return r.label
        }
        return cond.readingKey
    }

    private func isNegatedDisplay(_ cond: RuleCondition) -> Bool {
        cond.negate || cond.operatorID == "notEquals" || cond.operatorID == "notContains"
    }

    private func displayOperator(for cond: RuleCondition) -> String {
        if cond.negate {
            switch cond.operatorID {
            case "equals":      return "≠"
            case "notEquals":   return "="
            case "contains":    return "does not contain"
            case "notContains": return "contains"
            default:
                let base = store.operators.first { $0.id == cond.operatorID }?.label ?? cond.operatorID
                return "NOT \(base)"
            }
        }
        return store.operators.first { $0.id == cond.operatorID }?.label ?? cond.operatorID
    }
}
