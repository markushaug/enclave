<p align="center">
  <img src="Resources/enclave-logo.png" width="112" height="112" alt="Enclave" />
</p>

<h1 align="center">Enclave</h1>

<p align="center">
  <strong>Environment trust, endpoint watchdogs &amp; YAML automation for macOS.</strong><br/>
  <em>Untrusted until proven trusted.</em>
</p>

<p align="center">
  <a href="https://github.com/markushaug/enclave/actions/workflows/ci.yml"><img src="https://github.com/markushaug/enclave/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white" alt="Swift 5.9+" />
  <img src="https://img.shields.io/badge/License-GPL--2.0-blue.svg" alt="GPL-2.0" />
  <img src="https://img.shields.io/badge/Telemetry-Zero-10B981" alt="Zero Telemetry" />
</p>

---

**Enclave** watches 24 local macOS signals — Wi-Fi, named geographic Places, displays, camera, microphone, LaunchAgent persistence, VPN/proxy state, remote SSH logins, and gateway ARP baselines — and switches your Mac between **Trusted** and **Untrusted** postures automatically.

Every profile is a clean YAML file in `~/.config/enclave/` that you can edit visually, inside Enclave's built-in code editor, or with Git.

## Quick Start

Requires **macOS 14+** and **Xcode 15+**.

```bash
git clone https://github.com/markushaug/enclave.git
cd enclave
make run        # Builds universal app, installs ~/Applications/Enclave.app + enclavectl, launches
```

## Example Profile (`~/.config/enclave/profiles/public-wifi.yaml`)

```yaml
name: Public Wi-Fi
trust: untrusted
when:
  all:
    - sensor: location
      key: currentPlace
      notEquals: Home
    - sensor: location
      key: currentPlace
      notEquals: Office
    - sensor: monitor
      key: externalCount
      equals: 0
actions:
  onActivate:
    - type: notify
      title: "☕ Public Network"
      body: "Connected to {{ssid}} — locking vaults."
    - type: onepassword.lock
    - type: lockkeychain
    - type: shell
      command: "ssh-add -D"
  onDeactivate: []
```

## Highlights

- **Two-State Trust (`Untrusted` → `Trusted`)** — New profiles start `Untrusted`; gate sensitive actions on `Trusted` environments and lock vaults automatically when leaving.
- **True Boolean Logic (`all` / `any` / `none`)** — Nest `AND`, `OR`, and `NOT` groups to any depth with live `✓`/`✗` diagnostics and current sensor values on every row.
- **Configuration as Code** — Two-way sync with `~/.config/enclave/{profiles/*.yaml, places.yaml, notifications.yaml}`, built-in syntax-highlighted YAML editor (`⌘S`), and automatic hot-reload.
- **User-Space Security Watchdogs (Zero Root, Zero TCC Prompts)** — Live monitoring for **Camera** (`CoreMediaIO`), **Microphone** (`CoreAudio`), **Persistence** (`kqueue` on `LaunchAgents`/`Daemons` & `~/.ssh/authorized_keys`), **Remote SSH** (`utmpx`), **System Proxies & VPN** (`SCDynamicStore`), and **ARP Gateway MACs**.
- **Controllable Notifications** — Master mute, silent-banner sound toggle, custom `{{variable}}` templates, custom boolean alert rules, and an optional top-right HUD that stays visible during Focus / Do Not Disturb.
- **Privacy-First Status Icon** — Top-right menu bar shows only a green or outlined shield so screen shares never leak your active profile name.

## Reference

- **[Configuration as Code & YAML Schema](docs/configuration-as-code.md)** — Full syntax for profiles, places, watchdogs, custom alerts, and `{{variables}}`.
- **[Boolean Rule Engine](docs/rules-engine.md)** — How condition trees, dynamic sensors, and manual pins evaluate.
- **[Security & Threat Model](SECURITY.md)** — Local-only guarantees and vulnerability disclosure.

<details>
<summary><strong>All 24 Built-in Sensors</strong></summary>

<br/>

| Sensor | YAML `sensor` | What it detects |
|--------|---------------|-----------------|
| Wi-Fi | `wifi` | SSID, BSSID, RSSI, security type, visible networks |
| Location & Places | `location` | CoreLocation matched against named `Places` + radius |
| Camera Activity | `camera` | Active video capture & device names (`CoreMediaIO`) |
| Microphone Activity | `microphone` | Active audio capture & mic names (`CoreAudio` HAL) |
| Persistence Watch | `persistence` | New `LaunchAgents`, `LaunchDaemons`, or `~/.ssh/authorized_keys` changes |
| VPN & Proxy Posture | `networkposture` | Routed VPN tunnels (`utun*`/`ipsec*`/`wg*`) & system HTTP/SOCKS/PAC proxies |
| Remote Access Watch | `remotesession` | Incoming SSH logins (`utmpx`) & off-console sessions |
| ARP Watch | `arpwatch` | Gateway IP & MAC baseline changes per `(SSID, location)` |
| Idle | `idle` | Seconds since last input & configurable inactivity flag |
| Bluetooth | `bluetooth` | Paired device connections & adapter power |
| USB | `usb` | Connected USB peripherals (`vendorID:productID`) |
| Monitor | `monitor` | Connected displays & external display count |
| Power | `power` | AC vs. Battery power, charging state |
| Laptop Lid | `laptoplid` | Clamshell open / closed state (MacBooks) |
| Screen Lock | `screenlock` | Screen locked / unlocked state |
| Network Link | `networklink` | Active network interfaces |
| IP Address | `ipaddress` | IPv4 / IPv6 addresses per interface |
| DNS | `dns` | DNS servers & search domains |
| Host Availability | `hostavailability` | Local devices discovered via Bonjour / mDNS |
| Audio Output | `audiooutput` | Default output device & UID |
| Mounted Volume | `mountedvolume` | Mounted disks and SMB / AFP shares |
| Active Application | `activeapplication` | Frontmost macOS app |
| Running Application | `runningapplication` | Whether specific bundle IDs are running |
| Time of Day | `timeofday` | Hour, minute, `HH:mm`, day of week |
| File Presence | `filepresence` | File or folder existence |

</details>

<details>
<summary><strong>All 21 Built-in Actions</strong></summary>

<br/>

| Action | YAML `type` | Description |
|--------|-------------|-------------|
| Run Shell Command | `shell` | Runs inline `/bin/zsh -lc` commands or script files with `ENCLAVE_*` env vars |
| Send Notification | `notify` | Posts a custom banner with `{{profile}}`, `{{trust}}`, `{{ssid}}`, `{{place}}` |
| Lock 1Password | `onepassword.lock` | Locks 1Password via `op` CLI or `onepassword://lock` |
| Lock Keychain | `lockkeychain` | Locks the default login keychain |
| Run Shortcut | `shortcut` | Runs a macOS Shortcut by UUID |
| Toggle Wi-Fi | `togglewifi` | Turns Wi-Fi `on` or `off` |
| Switch Network Location | `networklocation` | Switches macOS network location |
| Open / Open & Hide | `open` / `openandhide` | Opens files or launches apps hidden |
| Quit Application | `quitapplication` | Gracefully quits or force-terminates an app |
| Open URL | `openurl` | Opens a URL or custom scheme |
| Mount / Unmount Volume | `mountvolume` / `unmountvolume` | Mounts SMB/AFP shares or ejects volumes |
| Desktop Background | `desktopbackground` | Sets wallpaper on main or all displays |
| Set Default Printer | `defaultprinter` | Sets default CUPS printer |
| Prevent Display / System Sleep | `preventdisplaysleep` / `preventsystemsleep` | Holds or releases `IOPMAssertion` |
| Start Screen Saver | `startscreensaver` | Starts the screen saver |
| Time Machine | `starttimemachine` / `timemachinedestination` | Starts backup or switches destination |
| Speak | `speak` | Speaks text via macOS speech synthesis |

</details>

<details>
<summary><strong><code>enclavectl</code> CLI Commands</strong></summary>

<br/>

```bash
enclavectl status
enclavectl config path            # Show ~/.config/enclave YAML paths
enclavectl config reload          # Hot-reload YAML files from disk
enclavectl profiles list
enclavectl profiles active
enclavectl profiles pin "Home"    # Override & pin a profile active
enclavectl profiles unpin "Home"
enclavectl sensors readings
enclavectl notify "🛡️ Alert" --body "On {{ssid}} ({{trust}})"
```

</details>

---

## Credits & License

**Copyright © 2026 Markus Haug.**

Forked from the modern Swift rewrite of [ControlPlane](https://github.com/dustinrue/ControlPlane) by **Dustin Rue**, originally created as *MarcoPolo / ControlPlane* by **David Symonds**, together with all open-source ControlPlane contributors. Uses [GRDB.swift](https://github.com/groue/GRDB.swift) (MIT) and [swift-argument-parser](https://github.com/apple/swift-argument-parser) (Apache 2.0).

Licensed under the **GNU General Public License v2.0** — see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).
