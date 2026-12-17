import Foundation

// MARK: - YAML AST

/// Pure-Swift representation of YAML documents used by Enclave's Configuration-as-Code system.
///
/// Preserves key order on mappings (`[(String, YAMLValue)]`) so serialized YAML files
/// stay clean, deterministic, and human-friendly in Git diffs and the built-in code editor.
public enum YAMLValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([YAMLValue])
    case mapping([YAMLEntry])

    public struct YAMLEntry: Sendable, Equatable {
        public var key: String
        public var value: YAMLValue

        public init(_ key: String, _ value: YAMLValue) {
            self.key = key
            self.value = value
        }
    }

    // MARK: - Convenience Accessors

    public subscript(key: String) -> YAMLValue? {
        guard case .mapping(let entries) = self else { return nil }
        return entries.first(where: { $0.key == key })?.value
    }

    public var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .int(let i):    return String(i)
        case .double(let d): return String(d)
        case .bool(let b):   return b ? "true" : "false"
        default:             return nil
        }
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let b): return b
        case .string(let s):
            switch s.lowercased() {
            case "true", "yes", "on":  return true
            case "false", "no", "off": return false
            default:                   return nil
            }
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i):    return Double(i)
        case .string(let s): return Double(s)
        default:             return nil
        }
    }

    public var intValue: Int? {
        switch self {
        case .int(let i):    return i
        case .double(let d): return Int(d)
        case .string(let s): return Int(s)
        default:             return nil
        }
    }

    public var arrayValue: [YAMLValue]? {
        if case .array(let arr) = self { return arr }
        return nil
    }

    public var mappingEntries: [YAMLEntry]? {
        if case .mapping(let entries) = self { return entries }
        return nil
    }
}

// MARK: - Errors

public enum EnclaveYAMLError: LocalizedError, Equatable {
    case syntaxError(line: Int, message: String)
    case schemaError(message: String)

    public var errorDescription: String? {
        switch self {
        case .syntaxError(let line, let msg):
            return "Line \(line): \(msg)"
        case .schemaError(let msg):
            return msg
        }
    }
}

// MARK: - Parser & Serializer

public enum EnclaveYAML {

    // MARK: Parse

    public static func parse(_ text: String) throws -> YAMLValue {
        let rawLines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var tokens: [LineToken] = []
        for (idx, raw) in rawLines.enumerated() {
            let lineNum = idx + 1
            if raw.contains("\t") {
                let check = raw.prefix(while: { $0 == " " || $0 == "\t" })
                if check.contains("\t") {
                    throw EnclaveYAMLError.syntaxError(line: lineNum, message: "Use spaces instead of tabs for YAML indentation.")
                }
            }
            let stripped = stripInlineComment(from: raw)
            let trimmed = stripped.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed == "---" || trimmed == "..." {
                continue
            }
            let indent = stripped.prefix(while: { $0 == " " }).count
            tokens.append(LineToken(line: lineNum, indent: indent, content: trimmed))
        }

        if tokens.isEmpty {
            return .mapping([])
        }

        var cursor = 0
        let rootIndent = tokens[0].indent
        let value = try parseBlock(tokens: tokens, cursor: &cursor, minIndent: rootIndent)
        if cursor < tokens.count {
            throw EnclaveYAMLError.syntaxError(
                line: tokens[cursor].line,
                message: "Unexpected indentation or trailing content."
            )
        }
        return value
    }

    // MARK: Serialize

    public static func stringify(_ value: YAMLValue, headerComment: String? = nil) -> String {
        var out: [String] = []
        if let header = headerComment {
            for line in header.components(separatedBy: "\n") {
                out.append(line.isEmpty ? "#" : "# \(line)")
            }
            out.append("")
        }
        emitNode(value, indent: 0, into: &out)
        return out.joined(separator: "\n") + "\n"
    }

    // MARK: - Internal Parser

    private struct LineToken {
        let line: Int
        let indent: Int
        let content: String
    }

    private static func parseBlock(tokens: [LineToken], cursor: inout Int, minIndent: Int) throws -> YAMLValue {
        guard cursor < tokens.count else { return .null }
        let first = tokens[cursor]
        if isSequenceItem(first.content) {
            return try parseSequence(tokens: tokens, cursor: &cursor, seqIndent: first.indent)
        } else if splitKeyValue(first.content) != nil {
            return try parseMapping(tokens: tokens, cursor: &cursor, mapIndent: first.indent)
        } else {
            cursor += 1
            return try parseScalar(first.content, line: first.line)
        }
    }

    private static func isSequenceItem(_ s: String) -> Bool {
        s == "-" || s.hasPrefix("- ")
    }

    private static func parseSequence(tokens: [LineToken], cursor: inout Int, seqIndent: Int) throws -> YAMLValue {
        var items: [YAMLValue] = []
        while cursor < tokens.count {
            let tok = tokens[cursor]
            if tok.indent < seqIndent { break }
            if tok.indent > seqIndent {
                throw EnclaveYAMLError.syntaxError(
                    line: tok.line,
                    message: "Unexpected indentation inside sequence (expected column \(seqIndent + 1))."
                )
            }
            guard isSequenceItem(tok.content) else { break }

            let afterDash = tok.content == "-"
                ? ""
                : String(tok.content.dropFirst(2)).trimmingCharacters(in: .whitespaces)

            cursor += 1

            if afterDash.isEmpty {
                // Nested block on following lines
                if cursor < tokens.count && tokens[cursor].indent > seqIndent {
                    let nested = try parseBlock(tokens: tokens, cursor: &cursor, minIndent: tokens[cursor].indent)
                    items.append(nested)
                } else {
                    items.append(.null)
                }
            } else if isSequenceItem(afterDash) {
                // Inline nested sequence `- - foo`
                let syntheticIndent = tok.indent + 2
                var synthetic = [LineToken(line: tok.line, indent: syntheticIndent, content: afterDash)]
                while cursor < tokens.count && tokens[cursor].indent >= syntheticIndent {
                    synthetic.append(tokens[cursor])
                    cursor += 1
                }
                var subCursor = 0
                items.append(try parseSequence(tokens: synthetic, cursor: &subCursor, seqIndent: syntheticIndent))
            } else if let (k, restVal) = splitKeyValue(afterDash) {
                // Compact mapping item: `- sensor: wifi` followed by optional sibling keys at `seqIndent + 2` (or deeper)
                let itemMapIndent = tok.indent + 2
                var entries: [YAMLValue.YAMLEntry] = []
                let parsedKey = try unquoteKey(k, line: tok.line)
                let firstVal = try resolveEntryValue(inlinePart: restVal, line: tok.line, parentIndent: itemMapIndent, tokens: tokens, cursor: &cursor)
                entries.append(.init(parsedKey, firstVal))

                // Collect any subsequent sibling keys indented under this `- ` item
                if cursor < tokens.count && tokens[cursor].indent > seqIndent {
                    let siblingIndent = tokens[cursor].indent
                    while cursor < tokens.count && tokens[cursor].indent == siblingIndent {
                        let sib = tokens[cursor]
                        if isSequenceItem(sib.content) { break }
                        guard let (sk, sRest) = splitKeyValue(sib.content) else {
                            throw EnclaveYAMLError.syntaxError(line: sib.line, message: "Expected `key: value` entry.")
                        }
                        cursor += 1
                        let sKey = try unquoteKey(sk, line: sib.line)
                        let sVal = try resolveEntryValue(inlinePart: sRest, line: sib.line, parentIndent: siblingIndent, tokens: tokens, cursor: &cursor)
                        entries.append(.init(sKey, sVal))
                    }
                }
                items.append(.mapping(entries))
            } else {
                items.append(try parseScalar(afterDash, line: tok.line))
            }
        }
        return .array(items)
    }

    private static func parseMapping(tokens: [LineToken], cursor: inout Int, mapIndent: Int) throws -> YAMLValue {
        var entries: [YAMLValue.YAMLEntry] = []
        while cursor < tokens.count {
            let tok = tokens[cursor]
            if tok.indent < mapIndent { break }
            if tok.indent > mapIndent {
                throw EnclaveYAMLError.syntaxError(
                    line: tok.line,
                    message: "Unexpected indentation (expected column \(mapIndent + 1))."
                )
            }
            if isSequenceItem(tok.content) { break }
            guard let (rawKey, restVal) = splitKeyValue(tok.content) else {
                throw EnclaveYAMLError.syntaxError(line: tok.line, message: "Expected `key: value` mapping entry.")
            }
            cursor += 1
            let key = try unquoteKey(rawKey, line: tok.line)
            let val = try resolveEntryValue(inlinePart: restVal, line: tok.line, parentIndent: mapIndent, tokens: tokens, cursor: &cursor)
            if let idx = entries.firstIndex(where: { $0.key == key }) {
                entries[idx].value = val
            } else {
                entries.append(.init(key, val))
            }
        }
        return .mapping(entries)
    }

    private static func resolveEntryValue(
        inlinePart: String,
        line: Int,
        parentIndent: Int,
        tokens: [LineToken],
        cursor: inout Int
    ) throws -> YAMLValue {
        if !inlinePart.isEmpty {
            return try parseScalar(inlinePart, line: line)
        }
        // Note: in YAML, a sequence under a mapping key MAY share the same indent as `parentIndent`!
        // e.g.:
        //   all:
        //   - sensor: wifi
        if cursor < tokens.count {
            let next = tokens[cursor]
            if next.indent > parentIndent || (next.indent == parentIndent && isSequenceItem(next.content)) {
                return try parseBlock(tokens: tokens, cursor: &cursor, minIndent: next.indent)
            }
        }
        return .null
    }

    // MARK: - Lexing Helpers

    /// Strips `# ...` comments that appear outside single or double quotes.
    /// Per YAML 1.2, `#` starts an inline comment only at column 0 or when preceded by whitespace.
    private static func stripInlineComment(from line: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped  = false
        let chars = Array(line)

        for i in 0..<chars.count {
            let c = chars[i]
            if escaped {
                escaped = false
                continue
            }
            if c == "\\" && inDouble {
                escaped = true
                continue
            }
            if c == "'" && !inDouble {
                inSingle.toggle()
                continue
            }
            if c == "\"" && !inSingle {
                inDouble.toggle()
                continue
            }
            if c == "#" && !inSingle && !inDouble {
                if i == 0 || chars[i - 1] == " " || chars[i - 1] == "\t" {
                    return String(chars[0..<i])
                }
            }
        }
        return line
    }

    /// Splits `key: value` at the first unquoted `:` followed by whitespace or end-of-string.
    /// Safely ignores colons inside MAC addresses (`aa:bb:cc:dd:ee:ff`) or URLs (`https://...`) in values!
    private static func splitKeyValue(_ s: String) -> (key: String, value: String)? {
        if s.hasPrefix("[") || s.hasPrefix("{") { return nil }
        var inSingle = false
        var inDouble = false
        var escaped  = false
        let chars = Array(s)

        for i in 0..<chars.count {
            let c = chars[i]
            if escaped { escaped = false; continue }
            if c == "\\" && inDouble { escaped = true; continue }
            if c == "'" && !inDouble { inSingle.toggle(); continue }
            if c == "\"" && !inSingle { inDouble.toggle(); continue }
            if c == ":" && !inSingle && !inDouble {
                let isEnd = (i == chars.count - 1)
                let nextIsSpace = !isEnd && (chars[i + 1] == " " || chars[i + 1] == "\t")
                if isEnd || nextIsSpace {
                    let key = String(chars[0..<i]).trimmingCharacters(in: .whitespaces)
                    guard !key.isEmpty else { return nil }
                    let val = isEnd ? "" : String(chars[(i + 1)...]).trimmingCharacters(in: .whitespaces)
                    return (key, val)
                }
            }
        }
        return nil
    }

    private static func unquoteKey(_ raw: String, line: Int) throws -> String {
        if (raw.hasPrefix("\"") && raw.hasSuffix("\"")) || (raw.hasPrefix("'") && raw.hasSuffix("'")) {
            if case .string(let s) = try parseScalar(raw, line: line) { return s }
        }
        return raw
    }

    private static func parseScalar(_ raw: String, line: Int) throws -> YAMLValue {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.isEmpty || s == "null" || s == "~" {
            return .null
        }
        if s == "[]" {
            return .array([])
        }
        if s == "{}" {
            return .mapping([])
        }
        if s.hasPrefix("[") && s.hasSuffix("]") {
            let inner = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            if inner.isEmpty { return .array([]) }
            let parts = try splitInlineCollection(inner, separator: ",", line: line)
            return .array(try parts.map { try parseScalar($0, line: line) })
        }
        if s.hasPrefix("{") && s.hasSuffix("}") {
            let inner = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            if inner.isEmpty { return .mapping([]) }
            let parts = try splitInlineCollection(inner, separator: ",", line: line)
            var entries: [YAMLValue.YAMLEntry] = []
            for part in parts {
                guard let (k, v) = splitKeyValue(part) else {
                    throw EnclaveYAMLError.syntaxError(line: line, message: "Invalid inline mapping entry `\(part)`.")
                }
                entries.append(.init(try unquoteKey(k, line: line), try parseScalar(v, line: line)))
            }
            return .mapping(entries)
        }
        if s.hasPrefix("\"") {
            guard s.count >= 2 && s.hasSuffix("\"") else {
                throw EnclaveYAMLError.syntaxError(line: line, message: "Unterminated double-quoted string.")
            }
            let body = String(s.dropFirst().dropLast())
            return .string(unescapeDoubleQuoted(body))
        }
        if s.hasPrefix("'") {
            guard s.count >= 2 && s.hasSuffix("'") else {
                throw EnclaveYAMLError.syntaxError(line: line, message: "Unterminated single-quoted string.")
            }
            let body = String(s.dropFirst().dropLast())
            return .string(body.replacingOccurrences(of: "''", with: "'"))
        }

        switch s.lowercased() {
        case "true":  return .bool(true)
        case "false": return .bool(false)
        default: break
        }

        if let i = Int(s) {
            return .int(i)
        }
        if let d = Double(s), s.contains(".") {
            return .double(d)
        }
        return .string(s)
    }

    private static func splitInlineCollection(_ s: String, separator: Character, line: Int) throws -> [String] {
        var parts: [String] = []
        var current = ""
        var inSingle = false
        var inDouble = false
        var escaped  = false
        var depth    = 0

        for c in s {
            if escaped { current.append(c); escaped = false; continue }
            if c == "\\" && inDouble { current.append(c); escaped = true; continue }
            if c == "'" && !inDouble { inSingle.toggle(); current.append(c); continue }
            if c == "\"" && !inSingle { inDouble.toggle(); current.append(c); continue }
            if !inSingle && !inDouble {
                if c == "[" || c == "{" { depth += 1 }
                if c == "]" || c == "}" { depth -= 1 }
                if c == separator && depth == 0 {
                    parts.append(current.trimmingCharacters(in: .whitespaces))
                    current = ""
                    continue
                }
            }
            current.append(c)
        }
        if inSingle || inDouble || depth != 0 {
            throw EnclaveYAMLError.syntaxError(line: line, message: "Unbalanced quotes or brackets in inline collection.")
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append(current.trimmingCharacters(in: .whitespaces))
        }
        return parts
    }

    private static func unescapeDoubleQuoted(_ s: String) -> String {
        var out = ""
        var iter = s.makeIterator()
        while let c = iter.next() {
            if c == "\\", let next = iter.next() {
                switch next {
                case "n":  out.append("\n")
                case "r":  out.append("\r")
                case "t":  out.append("\t")
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                default:   out.append(next)
                }
            } else {
                out.append(c)
            }
        }
        return out
    }

    // MARK: - Internal Emitter

    private static func emitNode(_ node: YAMLValue, indent: Int, into lines: inout [String]) {
        let pad = String(repeating: " ", count: indent)
        switch node {
        case .null:
            lines.append("\(pad)null")
        case .bool(let b):
            lines.append("\(pad)\(b ? "true" : "false")")
        case .int(let i):
            lines.append("\(pad)\(i)")
        case .double(let d):
            lines.append("\(pad)\(formatDouble(d))")
        case .string(let s):
            lines.append("\(pad)\(formatString(s))")
        case .array(let items):
            if items.isEmpty {
                lines.append("\(pad)[]")
                return
            }
            for item in items {
                switch item {
                case .mapping(let entries) where !entries.isEmpty:
                    let first = entries[0]
                    if isInlineScalar(first.value) {
                        lines.append("\(pad)- \(formatKey(first.key)): \(inlineScalarString(first.value))")
                    } else {
                        lines.append("\(pad)- \(formatKey(first.key)):")
                        emitNode(first.value, indent: indent + 4, into: &lines)
                    }
                    for entry in entries.dropFirst() {
                        emitEntry(entry, indent: indent + 2, into: &lines)
                    }
                default:
                    if isInlineScalar(item) {
                        lines.append("\(pad)- \(inlineScalarString(item))")
                    } else {
                        lines.append("\(pad)-")
                        emitNode(item, indent: indent + 2, into: &lines)
                    }
                }
            }
        case .mapping(let entries):
            if entries.isEmpty {
                lines.append("\(pad){}")
                return
            }
            for entry in entries {
                emitEntry(entry, indent: indent, into: &lines)
            }
        }
    }

    private static func emitEntry(_ entry: YAMLValue.YAMLEntry, indent: Int, into lines: inout [String]) {
        let pad = String(repeating: " ", count: indent)
        let key = formatKey(entry.key)
        if isInlineScalar(entry.value) {
            lines.append("\(pad)\(key): \(inlineScalarString(entry.value))")
        } else {
            lines.append("\(pad)\(key):")
            emitNode(entry.value, indent: indent + 2, into: &lines)
        }
    }

    private static func isInlineScalar(_ v: YAMLValue) -> Bool {
        switch v {
        case .null, .bool, .int, .double, .string:
            return true
        case .array(let a):
            return a.isEmpty || (a.count <= 4 && a.allSatisfy {
                if case .string = $0 { return true }
                if case .int = $0 { return true }
                if case .bool = $0 { return true }
                return false
            })
        case .mapping(let m):
            return m.isEmpty
        }
    }

    private static func inlineScalarString(_ v: YAMLValue) -> String {
        switch v {
        case .null:          return "null"
        case .bool(let b):   return b ? "true" : "false"
        case .int(let i):    return String(i)
        case .double(let d): return formatDouble(d)
        case .string(let s): return formatString(s)
        case .array(let a):
            if a.isEmpty { return "[]" }
            return "[" + a.map { inlineScalarString($0) }.joined(separator: ", ") + "]"
        case .mapping:
            return "{}"
        }
    }

    private static func formatDouble(_ d: Double) -> String {
        if d.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.1f", d)
        }
        return String(d)
    }

    private static func formatKey(_ k: String) -> String {
        let safe = !k.isEmpty && k.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "." }
        return safe ? k : doubleQuote(k)
    }

    private static func formatString(_ s: String) -> String {
        if s.isEmpty { return "\"\"" }
        let lower = s.lowercased()
        let reserved = ["true", "false", "null", "~", "yes", "no", "on", "off"]
        let needsQuotes = reserved.contains(lower)
            || Int(s) != nil
            || Double(s) != nil
            || s.first?.isWhitespace == true
            || s.last?.isWhitespace == true
            || s.contains(where: { ":#{}[]&*!|>'\"%@`?,\n\r\t\\".contains($0) })
            || s.hasPrefix("-")
        return needsQuotes ? doubleQuote(s) : s
    }

    private static func doubleQuote(_ s: String) -> String {
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
        return "\"\(escaped)\""
    }
}
