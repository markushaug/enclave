import Foundation

// MARK: - Custom Notification Rule Model

/// A user-defined notification rule evaluated against live sensor snapshots.
///
/// Fires a macOS notification on rising edge (`false → true`) of its boolean
/// `when` condition tree, and optionally on falling edge (`notifyOnClear`).
/// Supports template variables like `{{ssid}}`, `{{place}}`, `{{trust}}`,
/// `{{camera}}`, `{{gatewayIP}}`, `{{gatewayMAC}}`, and `{{reason}}`.
public struct NotificationRule: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var when: ConditionGroup
    public var title: String
    public var body: String
    public var notifyOnClear: Bool
    public var clearTitle: String
    public var clearBody: String
    public var cooldownSeconds: Int

    public init(
        id: UUID = UUID(),
        name: String,
        enabled: Bool = true,
        when: ConditionGroup,
        title: String,
        body: String = "",
        notifyOnClear: Bool = false,
        clearTitle: String = "",
        clearBody: String = "",
        cooldownSeconds: Int = 5
    ) {
        self.id              = id
        self.name            = name
        self.enabled         = enabled
        self.when            = when
        self.title           = title
        self.body            = body
        self.notifyOnClear   = notifyOnClear
        self.clearTitle      = clearTitle
        self.clearBody       = clearBody
        self.cooldownSeconds = max(0, cooldownSeconds)
    }
}

/// Customizable message templates for Enclave's built-in watchdogs, persisted in `notifications.yaml`.
public struct WatchdogTemplates: Codable, Sendable, Equatable {
    public var cameraActiveTitle: String
    public var cameraActiveBody: String
    public var microphoneActiveTitle: String
    public var microphoneActiveBody: String
    public var arpAnomalyTitle: String
    public var arpAnomalyBody: String
    public var trustedTitle: String
    public var trustedBody: String
    public var untrustedTitle: String
    public var untrustedBody: String
    public var inactiveTitle: String
    public var inactiveBody: String

    public init(
        cameraActiveTitle: String     = "📷 Camera Active",
        cameraActiveBody: String      = "{{camera}} started capturing video.",
        microphoneActiveTitle: String = "🎙️ Microphone Active",
        microphoneActiveBody: String  = "{{microphone}} started capturing audio.",
        arpAnomalyTitle: String       = "🛰️ Gateway MAC Changed",
        arpAnomalyBody: String        = "Unexpected gateway MAC ({{gatewayMAC}}) on {{ssid}}.",
        trustedTitle: String          = "✅ Environment Trusted",
        trustedBody: String           = "Active environment is Trusted ({{place}}).",
        untrustedTitle: String        = "⚠️ Environment Untrusted",
        untrustedBody: String         = "Sensitive trust-gated actions are now locked.",
        inactiveTitle: String         = "💤 Mac Inactive",
        inactiveBody: String          = "No keyboard or pointer input for {{idleMinutes}} min."
    ) {
        self.cameraActiveTitle     = cameraActiveTitle
        self.cameraActiveBody      = cameraActiveBody
        self.microphoneActiveTitle = microphoneActiveTitle
        self.microphoneActiveBody  = microphoneActiveBody
        self.arpAnomalyTitle       = arpAnomalyTitle
        self.arpAnomalyBody        = arpAnomalyBody
        self.trustedTitle          = trustedTitle
        self.trustedBody           = trustedBody
        self.untrustedTitle        = untrustedTitle
        self.untrustedBody         = untrustedBody
        self.inactiveTitle         = inactiveTitle
        self.inactiveBody          = inactiveBody
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = WatchdogTemplates()
        cameraActiveTitle     = try c.decodeIfPresent(String.self, forKey: .cameraActiveTitle)     ?? def.cameraActiveTitle
        cameraActiveBody      = try c.decodeIfPresent(String.self, forKey: .cameraActiveBody)      ?? def.cameraActiveBody
        microphoneActiveTitle = try c.decodeIfPresent(String.self, forKey: .microphoneActiveTitle) ?? def.microphoneActiveTitle
        microphoneActiveBody  = try c.decodeIfPresent(String.self, forKey: .microphoneActiveBody)  ?? def.microphoneActiveBody
        arpAnomalyTitle       = try c.decodeIfPresent(String.self, forKey: .arpAnomalyTitle)       ?? def.arpAnomalyTitle
        arpAnomalyBody        = try c.decodeIfPresent(String.self, forKey: .arpAnomalyBody)        ?? def.arpAnomalyBody
        trustedTitle          = try c.decodeIfPresent(String.self, forKey: .trustedTitle)          ?? def.trustedTitle
        trustedBody           = try c.decodeIfPresent(String.self, forKey: .trustedBody)           ?? def.trustedBody
        untrustedTitle        = try c.decodeIfPresent(String.self, forKey: .untrustedTitle)        ?? def.untrustedTitle
        untrustedBody         = try c.decodeIfPresent(String.self, forKey: .untrustedBody)         ?? def.untrustedBody
        inactiveTitle         = try c.decodeIfPresent(String.self, forKey: .inactiveTitle)         ?? def.inactiveTitle
        inactiveBody          = try c.decodeIfPresent(String.self, forKey: .inactiveBody)          ?? def.inactiveBody
    }
}

/// Recent notification / watchdog event shown in the live activity feed.
public struct RecentAlertEvent: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let source: String
    public let title: String
    public let body: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), source: String, title: String, body: String) {
        self.id        = id
        self.timestamp = timestamp
        self.source    = source
        self.title     = title
        self.body      = body
    }
}

// MARK: - Live Template Variable Interpolation

public enum NotificationTemplateEngine {
    /// Replaces `{{variable}}` tokens using current sensor snapshots and optional profile context.
    public static func render(
        _ template: String,
        snapshots: [SensorSnapshot],
        trust: TrustLevel,
        profile: Profile? = nil,
        trigger: ActionTrigger? = nil
    ) -> String {
        guard template.contains("{{") else { return template }

        func reading(_ sensorSuffix: String, _ key: String) -> String {
            let fullID = "com.mhds.enclave.sensors.\(sensorSuffix)"
            guard let snap = snapshots.first(where: { $0.sensorID == fullID }),
                  let r = snap.readings.first(where: { $0.key == key }) else {
                return ""
            }
            return r.value.description
        }

        let ssid       = reading("wifi", "ssid")
        let place      = reading("location", "currentPlace")
        let cameraDevs = reading("camera", "activeDevices")
        let micDevs    = reading("microphone", "activeDevices")
        let gwIP       = reading("arpwatch", "gatewayIP")
        let gwMAC      = reading("arpwatch", "gatewayMAC")
        let arpReason  = reading("arpwatch", "reason")
        let persistNew = reading("persistence", "newItems")
        let sshUsers   = reading("remotesession", "sshSessions")
        let proxyDesc  = reading("networkposture", "proxySummary")
        let idleSecStr = reading("idle", "idleSeconds")
        let idleMin    = max(1, (Int(Double(idleSecStr) ?? 0)) / 60)

        let vars: [String: String] = [
            "profile":     profile?.name ?? "",
            "trust":       (profile?.trustLevel ?? trust).displayName,
            "trigger":     trigger == .onDeactivate ? "deactivated" : "activated",
            "ssid":        ssid.isEmpty ? "unknown network" : ssid,
            "place":       place.isEmpty ? "unknown place" : place,
            "camera":      cameraDevs.isEmpty ? "A camera" : cameraDevs,
            "microphone":  micDevs.isEmpty ? "A microphone" : micDevs,
            "persistence": persistNew.isEmpty ? "new item" : persistNew,
            "ssh":         sshUsers.isEmpty ? "remote host" : sshUsers,
            "proxy":       proxyDesc.isEmpty ? "system proxy" : proxyDesc,
            "gatewayIP":   gwIP.isEmpty ? "unknown IP" : gwIP,
            "gatewayMAC":  gwMAC.isEmpty ? "unknown MAC" : gwMAC,
            "reason":      arpReason,
            "idleSeconds": idleSecStr.isEmpty ? "0" : idleSecStr,
            "idleMinutes": "\(idleMin)",
        ]

        var result = template
        for (key, value) in vars {
            result = result.replacingOccurrences(of: "{{\(key)}}", with: value)
        }
        // Clean up empty parentheticals like " ()" or " (unknown place)" when place isn't matched
        result = result.replacingOccurrences(of: " (unknown place)", with: "")
        return result
    }
}

// MARK: - Profile + Config-as-Code YAML Codec

public struct ProfileYAMLBundle: Sendable, Equatable {
    public struct ActionDraft: Sendable, Equatable {
        public var id: UUID?
        public var actionPluginID: String
        public var trigger: ActionTrigger
        public var config: [String: String]
        public var minTrustLevel: TrustLevel
        public var enabled: Bool

        public init(
            id: UUID? = nil,
            actionPluginID: String,
            trigger: ActionTrigger,
            config: [String: String] = [:],
            minTrustLevel: TrustLevel = .untrusted,
            enabled: Bool = true
        ) {
            self.id             = id
            self.actionPluginID = actionPluginID
            self.trigger        = trigger
            self.config         = config
            self.minTrustLevel  = minTrustLevel
            self.enabled        = enabled
        }
    }

    public var id: UUID?
    public var name: String
    public var trustLevel: TrustLevel
    public var exclusive: Bool
    public var when: ConditionGroup
    public var actions: [ActionDraft]

    public init(
        id: UUID? = nil,
        name: String,
        trustLevel: TrustLevel = .untrusted,
        exclusive: Bool = false,
        when: ConditionGroup = ConditionGroup(combinator: .all),
        actions: [ActionDraft] = []
    ) {
        self.id         = id
        self.name       = name
        self.trustLevel = trustLevel
        self.exclusive  = exclusive
        self.when       = when
        self.actions    = actions
    }
}

public struct NotificationsYAMLDocument: Sendable, Equatable {
    public var notificationsEnabled: Bool
    public var notificationSoundEnabled: Bool
    public var showFloatingHUD: Bool
    public var notifyOnCameraActive: Bool
    public var notifyOnMicrophoneActive: Bool
    public var notifyOnPersistenceAnomaly: Bool
    public var notifyOnRemoteSession: Bool
    public var notifyOnProxyChange: Bool
    public var notifyOnTrustChange: Bool
    public var notifyOnProfileChange: Bool
    public var notifyOnInactive: Bool
    public var idleThresholdMinutes: Int
    public var notifyOnLidClosed: Bool
    public var notifyOnScreenLocked: Bool
    public var arpWatchEnabled: Bool
    public var notifyOnArpAnomaly: Bool
    public var templates: WatchdogTemplates
    public var customRules: [NotificationRule]

    public init(
        notificationsEnabled: Bool = true,
        notificationSoundEnabled: Bool = true,
        showFloatingHUD: Bool = true,
        notifyOnCameraActive: Bool = true,
        notifyOnMicrophoneActive: Bool = true,
        notifyOnPersistenceAnomaly: Bool = true,
        notifyOnRemoteSession: Bool = true,
        notifyOnProxyChange: Bool = true,
        notifyOnTrustChange: Bool = true,
        notifyOnProfileChange: Bool = true,
        notifyOnInactive: Bool = false,
        idleThresholdMinutes: Int = 5,
        notifyOnLidClosed: Bool = false,
        notifyOnScreenLocked: Bool = false,
        arpWatchEnabled: Bool = false,
        notifyOnArpAnomaly: Bool = true,
        templates: WatchdogTemplates = WatchdogTemplates(),
        customRules: [NotificationRule] = []
    ) {
        self.notificationsEnabled       = notificationsEnabled
        self.notificationSoundEnabled   = notificationSoundEnabled
        self.showFloatingHUD            = showFloatingHUD
        self.notifyOnCameraActive       = notifyOnCameraActive
        self.notifyOnMicrophoneActive   = notifyOnMicrophoneActive
        self.notifyOnPersistenceAnomaly = notifyOnPersistenceAnomaly
        self.notifyOnRemoteSession      = notifyOnRemoteSession
        self.notifyOnProxyChange        = notifyOnProxyChange
        self.notifyOnTrustChange        = notifyOnTrustChange
        self.notifyOnProfileChange      = notifyOnProfileChange
        self.notifyOnInactive           = notifyOnInactive
        self.idleThresholdMinutes       = max(1, idleThresholdMinutes)
        self.notifyOnLidClosed          = notifyOnLidClosed
        self.notifyOnScreenLocked       = notifyOnScreenLocked
        self.arpWatchEnabled            = arpWatchEnabled
        self.notifyOnArpAnomaly         = notifyOnArpAnomaly
        self.templates                  = templates
        self.customRules                = customRules
    }
}

public enum ConfigCodeCodec {

    private static let sensorPrefix = "com.mhds.enclave.sensors."
    private static let actionPrefix = "com.mhds.enclave.action."

    /// Known operator keys supported directly in YAML condition mappings (e.g. `equals: Home`).
    private static let shorthandOperators: [String] = [
        "equals", "notEquals",
        "contains", "notContains",
        "greaterThan", "lessThan",
        "greaterThanOrEqual", "lessThanOrEqual",
        "startsWith", "endsWith",
        "isTrue", "isFalse",
    ]

    // MARK: - Slug Helper

    public static func slugify(_ name: String) -> String {
        let lower = name.lowercased()
        var slug = ""
        var prevDash = false
        for ch in lower {
            if ch.isLetter || ch.isNumber {
                slug.append(ch)
                prevDash = false
            } else if !prevDash && !slug.isEmpty {
                slug.append("-")
                prevDash = true
            }
        }
        if slug.hasSuffix("-") { slug.removeLast() }
        return slug.isEmpty ? "profile" : slug
    }

    public static func shortSensorID(_ full: String) -> String {
        full.hasPrefix(sensorPrefix) ? String(full.dropFirst(sensorPrefix.count)) : full
    }

    public static func fullSensorID(_ idOrAlias: String) -> String {
        idOrAlias.contains(".") && idOrAlias.hasPrefix("com.")
            ? idOrAlias
            : sensorPrefix + idOrAlias
    }

    public static func shortActionID(_ full: String) -> String {
        if full == "com.mhds.enclave.action.shellscript" { return "shell" }
        return full.hasPrefix(actionPrefix) ? String(full.dropFirst(actionPrefix.count)) : full
    }

    public static func fullActionID(_ idOrAlias: String) -> String {
        if idOrAlias.hasPrefix("com.") { return idOrAlias }
        switch idOrAlias.lowercased() {
        case "shell", "command", "cmd", "shellscript":
            return "com.mhds.enclave.action.shellscript"
        default:
            return actionPrefix + idOrAlias
        }
    }

    // MARK: - Profile YAML Encode / Decode

    public static func encodeProfile(_ profile: Profile, actions: [ProfileAction], fallbackRules: [Rule] = []) -> String {
        let tree = profile.conditionTree ?? ConditionGroup.fromLegacyRules(fallbackRules)
        var entries: [YAMLValue.YAMLEntry] = [
            .init("id", .string(profile.id.uuidString)),
            .init("name", .string(profile.name)),
            .init("trust", .string(profile.trustLevel.rawValue)),
        ]
        if profile.exclusive {
            entries.append(.init("exclusive", .bool(true)))
        }
        entries.append(.init("when", encodeConditionGroup(tree)))

        let onActivate   = actions.filter { $0.trigger == .onActivate }.map(encodeAction)
        let onDeactivate = actions.filter { $0.trigger == .onDeactivate }.map(encodeAction)
        entries.append(.init("actions", .mapping([
            .init("onActivate", .array(onActivate)),
            .init("onDeactivate", .array(onDeactivate)),
        ])))

        return EnclaveYAML.stringify(
            .mapping(entries),
            headerComment: "Enclave Profile — edit here or in the Visual tab.\nCombinators: all (AND), any (OR), none (NOT) — nestable to any depth."
        )
    }

    public static func decodeProfile(_ yamlText: String) throws -> ProfileYAMLBundle {
        let root = try EnclaveYAML.parse(yamlText)
        guard root.mappingEntries != nil else {
            throw EnclaveYAMLError.schemaError(message: "Top-level profile YAML must be a key-value mapping.")
        }

        guard let name = root["name"]?.stringValue?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
            throw EnclaveYAMLError.schemaError(message: "Missing required `name:` field.")
        }

        let id = root["id"]?.stringValue.flatMap(UUID.init(uuidString:))

        let trustRaw = root["trust"]?.stringValue?.lowercased() ?? "untrusted"
        guard let trust = TrustLevel(rawValue: trustRaw) else {
            throw EnclaveYAMLError.schemaError(message: "`trust:` must be `trusted` or `untrusted` (got `\(trustRaw)`).")
        }

        let exclusive = root["exclusive"]?.boolValue ?? false

        let whenGroup: ConditionGroup
        if let whenNode = root["when"], whenNode != .null {
            whenGroup = try decodeConditionGroup(whenNode)
        } else {
            whenGroup = ConditionGroup(combinator: .all, children: [])
        }

        var parsedActions: [ProfileYAMLBundle.ActionDraft] = []
        if let actionsMap = root["actions"] {
            if let actArr = actionsMap["onActivate"]?.arrayValue {
                for item in actArr {
                    parsedActions.append(try decodeAction(item, trigger: .onActivate))
                }
            }
            if let deactArr = actionsMap["onDeactivate"]?.arrayValue {
                for item in deactArr {
                    parsedActions.append(try decodeAction(item, trigger: .onDeactivate))
                }
            }
        }

        return ProfileYAMLBundle(
            id: id,
            name: name,
            trustLevel: trust,
            exclusive: exclusive,
            when: whenGroup,
            actions: parsedActions
        )
    }

    // MARK: - ConditionGroup YAML Encode / Decode

    public static func encodeConditionGroup(_ group: ConditionGroup) -> YAMLValue {
        let encodedChildren = group.children.map { child -> YAMLValue in
            switch child {
            case .group(let sub):
                return encodeConditionGroup(sub)
            case .leaf(let cond):
                return encodeLeafCondition(cond)
            }
        }
        return .mapping([
            .init(group.combinator.rawValue, .array(encodedChildren))
        ])
    }

    private static func encodeLeafCondition(_ c: RuleCondition) -> YAMLValue {
        var entries: [YAMLValue.YAMLEntry] = [
            .init("sensor", .string(shortSensorID(c.sensorID))),
            .init("key", .string(c.readingKey)),
        ]

        // Prefer natural `notEquals:` when `operatorID == "equals"` and `negate == true`
        var effectiveOp = c.operatorID
        var effectiveNegate = c.negate
        if c.negate {
            switch c.operatorID {
            case "equals":      effectiveOp = "notEquals";   effectiveNegate = false
            case "notEquals":   effectiveOp = "equals";      effectiveNegate = false
            case "contains":    effectiveOp = "notContains"; effectiveNegate = false
            case "notContains": effectiveOp = "contains";    effectiveNegate = false
            default: break
            }
        }

        if shorthandOperators.contains(effectiveOp) {
            if effectiveOp == "isTrue" || effectiveOp == "isFalse" {
                entries.append(.init(effectiveOp, .bool(true)))
            } else {
                entries.append(.init(effectiveOp, encodeObservationValue(c.comparand)))
            }
        } else {
            entries.append(.init("op", .string(effectiveOp)))
            entries.append(.init("value", encodeObservationValue(c.comparand)))
        }

        if effectiveNegate {
            entries.append(.init("negate", .bool(true)))
        }
        if !c.enabled {
            entries.append(.init("enabled", .bool(false)))
        }
        return .mapping(entries)
    }

    public static func decodeConditionGroup(_ node: YAMLValue) throws -> ConditionGroup {
        // Empty `when: {}` or `when: []`
        if node == .mapping([]) || node == .array([]) {
            return ConditionGroup(combinator: .all, children: [])
        }
        // If user wrote a bare list under `when:`, treat as `all:` (AND)
        if let arr = node.arrayValue {
            return ConditionGroup(
                combinator: .all,
                children: try arr.map(decodeConditionNode)
            )
        }
        guard let entries = node.mappingEntries, !entries.isEmpty else {
            throw EnclaveYAMLError.schemaError(message: "`when` must be a boolean group (`all:`, `any:`, or `none:`).")
        }
        if entries.count == 1, let comb = LogicalCombinator.parse(entries[0].key) {
            let list = entries[0].value.arrayValue ?? (entries[0].value == .null ? [] : nil)
            guard let list else {
                throw EnclaveYAMLError.schemaError(message: "`\(entries[0].key):` must contain a list (`- ...`) of conditions.")
            }
            return ConditionGroup(
                combinator: comb,
                children: try list.map(decodeConditionNode)
            )
        }
        // Single inline leaf condition directly under `when:`
        if node["sensor"] != nil {
            return ConditionGroup(combinator: .all, children: [.leaf(try decodeLeafCondition(node))])
        }
        throw EnclaveYAMLError.schemaError(
            message: "Expected `all:`, `any:`, or `none:` inside condition group (found `\(entries[0].key)`)."
        )
    }

    private static func decodeConditionNode(_ node: YAMLValue) throws -> ConditionNode {
        if let entries = node.mappingEntries, entries.count == 1, LogicalCombinator.parse(entries[0].key) != nil {
            return .group(try decodeConditionGroup(node))
        }
        return .leaf(try decodeLeafCondition(node))
    }

    private static func decodeLeafCondition(_ node: YAMLValue) throws -> RuleCondition {
        guard let entries = node.mappingEntries else {
            throw EnclaveYAMLError.schemaError(message: "Each condition must be a mapping with `sensor:`, `key:`, and an operator.")
        }
        guard let rawSensor = node["sensor"]?.stringValue?.trimmingCharacters(in: .whitespaces), !rawSensor.isEmpty else {
            throw EnclaveYAMLError.schemaError(message: "Condition is missing `sensor:` (e.g. `sensor: wifi`).")
        }
        guard let key = node["key"]?.stringValue?.trimmingCharacters(in: .whitespaces), !key.isEmpty else {
            throw EnclaveYAMLError.schemaError(message: "Condition on `\(rawSensor)` is missing `key:` (e.g. `key: ssid`).")
        }

        let negate  = node["negate"]?.boolValue ?? false
        let enabled = node["enabled"]?.boolValue ?? true

        // Check shorthand operator first (`equals: ...`, `notEquals: ...`, etc.)
        var foundOp: String?
        var rawValue: YAMLValue?

        for entry in entries where shorthandOperators.contains(entry.key) {
            foundOp = entry.key
            rawValue = entry.value
            break
        }

        if foundOp == nil {
            foundOp = node["op"]?.stringValue ?? node["operator"]?.stringValue
            rawValue = node["value"]
        }

        guard let operatorID = foundOp, !operatorID.isEmpty else {
            throw EnclaveYAMLError.schemaError(
                message: "Condition `\(rawSensor).\(key)` needs an operator such as `equals:`, `notEquals:`, `contains:`, `greaterThan:`, or `lessThan:`."
            )
        }

        let comparand: ObservationValue
        if operatorID == "isTrue" {
            comparand = .boolean(true)
        } else if operatorID == "isFalse" {
            comparand = .boolean(false)
        } else if let rawValue {
            comparand = decodeObservationValue(rawValue)
        } else {
            throw EnclaveYAMLError.schemaError(message: "Condition `\(rawSensor).\(key)` is missing a value for `\(operatorID)`.")
        }

        return RuleCondition(
            sensorID: fullSensorID(rawSensor),
            readingKey: key,
            operatorID: operatorID,
            comparand: comparand,
            negate: negate,
            enabled: enabled
        )
    }

    // MARK: - Action YAML Encode / Decode

    private static func encodeAction(_ a: ProfileAction) -> YAMLValue {
        var entries: [YAMLValue.YAMLEntry] = [
            .init("type", .string(shortActionID(a.actionPluginID)))
        ]
        if a.minTrustLevel == .trusted {
            entries.append(.init("trustedOnly", .bool(true)))
        }
        if !a.enabled {
            entries.append(.init("enabled", .bool(false)))
        }
        let reservedKeys: Set<String> = ["type", "trustedOnly", "enabled", "config"]
        for (k, v) in a.config.sorted(by: { $0.key < $1.key }) {
            if reservedKeys.contains(k) {
                // Rare collision fallback handled below
                continue
            }
            entries.append(.init(k, .string(v)))
        }
        let collisions = a.config.filter { reservedKeys.contains($0.key) }
        if !collisions.isEmpty {
            entries.append(.init(
                "config",
                .mapping(collisions.sorted(by: { $0.key < $1.key }).map { .init($0.key, .string($0.value)) })
            ))
        }
        return .mapping(entries)
    }

    private static func decodeAction(_ node: YAMLValue, trigger: ActionTrigger) throws -> ProfileYAMLBundle.ActionDraft {
        guard let entries = node.mappingEntries else {
            throw EnclaveYAMLError.schemaError(message: "Each action must be a mapping with `type:`.")
        }
        guard let rawType = node["type"]?.stringValue?.trimmingCharacters(in: .whitespaces), !rawType.isEmpty else {
            throw EnclaveYAMLError.schemaError(message: "Action entry is missing `type:` (e.g. `type: notify` or `type: onepassword.lock`).")
        }

        let trustedOnly = node["trustedOnly"]?.boolValue ?? false
        let enabled     = node["enabled"]?.boolValue ?? true

        let reserved: Set<String> = ["type", "trustedOnly", "enabled", "config", "id"]
        var config: [String: String] = [:]
        for entry in entries where !reserved.contains(entry.key) {
            if let sv = entry.value.stringValue {
                config[entry.key] = sv
            }
        }
        if let nested = node["config"]?.mappingEntries {
            for entry in nested {
                if let sv = entry.value.stringValue {
                    config[entry.key] = sv
                }
            }
        }

        return ProfileYAMLBundle.ActionDraft(
            id: node["id"]?.stringValue.flatMap(UUID.init(uuidString:)),
            actionPluginID: fullActionID(rawType),
            trigger: trigger,
            config: config,
            minTrustLevel: trustedOnly ? .trusted : .untrusted,
            enabled: enabled
        )
    }

    // MARK: - Places YAML Encode / Decode

    public static func encodePlaces(_ places: [Place]) -> String {
        let items: [YAMLValue] = places.sorted(by: { $0.name < $1.name }).map { p in
            .mapping([
                .init("name", .string(p.name)),
                .init("latitude", .double(p.latitude)),
                .init("longitude", .double(p.longitude)),
                .init("radiusMetres", .int(Int(round(p.radiusMetres)))),
            ])
        }
        return EnclaveYAML.stringify(
            .mapping([.init("places", .array(items))]),
            headerComment: "Enclave Named Places — drift-tolerant geofences used by `location.currentPlace`."
        )
    }

    public static func decodePlaces(_ yamlText: String) throws -> [(name: String, latitude: Double, longitude: Double, radiusMetres: Double)] {
        let root = try EnclaveYAML.parse(yamlText)
        let list = root["places"]?.arrayValue ?? root.arrayValue ?? []
        return try list.map { item in
            guard let name = item["name"]?.stringValue?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
                throw EnclaveYAMLError.schemaError(message: "Each place in `places.yaml` requires a `name:`.")
            }
            guard let lat = item["latitude"]?.doubleValue, let lon = item["longitude"]?.doubleValue else {
                throw EnclaveYAMLError.schemaError(message: "Place `\(name)` requires numeric `latitude:` and `longitude:`.")
            }
            let radius = item["radiusMetres"]?.doubleValue ?? item["radius"]?.doubleValue ?? 100
            return (name, lat, lon, max(20, radius))
        }
    }

    // MARK: - Notifications YAML Encode / Decode

    public static func encodeNotifications(_ doc: NotificationsYAMLDocument) -> String {
        let watchdogs = YAMLValue.mapping([
            .init("cameraActive", .mapping([
                .init("enabled", .bool(doc.notifyOnCameraActive)),
                .init("title", .string(doc.templates.cameraActiveTitle)),
                .init("body", .string(doc.templates.cameraActiveBody)),
            ])),
            .init("microphoneActive", .mapping([
                .init("enabled", .bool(doc.notifyOnMicrophoneActive)),
                .init("title", .string(doc.templates.microphoneActiveTitle)),
                .init("body", .string(doc.templates.microphoneActiveBody)),
            ])),
            .init("persistenceAnomaly", .mapping([
                .init("enabled", .bool(doc.notifyOnPersistenceAnomaly)),
            ])),
            .init("remoteSession", .mapping([
                .init("enabled", .bool(doc.notifyOnRemoteSession)),
            ])),
            .init("systemProxy", .mapping([
                .init("enabled", .bool(doc.notifyOnProxyChange)),
            ])),
            .init("arpAnomaly", .mapping([
                .init("monitorEnabled", .bool(doc.arpWatchEnabled)),
                .init("alertEnabled", .bool(doc.notifyOnArpAnomaly)),
                .init("title", .string(doc.templates.arpAnomalyTitle)),
                .init("body", .string(doc.templates.arpAnomalyBody)),
            ])),
            .init("trustChange", .mapping([
                .init("enabled", .bool(doc.notifyOnTrustChange)),
                .init("trustedTitle", .string(doc.templates.trustedTitle)),
                .init("trustedBody", .string(doc.templates.trustedBody)),
                .init("untrustedTitle", .string(doc.templates.untrustedTitle)),
                .init("untrustedBody", .string(doc.templates.untrustedBody)),
            ])),
            .init("profileTransitions", .mapping([
                .init("enabled", .bool(doc.notifyOnProfileChange)),
            ])),
            .init("inactivity", .mapping([
                .init("enabled", .bool(doc.notifyOnInactive)),
                .init("thresholdMinutes", .int(doc.idleThresholdMinutes)),
                .init("title", .string(doc.templates.inactiveTitle)),
                .init("body", .string(doc.templates.inactiveBody)),
            ])),
            .init("lidState", .mapping([
                .init("enabled", .bool(doc.notifyOnLidClosed)),
            ])),
            .init("screenLock", .mapping([
                .init("enabled", .bool(doc.notifyOnScreenLocked)),
            ])),
        ])

        let rulesArray: [YAMLValue] = doc.customRules.map { r in
            var entries: [YAMLValue.YAMLEntry] = [
                .init("id", .string(r.id.uuidString)),
                .init("name", .string(r.name)),
                .init("enabled", .bool(r.enabled)),
                .init("title", .string(r.title)),
            ]
            if !r.body.isEmpty {
                entries.append(.init("body", .string(r.body)))
            }
            if r.cooldownSeconds != 5 {
                entries.append(.init("cooldownSeconds", .int(r.cooldownSeconds)))
            }
            if r.notifyOnClear {
                entries.append(.init("notifyOnClear", .bool(true)))
                if !r.clearTitle.isEmpty { entries.append(.init("clearTitle", .string(r.clearTitle))) }
                if !r.clearBody.isEmpty  { entries.append(.init("clearBody", .string(r.clearBody))) }
            }
            entries.append(.init("when", encodeConditionGroup(r.when)))
            return .mapping(entries)
        }

        let root = YAMLValue.mapping([
            .init("enabled", .bool(doc.notificationsEnabled)),
            .init("sound", .bool(doc.notificationSoundEnabled)),
            .init("floatingHUD", .bool(doc.showFloatingHUD)),
            .init("watchdogs", watchdogs),
            .init("customRules", .array(rulesArray)),
        ])

        return EnclaveYAML.stringify(
            root,
            headerComment: "Enclave Notifications & Watchdogs Configuration\nTemplate variables: {{ssid}}, {{place}}, {{trust}}, {{camera}}, {{gatewayIP}}, {{gatewayMAC}}, {{reason}}, {{idleMinutes}}"
        )
    }

    public static func decodeNotifications(_ yamlText: String) throws -> NotificationsYAMLDocument {
        let root = try EnclaveYAML.parse(yamlText)
        var doc = NotificationsYAMLDocument()
        doc.notificationsEnabled     = root["enabled"]?.boolValue ?? doc.notificationsEnabled
        doc.notificationSoundEnabled = root["sound"]?.boolValue ?? doc.notificationSoundEnabled
        doc.showFloatingHUD          = root["floatingHUD"]?.boolValue ?? doc.showFloatingHUD

        if let wd = root["watchdogs"] {
            if let cam = wd["cameraActive"] {
                doc.notifyOnCameraActive = cam["enabled"]?.boolValue ?? doc.notifyOnCameraActive
                doc.templates.cameraActiveTitle = cam["title"]?.stringValue ?? doc.templates.cameraActiveTitle
                doc.templates.cameraActiveBody  = cam["body"]?.stringValue  ?? doc.templates.cameraActiveBody
            }
            if let mic = wd["microphoneActive"] {
                doc.notifyOnMicrophoneActive = mic["enabled"]?.boolValue ?? doc.notifyOnMicrophoneActive
                doc.templates.microphoneActiveTitle = mic["title"]?.stringValue ?? doc.templates.microphoneActiveTitle
                doc.templates.microphoneActiveBody  = mic["body"]?.stringValue  ?? doc.templates.microphoneActiveBody
            }
            if let pers = wd["persistenceAnomaly"] {
                doc.notifyOnPersistenceAnomaly = pers["enabled"]?.boolValue ?? doc.notifyOnPersistenceAnomaly
            }
            if let rem = wd["remoteSession"] {
                doc.notifyOnRemoteSession = rem["enabled"]?.boolValue ?? doc.notifyOnRemoteSession
            }
            if let prx = wd["systemProxy"] {
                doc.notifyOnProxyChange = prx["enabled"]?.boolValue ?? doc.notifyOnProxyChange
            }
            if let arp = wd["arpAnomaly"] {
                doc.arpWatchEnabled    = arp["monitorEnabled"]?.boolValue ?? doc.arpWatchEnabled
                doc.notifyOnArpAnomaly = arp["alertEnabled"]?.boolValue   ?? doc.notifyOnArpAnomaly
                doc.templates.arpAnomalyTitle = arp["title"]?.stringValue ?? doc.templates.arpAnomalyTitle
                doc.templates.arpAnomalyBody  = arp["body"]?.stringValue  ?? doc.templates.arpAnomalyBody
            }
            if let tr = wd["trustChange"] {
                doc.notifyOnTrustChange = tr["enabled"]?.boolValue ?? doc.notifyOnTrustChange
                doc.templates.trustedTitle   = tr["trustedTitle"]?.stringValue   ?? doc.templates.trustedTitle
                doc.templates.trustedBody    = tr["trustedBody"]?.stringValue    ?? doc.templates.trustedBody
                doc.templates.untrustedTitle = tr["untrustedTitle"]?.stringValue ?? doc.templates.untrustedTitle
                doc.templates.untrustedBody  = tr["untrustedBody"]?.stringValue  ?? doc.templates.untrustedBody
            }
            if let prof = wd["profileTransitions"] {
                doc.notifyOnProfileChange = prof["enabled"]?.boolValue ?? doc.notifyOnProfileChange
            }
            if let idle = wd["inactivity"] {
                doc.notifyOnInactive     = idle["enabled"]?.boolValue ?? doc.notifyOnInactive
                doc.idleThresholdMinutes = max(1, idle["thresholdMinutes"]?.intValue ?? doc.idleThresholdMinutes)
                doc.templates.inactiveTitle = idle["title"]?.stringValue ?? doc.templates.inactiveTitle
                doc.templates.inactiveBody  = idle["body"]?.stringValue  ?? doc.templates.inactiveBody
            }
            if let lid = wd["lidState"] {
                doc.notifyOnLidClosed = lid["enabled"]?.boolValue ?? doc.notifyOnLidClosed
            }
            if let lock = wd["screenLock"] {
                doc.notifyOnScreenLocked = lock["enabled"]?.boolValue ?? doc.notifyOnScreenLocked
            }
        }

        if let arr = root["customRules"]?.arrayValue {
            doc.customRules = try arr.map { item in
                guard let name = item["name"]?.stringValue?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
                    throw EnclaveYAMLError.schemaError(message: "Each custom notification rule requires a `name:`.")
                }
                guard let title = item["title"]?.stringValue, !title.isEmpty else {
                    throw EnclaveYAMLError.schemaError(message: "Custom notification rule `\(name)` requires a `title:`.")
                }
                let whenNode = item["when"] ?? .mapping([])
                let when = try decodeConditionGroup(whenNode)
                return NotificationRule(
                    id: item["id"]?.stringValue.flatMap(UUID.init(uuidString:)) ?? UUID(),
                    name: name,
                    enabled: item["enabled"]?.boolValue ?? true,
                    when: when,
                    title: title,
                    body: item["body"]?.stringValue ?? "",
                    notifyOnClear: item["notifyOnClear"]?.boolValue ?? false,
                    clearTitle: item["clearTitle"]?.stringValue ?? "",
                    clearBody: item["clearBody"]?.stringValue ?? "",
                    cooldownSeconds: item["cooldownSeconds"]?.intValue ?? 5
                )
            }
        }

        return doc
    }

    // MARK: - ObservationValue Helpers

    private static func encodeObservationValue(_ v: ObservationValue) -> YAMLValue {
        switch v {
        case .boolean(let b):
            return .bool(b)
        case .number(let n):
            if n.truncatingRemainder(dividingBy: 1) == 0 {
                return .int(Int(n))
            }
            return .double(n)
        case .string(let s):
            return .string(s)
        case .strings(let arr):
            return .array(arr.map { .string($0) })
        }
    }

    private static func decodeObservationValue(_ v: YAMLValue) -> ObservationValue {
        switch v {
        case .bool(let b):
            return .boolean(b)
        case .int(let i):
            return .number(Double(i))
        case .double(let d):
            return .number(d)
        case .string(let s):
            return .string(s)
        case .array(let arr):
            return .strings(arr.compactMap { $0.stringValue })
        case .null, .mapping:
            return .string("")
        }
    }
}
