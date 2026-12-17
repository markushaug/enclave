# Configuration as Code (YAML)

Enclave stores all profiles, named places, and notification/watchdog settings as
clean, version-controllable YAML files under **`~/.config/enclave/`**:

```text
~/.config/enclave/
├── profiles/
│   ├── home.yaml
│   ├── office.yaml
│   └── public-wifi.yaml
├── places.yaml
└── notifications.yaml
```

You can edit these files directly in **Enclave's built-in YAML tab** (`⌘S` to apply),
or externally in VS Code, Cursor, Neovim, or Git. External edits hot-reload
automatically within ~2.5 seconds — or immediately via:

```bash
enclavectl config reload
```

---

## Profile Schema (`profiles/<slug>.yaml`)

```yaml
id: 00000000-0000-0000-0000-000000000001   # Optional; auto-generated if omitted
name: Home                                 # Unique display name
trust: trusted                             # trusted | untrusted (default: untrusted)
exclusive: true                            # Optional; suppresses lower-priority profiles

when:
  all:                                     # all (AND) | any (OR) | none (NOT)
    - sensor: location
      key: currentPlace
      equals: Home
    - any:                                 # Nested subgroup (arbitrary depth)
        - sensor: wifi
          key: ssid
          equals: HomeWiFi-5G
        - sensor: wifi
          key: ssid
          equals: HomeWiFi-2G

actions:
  onActivate:
    - type: notify
      title: "🏠 Home Active"
      body: "Connected to {{ssid}} ({{trust}})"
    - type: shell
      trustedOnly: true                    # Only runs when effective trust == trusted
      command: "echo 'Entered Home'"
  onDeactivate:
    - type: onepassword.lock
    - type: lockkeychain
    - type: shell
      command: "ssh-add -D"
```

### Supported Operators

Use any of the following shorthand keys on a leaf condition:

| YAML Key | Meaning | Types |
|----------|---------|-------|
| `equals` | `=` | string, boolean, number, array |
| `notEquals` | `≠` | string, boolean, number, array |
| `contains` | substring / list membership | string, array |
| `notContains` | does not contain | string, array |
| `greaterThan` / `lessThan` | `>` / `<` | number, string |
| `greaterThanOrEqual` / `lessThanOrEqual` | `≥` / `≤` | number, string |
| `startsWith` / `endsWith` | prefix / suffix match | string |
| `isTrue` / `isFalse` | boolean check | boolean |

You can also add `negate: true` or `enabled: false` on any leaf condition.

---

## Places Schema (`places.yaml`)

```yaml
places:
  - name: Home
    latitude: 37.334606
    longitude: -122.009102
    radiusMetres: 100
  - name: Office
    latitude: 37.774929
    longitude: -122.419416
    radiusMetres: 150
```

Rules reference places via `sensor: location`, `key: currentPlace`, `equals: Home`
(or `notEquals: Home`) so GPS jitter never flips profiles unintentionally.

---

## Notifications & Watchdogs Schema (`notifications.yaml`)

```yaml
enabled: true               # Master switch for all notifications
sound: true                 # Set to false for silent visual banners
floatingHUD: true           # Top-right on-screen HUD (visible even during Do Not Disturb)

watchdogs:
  cameraActive:
    enabled: true
    title: "📷 Camera Active"
    body: "{{camera}} started capturing video."
  microphoneActive:
    enabled: true
    title: "🎙️ Microphone Active"
    body: "{{microphone}} started capturing audio."
  persistenceAnomaly:
    enabled: true
  remoteSession:
    enabled: true
  systemProxy:
    enabled: true
  arpAnomaly:
    monitorEnabled: false
    alertEnabled: true
    title: "🛰️ Gateway MAC Changed"
    body: "Unexpected gateway MAC ({{gatewayMAC}}) on {{ssid}}."
  trustChange:
    enabled: true
    trustedTitle: "✅ Environment Trusted"
    trustedBody: "Active environment is Trusted ({{place}})."
    untrustedTitle: "⚠️ Environment Untrusted"
    untrustedBody: "Sensitive trust-gated actions are now locked."
  profileTransitions:
    enabled: true
  inactivity:
    enabled: false
    thresholdMinutes: 5
    title: "💤 Mac Inactive"
    body: "No keyboard or pointer input for {{idleMinutes}} min."
  lidState:
    enabled: false
  screenLock:
    enabled: false

customRules:
  - name: VPN Dropped on Public Wi-Fi
    enabled: true
    title: "⚠️ VPN Disconnected"
    body: "No active tunnel on {{ssid}}."
    when:
      all:
        - sensor: networkposture
          key: vpnActive
          equals: false
        - sensor: location
          key: currentPlace
          notEquals: Home
```

### Template Variables

Available in watchdog templates, custom alert rules, and `type: notify` actions:

- `{{profile}}` — profile name (for profile actions)
- `{{trust}}` — `Trusted` or `Untrusted`
- `{{trigger}}` — `activated` or `deactivated`
- `{{ssid}}` — current Wi-Fi SSID
- `{{place}}` — matched Place name
- `{{camera}}` — active camera name(s)
- `{{microphone}}` — active microphone name(s)
- `{{persistence}}` — newly detected LaunchAgent/Daemon or SSH key item(s)
- `{{ssh}}` — active incoming SSH login(s)
- `{{proxy}}` — active system proxy summary
- `{{gatewayIP}}` / `{{gatewayMAC}}` / `{{reason}}` — ARP Watch details
- `{{idleMinutes}}` / `{{idleSeconds}}` — idle duration
