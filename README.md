<p align="center">
  <img src="Resources/enclave-logo.png" width="128" height="128" alt="Enclave App Icon" />
</p>

<h1 align="center">Enclave</h1>

<p align="center">
  <strong>Posture-aware environment trust, endpoint watchdogs &amp; Configuration-as-Code automation for macOS.</strong><br/>
  Untrusted until proven trusted.
</p>

<p align="center">
  <a href="https://github.com/markushaug/enclave/actions/workflows/ci.yml"><img src="https://github.com/markushaug/enclave/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white" alt="Swift 5.9+" />
  <img src="https://img.shields.io/badge/License-GPL--2.0-blue.svg" alt="GPL-2.0 License" />
  <img src="https://img.shields.io/badge/Telemetry-Zero-10B981" alt="Zero Telemetry" />
</p>

---

**Enclave** is a native Swift macOS app that continuously observes your Mac's physical, network, and endpoint surroundings — Wi-Fi, geographic Places, displays, Bluetooth & USB devices, camera & microphone activity, LaunchAgent persistence, VPN/proxy posture, remote SSH logins, and gateway ARP integrity — to evaluate your environment with **true boolean logic** and automate actions cleanly via **YAML Configuration as Code**.

Arrive at `"Home"` on your home Wi-Fi and your **Trusted** profile activates — mounting shares, switching printers, or running trusted scripts. Step into a café or hotel network and Enclave drops to **Untrusted**, locking 1Password vaults and your macOS keychain while passive watchdogs monitor for camera/mic capture, rogue proxies, unexpected persistence items, or gateway MAC spoofing.

Enclave is a fork of the modern Swift rewrite of [ControlPlane](https://github.com/dustinrue/ControlPlane), rebuilt around **two-state environment trust**, **nested `AND` / `OR` / `NOT` rules**, **Git-friendly YAML configuration**, **zero-root user-space security watchdogs**, and a **clean native SwiftUI interface**.

---

## Key Features

- **Configuration as Code (`~/.config/enclave/*.yaml` + In-App YAML Editor)**
  Every profile syncs two-way with `~/.config/enclave/profiles/<slug>.yaml`, alongside `places.yaml` and `notifications.yaml`. Edit visually in the GUI, in Enclave's syntax-highlighted **YAML** tab (`⌘S`), or externally in VS Code, Cursor, Neovim, or Git with automatic hot-reload.
- **True Boolean Logic (`ALL` / `ANY` / `NONE` — Nestable to Any Depth)**
  Combine sensors with exact boolean expressions — e.g. `currentPlace != "Home" AND currentPlace != "Office" AND externalCount == 0`, or `currentPlace == "Home" AND (ssid == "HomeWiFi-5G" OR ssid == "HomeWiFi-2G")` — with live per-condition `✓`/`✗` indicators and live sensor values right next to every clause.
- **Two-State Environment Trust (`Untrusted` → `Trusted`)**
  New profiles default to **Untrusted**. Mark sensitive actions **Trusted environments only**, while defensive actions (locking 1Password, locking Keychain, running `ssh-add -D`) trigger automatically when leaving trust.
- **Privacy-First Menu Bar + Full Dock & Menu Bar App**
  Shows only a shield glyph in the top-right status bar (`shield.fill` in green when Trusted, outlined `shield` when Untrusted) so screen shares and shoulder-surfing never leak profile names, while giving you a full native Dock icon, `⌘Tab` window switcher, and standard macOS menu bar (`⌘1`–`⌘7`, `⌘N`, `⌘,`).
- **Endpoint & Network Watchdogs (Zero Root, Zero TCC Spyware)**
  Real-time live status badges and customizable notifications for:
  - **Camera & Microphone Activity** — zero-permission hardware metadata via `CoreMediaIO` and `CoreAudio` HAL.
  - **Persistence Watch** — kernel `kqueue` monitoring on `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons`, and `~/.ssh/authorized_keys`.
  - **Incoming SSH & Remote Access** — reads Darwin `utmpx` user accounting in microseconds.
  - **VPN & System Proxy Posture** — event-driven `SCDynamicStore` detection of active tunnels and unexpected HTTP/HTTPS/SOCKS/PAC proxies.
  - **ARP Gateway MAC Integrity** — baselines default gateway MAC per `(SSID, coarse location)`.
- **Quiet, Controllable Alerts**
  Includes a master **All Alerts** toggle, an independent **Alert Sound** toggle (for silent visual banners), customizable `{{variable}}` templates, a top-right floating HUD option (visible even under Focus / Do Not Disturb), custom boolean alert rules, and a `Send Notification` (`type: notify`) profile action.
- **Inline Shell Commands & Native Pickers**
  Run inline `zsh` commands (`type: shell`, `command: "ssh-add -D"`) without maintaining separate script files, and pick Shortcuts, running apps, printers, Bonjour hosts, Bluetooth devices, and Network Locations from native macOS pickers.

---

## Configuration as Code Example

```yaml
# ~/.config/enclave/profiles/public-wifi.yaml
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
      title: "☕ Public Environment"
      body: "Connected to {{ssid}} — locking vaults."
    - type: onepassword.lock
    - type: lockkeychain
    - type: shell
      command: "ssh-add -D"
  onDeactivate: []
```

See [`docs/configuration-as-code.md`](docs/configuration-as-code.md) for the complete YAML schema, `places.yaml`, `notifications.yaml`, and template variables.

---

## Built-in Sensors (24)

| Sensor | YAML ID | What it observes |
|--------|---------|------------------|
| **Wi-Fi** | `wifi` | Connected SSID, BSSID, RSSI, security type, visible networks |
| **Location & Places** | `location` | CoreLocation coordinates matched against named `Places` + radius |
| **Camera Activity** | `camera` | Active video capture state & camera names (`CoreMediaIO`) |
| **Microphone Activity** | `microphone` | Active audio input capture state & mic names (`CoreAudio` HAL) |
| **Persistence Watch** | `persistence` | New `LaunchAgents`, `LaunchDaemons`, or `~/.ssh/authorized_keys` changes (`kqueue`) |
| **VPN & Proxy Posture** | `networkposture` | Routed tunnel interfaces (`utun*`/`ipsec*`/`wg*`) & system HTTP/SOCKS/PAC proxies |
| **Remote Access Watch** | `remotesession` | Incoming SSH / remote TTY sessions (`utmpx`) & off-console remote sessions |
| **ARP Watch** | `arpwatch` | Default gateway IP & MAC baseline anomalies per Wi-Fi + coarse location |
| **Idle** | `idle` | Seconds since last keyboard/pointer input & inactivity flag |
| **Bluetooth** | `bluetooth` | Connected paired devices & adapter power state |
| **USB** | `usb` | Attached USB peripherals (`vendorID:productID`) |
| **Monitor** | `monitor` | Connected displays & external display count |
| **Power** | `power` | AC vs. Battery power, charging state |
| **Laptop Lid** | `laptoplid` | Clamshell open / closed state (`IOKit`) |
| **Screen Lock** | `screenlock` | macOS login window / screen lock state |
| **Network Link** | `networklink` | Active network interfaces with friendly hardware names |
| **IP Address** | `ipaddress` | Assigned IPv4 / IPv6 addresses per interface |
| **DNS** | `dns` | Active DNS servers & search domains |
| **Host Availability** | `hostavailability` | Local network devices discovered via Bonjour / mDNS |
| **Audio Output** | `audiooutput` | Active CoreAudio output device & UID |
| **Mounted Volume** | `mountedvolume` | Attached disks and SMB / AFP network shares |
| **Active Application** | `activeapplication` | Frontmost macOS application |
| **Running Application** | `runningapplication` | Whether specific bundle identifiers are running |
| **Time of Day** | `timeofday` | Hour, minute, `HH:mm`, day of week |
| **File Presence** | `filepresence` | File or directory existence via filesystem events |

*(Note: `LaptopLidSensor` loads automatically on MacBooks and skips itself on desktop Macs.)*

---

## Built-in Actions (21)

| Action | YAML `type` | Description |
|--------|-------------|-------------|
| **Run Shell Command** | `shell` | Runs an inline `/bin/zsh -lc` command or script file with `$ENCLAVE_PROFILE_NAME`, `$ENCLAVE_PROFILE_TRUST`, `$ENCLAVE_TRIGGER` |
| **Send Notification** | `notify` | Posts a custom banner with `{{profile}}`, `{{trust}}`, `{{ssid}}`, `{{place}}` |
| **Lock 1Password** | `onepassword.lock` | Signs out / locks 1Password via `op` CLI or `onepassword://lock` |
| **Lock Keychain** | `lockkeychain` | Locks the default macOS login keychain |
| **Run Shortcut** | `shortcut` | Executes a macOS Shortcut by stable UUID (native picker in UI) |
| **Toggle Wi-Fi** | `togglewifi` | Turns Wi-Fi power `on` or `off` |
| **Switch Network Location** | `networklocation` | Switches macOS network location |
| **Open File or Application** | `open` | Opens any app, file, or folder |
| **Open & Hide Application** | `openandhide` | Launches an app in the background and hides it |
| **Quit Application** | `quitapplication` | Gracefully quits or force-terminates an application |
| **Open URL** | `openurl` | Opens an HTTP(S) or custom URL scheme |
| **Mount / Unmount Volume** | `mountvolume` / `unmountvolume` | Connects SMB/AFP shares or ejects volumes |
| **Set Desktop Background** | `desktopbackground` | Changes wallpaper on all displays or main display |
| **Set Default Printer** | `defaultprinter` | Switches default CUPS printer |
| **Prevent Display / System Sleep** | `preventdisplaysleep` / `preventsystemsleep` | Manages `IOPMAssertion` idle sleep assertions |
| **Start Screen Saver** | `startscreensaver` | Launches the macOS screen saver immediately |
| **Start / Set Time Machine** | `starttimemachine` / `timemachinedestination` | Triggers backups or updates Time Machine destination |
| **Speak** | `speak` | Speaks text aloud using macOS speech synthesis |

---

## Quick Start

### Requirements
- **macOS 14 Sonoma** or later (Apple Silicon or Intel)
- **Xcode 15+** / **Swift 5.9+**

### Build & Run

```bash
git clone https://github.com/markushaug/enclave.git
cd enclave

# Build universal binaries, sign, install to ~/Applications/Enclave.app + ~/.local/bin/enclavectl, and launch
make run

# Run unit tests
swift test

# Regenerate Resources/AppIcon.icns and Resources/enclave-logo.png from vector source
make icon
```

`Makefile` automatically uses any valid Apple Developer signing identity found in your Keychain (keeping Notification Center & Launch at Login stably registered across rebuilds) and cleanly falls back to ad-hoc signing (`-`) if none is present.

### `enclavectl` CLI

```bash
enclavectl status
enclavectl config path
enclavectl config reload
enclavectl config export
enclavectl profiles list
enclavectl profiles active
enclavectl profiles pin "Home"
enclavectl profiles unpin "Home"
enclavectl sensors readings
enclavectl notify "🛡️ Check-in" --body "Connected to {{ssid}} ({{trust}})"
enclavectl shortcuts list
```

---

## Privacy & Security

Enclave makes **zero outbound network requests**, collects **zero telemetry**, requires **no root privileges**, and installs **no kernel or system extensions**. All configuration and sensor state stay strictly local on your Mac. See [`SECURITY.md`](SECURITY.md) for the security model and vulnerability reporting.

---

## Credits & Acknowledgments

**Enclave** is designed and maintained by **Markus Haug**.

Enclave is built upon the open-source **ControlPlane** project:
- **[Dustin Rue](https://github.com/dustinrue/ControlPlane)** — author of the modern Swift rewrite of ControlPlane and longtime maintainer of ControlPlane.
- **David Symonds** — creator of the original *MarcoPolo* project from which ControlPlane evolved, together with all open-source ControlPlane contributors.
- **Third-party Swift packages**: [GRDB.swift](https://github.com/groue/GRDB.swift) by Gwendal Roué (MIT License) and [swift-argument-parser](https://github.com/apple/swift-argument-parser) by Apple Inc. (Apache License 2.0).

See [`NOTICE`](NOTICE) for full attribution and modification details under GPL-2.0 Section 2.

---

## Copyright & License

**Copyright © 2026 Markus Haug.**
Forked from ControlPlane — Copyright © Dustin Rue, David Symonds, and contributors.

Licensed under the **GNU General Public License v2.0** (or, at your option, any later version). See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE) for details.
