import XCTest
@testable import EnclaveSDK
@testable import BuiltinEvaluator

final class EnclaveCoreTests: XCTestCase {

    // MARK: - EnclaveYAML Parser & Serializer

    func testYAMLPreservesColonsInMACAddressesAndURLs() throws {
        let yaml = """
        # Comment line
        name: Home
        trust: trusted
        bssid: "aa:bb:cc:dd:ee:ff"
        endpoint: https://example.com:8443/health
        ports: [80, 443]
        enabled: true
        """

        let parsed = try EnclaveYAML.parse(yaml)
        XCTAssertEqual(parsed["name"]?.stringValue, "Home")
        XCTAssertEqual(parsed["trust"]?.stringValue, "trusted")
        XCTAssertEqual(parsed["bssid"]?.stringValue, "aa:bb:cc:dd:ee:ff")
        XCTAssertEqual(parsed["endpoint"]?.stringValue, "https://example.com:8443/health")
        XCTAssertEqual(parsed["enabled"]?.boolValue, true)
        XCTAssertEqual(parsed["ports"]?.arrayValue?.compactMap(\.intValue), [80, 443])
    }

    func testYAMLRejectsTabIndentation() {
        let bad = "name: Home\n\ttrust: trusted\n"
        XCTAssertThrowsError(try EnclaveYAML.parse(bad))
    }

    // MARK: - ConfigCodeCodec Profile Round-Trip

    func testProfileNestedBooleanYAMLCodecRoundTrip() throws {
        let nestedOR = ConditionGroup(combinator: .any, children: [
            .leaf(RuleCondition(
                sensorID: "com.mhds.enclave.sensors.wifi",
                readingKey: "ssid",
                operatorID: "equals",
                comparand: .string("HomeWiFi-5G")
            )),
            .leaf(RuleCondition(
                sensorID: "com.mhds.enclave.sensors.wifi",
                readingKey: "ssid",
                operatorID: "equals",
                comparand: .string("HomeWiFi-2G")
            )),
        ])

        let rootTree = ConditionGroup(combinator: .all, children: [
            .leaf(RuleCondition(
                sensorID: "com.mhds.enclave.sensors.location",
                readingKey: "currentPlace",
                operatorID: "equals",
                comparand: .string("Home")
            )),
            .group(nestedOR),
        ])

        let profile = Profile(
            name: "Home",
            exclusive: true,
            trustLevel: .trusted,
            conditionTree: rootTree
        )

        let actions = [
            ProfileAction(
                profileID: profile.id,
                actionPluginID: "com.mhds.enclave.action.shellscript",
                trigger: .onActivate,
                config: ["command": "echo 'home active'"],
                minTrustLevel: .trusted
            ),
            ProfileAction(
                profileID: profile.id,
                actionPluginID: "com.mhds.enclave.action.notify",
                trigger: .onDeactivate,
                config: ["title": "Left Home", "body": "Locking vaults"],
                minTrustLevel: .untrusted
            ),
        ]

        let yamlText = ConfigCodeCodec.encodeProfile(profile, actions: actions)
        let decoded = try ConfigCodeCodec.decodeProfile(yamlText)

        XCTAssertEqual(decoded.name, "Home")
        XCTAssertEqual(decoded.trustLevel, .trusted)
        XCTAssertTrue(decoded.exclusive)
        XCTAssertEqual(decoded.when.combinator, .all)
        XCTAssertEqual(decoded.when.children.count, 2)

        if case .group(let sub) = decoded.when.children[1] {
            XCTAssertEqual(sub.combinator, .any)
            XCTAssertEqual(sub.children.count, 2)
        } else {
            XCTFail("Expected nested ANY subgroup")
        }

        XCTAssertEqual(decoded.actions.count, 2)
        XCTAssertEqual(decoded.actions[0].actionPluginID, "com.mhds.enclave.action.shellscript")
        XCTAssertEqual(decoded.actions[0].config["command"], "echo 'home active'")
        XCTAssertEqual(decoded.actions[0].minTrustLevel, .trusted)
        XCTAssertEqual(decoded.actions[1].actionPluginID, "com.mhds.enclave.action.notify")
        XCTAssertEqual(decoded.actions[1].trigger, .onDeactivate)
    }

    func testNotificationsYAMLCodecRoundTrip() throws {
        var doc = NotificationsYAMLDocument()
        doc.notificationsEnabled = true
        doc.notificationSoundEnabled = false
        doc.notifyOnMicrophoneActive = true
        doc.notifyOnPersistenceAnomaly = true
        doc.customRules = [
            NotificationRule(
                name: "VPN Down on Public Wi-Fi",
                when: ConditionGroup(combinator: .all, children: [
                    .leaf(RuleCondition(
                        sensorID: "com.mhds.enclave.sensors.networkposture",
                        readingKey: "vpnActive",
                        operatorID: "equals",
                        comparand: .boolean(false)
                    )),
                ]),
                title: "VPN Disconnected",
                body: "Active on {{ssid}}"
            ),
        ]

        let yaml = ConfigCodeCodec.encodeNotifications(doc)
        let decoded = try ConfigCodeCodec.decodeNotifications(yaml)

        XCTAssertEqual(decoded.notificationsEnabled, true)
        XCTAssertEqual(decoded.notificationSoundEnabled, false)
        XCTAssertEqual(decoded.notifyOnMicrophoneActive, true)
        XCTAssertEqual(decoded.notifyOnPersistenceAnomaly, true)
        XCTAssertEqual(decoded.customRules.count, 1)
        XCTAssertEqual(decoded.customRules[0].name, "VPN Down on Public Wi-Fi")
    }

    // MARK: - Legacy Rule Migration

    func testLegacyRuleMigrationGroupsSameKeyEqualsIntoORAndNegatedIntoAND() {
        let pid = UUID()
        let rules: [Rule] = [
            Rule(name: "WiFi A", profileID: pid, sensorID: "com.mhds.enclave.sensors.wifi", readingKey: "ssid", operatorID: "equals", comparand: .string("HomeWiFi-2G")),
            Rule(name: "WiFi B", profileID: pid, sensorID: "com.mhds.enclave.sensors.wifi", readingKey: "ssid", operatorID: "equals", comparand: .string("HomeWiFi-5G")),
            Rule(name: "Not Office", profileID: pid, sensorID: "com.mhds.enclave.sensors.location", readingKey: "currentPlace", operatorID: "equals", comparand: .string("Office"), negate: true),
        ]

        let tree = ConditionGroup.fromLegacyRules(rules)
        XCTAssertEqual(tree.combinator, .all)
        XCTAssertEqual(tree.children.count, 2)

        guard case .leaf(let negatedPlace) = tree.children[0] else {
            return XCTFail("Expected direct leaf condition first")
        }
        XCTAssertTrue(negatedPlace.negate)

        guard case .group(let wifiOR) = tree.children[1] else {
            return XCTFail("Expected OR subgroup for duplicate positive WiFi SSID equals")
        }
        XCTAssertEqual(wifiOR.combinator, .any)
        XCTAssertEqual(wifiOR.children.count, 2)
    }

    // MARK: - DefaultEvaluator

    func testDefaultEvaluatorListContainsAndNilSafety() {
        let eval = DefaultEvaluator()

        // Nil reading should NEVER spuriously match notEquals / notContains
        XCTAssertFalse(eval.evaluate(reading: nil, operatorID: "notEquals", comparand: .string("Home")))
        XCTAssertFalse(eval.evaluate(reading: nil, operatorID: "notContains", comparand: .string("Home")))

        // .strings reading with single .string or .strings comparand
        let list = ObservationValue.strings(["Studio Display", "Built-in Retina"])
        XCTAssertTrue(eval.evaluate(reading: list, operatorID: "contains", comparand: .string("Studio Display")))
        XCTAssertTrue(eval.evaluate(reading: list, operatorID: "contains", comparand: .strings(["Studio Display"])))
        XCTAssertFalse(eval.evaluate(reading: list, operatorID: "contains", comparand: .strings(["Studio Display", "Missing"])))
    }

    // MARK: - Notification Template Engine

    func testNotificationTemplateInterpolation() {
        let snaps = [
            SensorSnapshot(
                sensorID: "com.mhds.enclave.sensors.wifi",
                displayName: "Wi-Fi",
                readings: [
                    SensorReading(key: "ssid", label: "SSID", value: .string("CafeGuest"))
                ],
                isActive: true
            ),
            SensorSnapshot(
                sensorID: "com.mhds.enclave.sensors.microphone",
                displayName: "Microphone Activity",
                readings: [
                    SensorReading(key: "activeDevices", label: "Microphones", value: .strings(["MacBook Pro Microphone"]))
                ],
                isActive: true
            ),
        ]
        let out = NotificationTemplateEngine.render(
            "{{microphone}} active on {{ssid}} ({{trust}})",
            snapshots: snaps,
            trust: .untrusted
        )
        XCTAssertEqual(out, "MacBook Pro Microphone active on CafeGuest (Untrusted)")
    }

    // MARK: - Auto-Updater Helpers

    func testUpdateVersionComparisonAndReleaseParsing() throws {
        XCTAssertTrue(UpdateVersionHelper.isNewer(candidate: "v0.4.0", than: "0.3.0"))
        XCTAssertTrue(UpdateVersionHelper.isNewer(candidate: "1.0.0", than: "0.9.9"))
        XCTAssertFalse(UpdateVersionHelper.isNewer(candidate: "0.3.0", than: "0.3.0"))
        XCTAssertFalse(UpdateVersionHelper.isNewer(candidate: "0.2.9", than: "0.3.0"))

        let json = """
        {
          "tag_name": "v0.4.0",
          "name": "Enclave v0.4.0",
          "html_url": "https://github.com/markushaug/enclave/releases/tag/v0.4.0",
          "draft": false,
          "prerelease": false,
          "body": "Signed & notarized update.",
          "assets": [
            {
              "name": "Enclave-v0.4.0.dmg",
              "browser_download_url": "https://github.com/markushaug/enclave/releases/download/v0.4.0/Enclave-v0.4.0.dmg"
            },
            {
              "name": "checksums-v0.4.0.txt",
              "browser_download_url": "https://github.com/markushaug/enclave/releases/download/v0.4.0/checksums-v0.4.0.txt"
            }
          ]
        }
        """.data(using: .utf8)!

        let info = try XCTUnwrap(UpdateVersionHelper.parseGitHubReleaseJSON(json))
        XCTAssertEqual(info.version, "0.4.0")
        XCTAssertEqual(info.dmgFileName, "Enclave-v0.4.0.dmg")
        XCTAssertNotNil(info.dmgDownloadURL)
        XCTAssertNotNil(info.checksumsURL)

        let fakeHash = String(repeating: "a1b2c3d4", count: 8)
        let checksums = "\(fakeHash)  Enclave-v0.4.0.dmg\n"
        XCTAssertEqual(UpdateVersionHelper.expectedSHA256(forFileName: "Enclave-v0.4.0.dmg", in: checksums), fakeHash)
        XCTAssertFalse(UpdateVersionHelper.isAllowedGitHubDownloadURL(URL(string: "http://github.com/markushaug/enclave")!))
        XCTAssertFalse(UpdateVersionHelper.isAllowedGitHubDownloadURL(URL(string: "https://evil.example.com/Enclave.dmg")!))
        XCTAssertEqual(UpdateVersionHelper.extractTeamIdentifier(fromCodesignOutput: "Identifier=com.mhds.enclave.app\nTeamIdentifier=UQRGU2BFFE\n"), "UQRGU2BFFE")
    }
}
