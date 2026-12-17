import SwiftUI
import AppKit

/// Native macOS YAML code editor backed by `NSTextView` with monospaced typography,
/// disabled smart quotes/dashes, lightweight syntax coloring, file actions, and live validation.
struct YAMLCodeEditorView: View {

    let title: String
    let fileURL: URL
    let canonicalYAML: String
    let validate: (String) -> String?
    let onApply: (String) async throws -> Void

    @State private var draftText: String = ""
    @State private var applyError: String?
    @State private var isApplying = false
    @State private var didSeed = false

    private var isDirty: Bool {
        draftText != canonicalYAML
    }

    private var validationError: String? {
        validate(draftText)
    }

    var body: some View {
        VStack(spacing: 0) {
            fileToolbar
            Divider()

            MacMonospacedYAMLEditor(text: $draftText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            statusFooter
        }
        .onAppear {
            draftText = canonicalYAML
            didSeed = true
        }
        .onChange(of: canonicalYAML) { oldVal, newVal in
            // Auto-update editor text from external/visual edits whenever user doesn't have unsaved typing
            if !didSeed || draftText == oldVal {
                draftText = newVal
            }
        }
    }

    // MARK: - Top File Bar

    private var fileToolbar: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.text")
                .foregroundStyle(.secondary)
            Text(abbreviateHome(fileURL.path))
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)

            Spacer()

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            } label: {
                Label("Reveal in Finder", systemImage: "folder")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help("Show this YAML file in Finder")

            Button {
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    NSWorkspace.shared.open(fileURL)
                }
            } label: {
                Label("Open Externally", systemImage: "arrow.up.forward.app")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help("Open in your default external code editor")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.secondary.opacity(0.05))
    }

    // MARK: - Bottom Validation & Apply Bar

    private var statusFooter: some View {
        HStack(spacing: 10) {
            if let err = applyError ?? validationError {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            } else if isDirty {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 7, height: 7)
                Text("Valid YAML · Unsaved edits")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.caption)
                Text("Synced with \(fileURL.lastPathComponent)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if isDirty {
                Button("Revert") {
                    draftText = canonicalYAML
                    applyError = nil
                }
                .controlSize(.small)
            }

            Button(isApplying ? "Saving…" : "Apply YAML") {
                saveYAML()
            }
            .keyboardShortcut("s", modifiers: [.command])
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(!isDirty || validationError != nil || isApplying)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func saveYAML() {
        guard validationError == nil else { return }
        isApplying = true
        applyError = nil
        let snapshot = draftText
        Task {
            do {
                try await onApply(snapshot)
                await MainActor.run {
                    applyError = nil
                    isApplying = false
                }
            } catch {
                await MainActor.run {
                    applyError = error.localizedDescription
                    isApplying = false
                }
            }
        }
    }

    private func abbreviateHome(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}

// MARK: - AppKit NSTextView Code Editor Wrapper

private struct MacMonospacedYAMLEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        guard let textView = scrollView.documentView as? NSTextView else {
            return scrollView
        }

        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.usesFindBar = true

        // Disable macOS smart substitutions that break YAML syntax
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false

        textView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = .labelColor
        textView.textContainerInset = NSSize(width: 10, height: 10)

        textView.string = text
        context.coordinator.applyHighlighting(to: textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text && !context.coordinator.isUpdatingFromTyping {
            let selectedRanges = textView.selectedRanges
            textView.string = text
            context.coordinator.applyHighlighting(to: textView)
            let maxLen = (textView.string as NSString).length
            if let first = selectedRanges.first?.rangeValue, first.location + first.length <= maxLen {
                textView.selectedRanges = selectedRanges
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MacMonospacedYAMLEditor
        var isUpdatingFromTyping = false

        init(_ parent: MacMonospacedYAMLEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            isUpdatingFromTyping = true
            parent.text = textView.string
            applyHighlighting(to: textView)
            isUpdatingFromTyping = false
        }

        /// Convert Tab key press into 2 spaces for clean YAML editing.
        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertTab(_:)) {
                textView.insertText("  ", replacementRange: textView.selectedRange())
                return true
            }
            return false
        }

        func applyHighlighting(to textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            let fullString = storage.string as NSString
            let fullRange = NSRange(location: 0, length: fullString.length)
            guard fullRange.length > 0 else { return }

            let baseFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
            let boldFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .semibold)

            storage.beginEditing()
            storage.setAttributes([
                .font: baseFont,
                .foregroundColor: NSColor.labelColor,
            ], range: fullRange)

            var lineStart = 0
            while lineStart < fullString.length {
                let lineRange = fullString.lineRange(for: NSRange(location: lineStart, length: 0))
                let line = fullString.substring(with: lineRange)
                highlightLine(line, offset: lineRange.location, in: storage, baseFont: baseFont, boldFont: boldFont)
                lineStart = lineRange.location + lineRange.length
            }
            storage.endEditing()
        }

        private func highlightLine(
            _ line: String,
            offset: Int,
            in storage: NSTextStorage,
            baseFont: NSFont,
            boldFont: NSFont
        ) {
            let nsLine = line as NSString
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)

            // Full-line comment
            if trimmed.hasPrefix("#") {
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: NSRange(location: offset, length: nsLine.length))
                return
            }

            // Key before `: ` or `:\n`
            let colonRange = nsLine.range(of: ":")
            if colonRange.location != NSNotFound {
                let afterIdx = colonRange.location + 1
                let isMappingColon = afterIdx >= nsLine.length || {
                    let ch = nsLine.character(at: afterIdx)
                    return ch == 32 || ch == 9 || ch == 10 || ch == 13
                }()
                if isMappingColon {
                    let keyRange = NSRange(location: offset, length: colonRange.location + 1)
                    let keyToken = nsLine.substring(to: colonRange.location)
                        .trimmingCharacters(in: CharacterSet(charactersIn: " -"))
                    let isCombinator = ["all", "any", "none", "and", "or", "not", "when", "actions", "watchdogs", "customRules"].contains(keyToken)
                    storage.addAttributes([
                        .foregroundColor: isCombinator ? NSColor.systemPurple : NSColor.controlAccentColor,
                        .font: isCombinator ? boldFont : baseFont,
                    ], range: keyRange)

                    // Value part
                    if afterIdx < nsLine.length {
                        let valRange = NSRange(location: offset + afterIdx, length: nsLine.length - afterIdx)
                        let valTrimmed = nsLine.substring(from: afterIdx).trimmingCharacters(in: .whitespacesAndNewlines)
                        if valTrimmed == "true" || valTrimmed == "false" || valTrimmed == "trusted" || valTrimmed == "untrusted" {
                            let color: NSColor = (valTrimmed == "true" || valTrimmed == "trusted") ? .systemGreen : .systemOrange
                            storage.addAttributes([
                                .foregroundColor: color,
                                .font: boldFont,
                            ], range: valRange)
                        } else if valTrimmed.hasPrefix("\"") || valTrimmed.hasPrefix("'") {
                            storage.addAttribute(.foregroundColor, value: NSColor.systemTeal, range: valRange)
                        }
                    }
                }
            }
        }
    }
}
