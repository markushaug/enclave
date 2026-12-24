<p align="center">
  <img src="Resources/enclave-logo.png" alt="Enclave logo" width="88" height="88">
</p>

<h1 align="center">Enclave</h1>

<p align="center">
  <strong>Put your Mac’s security and privacy on autopilot wherever you go.</strong><br>
  Automatically lock down your passwords, keys, and workspace the moment you open your MacBook in a café, hotel, train, or airport — and switch back to your everyday setup as soon as you’re safely home. Free, open source, and 100% on your Mac.
</p>

<p align="center">
  <a href="https://github.com/markushaug/enclave/releases/latest">
    <img src="https://img.shields.io/github/v/release/markushaug/enclave?label=Download%20for%20Mac&style=flat-square" alt="Download for Mac">
  </a>
  <a href="https://github.com/markushaug/enclave/actions/workflows/ci.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/markushaug/enclave/ci.yml?branch=main&style=flat-square&label=CI" alt="CI">
  </a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-black?style=flat-square&logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Privacy-100%25%20On--Device-10b981?style=flat-square" alt="100% On-Device">
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-GPL--2.0-blue?style=flat-square" alt="GPL-2.0 License">
  </a>
</p>

<p align="center">
  <img src="docs/hero.png" alt="Enclave automatically detecting an untrusted public café and locking 1Password, Keychain, and launching ScreenPrivacy" width="920">
</p>

---

## Why Enclave?

If you work from **cafés, trains, flights, hotels, client offices, or coworking spaces**, your security shouldn’t depend on remembering a manual checklist every time you open your laptop.

**Enclave** senses where your Mac is and what’s connected to it — Wi-Fi, saved Places, monitors, power, USB & Bluetooth devices, and VPN tunnels — so your Mac adapts to its surroundings automatically:

- **Untrusted until proven safe** — Mark the places you actually control (like `Home` or `Office`) as **Trusted**. Everywhere else automatically defaults to **Untrusted**.
- **Instant lockdown in public** — Walk out of home or connect to café Wi-Fi and Enclave can immediately lock **1Password** and your **macOS Keychain**, clear loaded SSH keys, or launch [**ScreenPrivacy**](https://github.com/markushaug/ScreenPrivacy).
- **Effortless comfort at home** — Arrive back home or plug into your desk display and Enclave switches to **Trusted** — mounting network drives, setting your default printer, or running macOS Shortcuts.
- **Quiet background watchdogs** — Alerts you if any app turns on your **camera** or **microphone**, if a rogue Wi-Fi router changes **gateway MACs (ARP spoofing)**, if new software installs a hidden **startup item**, if a **system proxy** intercepts traffic, or if a **remote SSH login** connects.
- **Discreet menu-bar shield** — Shows only a clean shield icon in your menu bar (green when Trusted, outlined when Untrusted) — never leaking your location or profile name on video calls.
- **Silence whenever you want** — Mute all alerts or turn off notification sounds in one click from the menu bar, while an optional top-right HUD keeps important warnings visible even during Focus / Do Not Disturb.

---

## Install

### Download for macOS *(Recommended)*

1. Download the latest **`Enclave-v*.dmg`** from [**Releases**](https://github.com/markushaug/enclave/releases/latest).
2. Open the disk image and drag **Enclave** into **Applications**.
3. Open **Enclave** and click **New Profile from Current Environment** to set up your first safe place in under 30 seconds.

> Signed and notarized with Apple, with verified automatic updates built in.

**Or install with Homebrew:**

```bash
brew tap markushaug/enclave https://github.com/markushaug/enclave
brew install --cask markushaug/enclave/enclave
```

---

## Better Together: Enclave + [ScreenPrivacy](https://github.com/markushaug/ScreenPrivacy)

Working frequently in public exposes two sides of your Mac: **what’s unlocked on the machine** and **what strangers can read on your screen**.

| Situation | [**Enclave**](https://github.com/markushaug/enclave) *(Environment & Endpoint)* | [**ScreenPrivacy**](https://github.com/markushaug/ScreenPrivacy) *(Visual & Browser Display)* |
|---|---|---|
| **In a café, train, or flight** | Detects you’re outside safe places → locks 1Password, Keychain & SSH keys, and watches for Wi-Fi / USB / proxy tampering | Automatically blurs sensitive names, emails, bank balances, browser tab titles, and URL bars against shoulder surfing |
| **On Zoom, Meet, or Loom** | Keeps profile names hidden behind a private menu-bar shield and alerts on camera & microphone activation | Redacts private client data on-screen in real time while letting *you* hover to peek |

**Pair them automatically:** In Enclave, open your `Public Café` (or `Working Outside`) profile → **Actions** → **Add Action** → **Open File or Application** → select `/Applications/ScreenPrivacy.app`. Now **ScreenPrivacy** launches automatically every time you open your MacBook outside a trusted location.

<p align="center">
  <img src="docs/watchdogs.png" alt="Enclave Live Security Watchdogs and two-way YAML Configuration as Code" width="920">
</p>

---

## Privacy First

Everything runs **100% locally in user space** on your Mac — no cloud account, no analytics, no telemetry, no root daemons, and no kernel/system extensions.

- **Zero-permission camera & mic detection:** Reads `CoreMediaIO` and `CoreAudio` hardware activity metadata directly without ever touching your video or audio stream.
- **Optional update check only:** Checks GitHub Releases at most once every 24 hours for new signed versions (verifying SHA-256 checksums, Apple Developer ID signatures, and Gatekeeper notarization before installing). Turn this off anytime in **General → Updates** for strictly zero network requests.
- **Open source & auditable:** Inspect the full source and [`SECURITY.md`](SECURITY.md) for the threat model.

---

## Under the Hood *(For Power Users & Developers)*

While everything in Enclave can be configured visually with point-and-click menus, power users get full **Configuration as Code** and scriptability out of the box:

- **Two-way YAML Configuration as Code** — Every profile syncs live with `~/.config/enclave/profiles/<name>.yaml` alongside `places.yaml` and `notifications.yaml`. Edit in Enclave’s built-in syntax-highlighted **YAML** tab (`⌘S`), or manage your setup in VS Code, Neovim, and Git with automatic hot-reload. See [`docs/configuration-as-code.md`](docs/configuration-as-code.md).
- **True Boolean Rule Engine (`all` / `any` / `none`)** — Combine any of the 24 sensors with nested `AND`, `OR`, and `NOT` groups and see live `✓`/`✗` diagnostics next to every condition. See [`docs/rules-engine.md`](docs/rules-engine.md).
- **Inline Shell Commands & CLI** — Run inline `/bin/zsh -lc` commands (`type: shell`) with `$ENCLAVE_PROFILE_NAME`, `$ENCLAVE_PROFILE_TRUST`, and `$ENCLAVE_TRIGGER`, or drive Enclave from scripts with `enclavectl`.

```yaml
# ~/.config/enclave/profiles/public-cafe.yaml
name: Public Café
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
      title: "☕ Public Café"
      body: "Connected to {{ssid}} — locking vaults."
    - type: onepassword.lock
    - type: open
      path: /Applications/ScreenPrivacy.app
    - type: shell
      command: "ssh-add -D"
  onDeactivate: []
```

<details>
<summary><strong>All 24 Built-in Sensors</strong></summary>

<br>

| Sensor | YAML `sensor` | What it detects |
|---|---|---|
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

<br>

| Action | YAML `type` | Description |
|---|---|---|
| Run Shell Command | `shell` | Runs inline `/bin/zsh -lc` commands or script files with `ENCLAVE_*` env vars |
| Send Notification | `notify` | Posts a custom banner with `{{profile}}`, `{{trust}}`, `{{ssid}}`, `{{place}}` |
| Lock 1Password | `onepassword.lock` | Locks 1Password via `op` CLI or `onepassword://lock` |
| Lock Keychain | `lockkeychain` | Locks the default login keychain |
| Run Shortcut | `shortcut` | Runs a macOS Shortcut by UUID |
| Toggle Wi-Fi | `togglewifi` | Turns Wi-Fi `on` or `off` |
| Switch Network Location | `networklocation` | Switches macOS network location |
| Open / Open & Hide | `open` / `openandhide` | Opens files/apps or launches apps hidden |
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
<summary><strong><code>enclavectl</code> CLI &amp; Building from Source</strong></summary>

<br>

```bash
# CLI usage (auto-installed to ~/.local/bin/enclavectl)
enclavectl status
enclavectl config path
enclavectl config reload
enclavectl profiles list
enclavectl profiles active
enclavectl profiles pin "Home"
enclavectl profiles unpin "Home"
enclavectl sensors readings
enclavectl notify "🛡️ Alert" --body "On {{ssid}} ({{trust}})"

# Build & run from source (macOS 14+, Xcode 15+)
git clone https://github.com/markushaug/enclave.git
cd enclave
make run
swift test
```

</details>

---

## Credits & License

**Copyright © 2026 Markus Haug** ([haugmarkus.com](https://haugmarkus.com)).

Enclave is forked from the modern Swift rewrite of [ControlPlane](https://github.com/dustinrue/ControlPlane) by **Dustin Rue**, originally created as *MarcoPolo / ControlPlane* by **David Symonds**, together with all open-source ControlPlane contributors. Uses [GRDB.swift](https://github.com/groue/GRDB.swift) (MIT) and [swift-argument-parser](https://github.com/apple/swift-argument-parser) (Apache 2.0).

Licensed under the **GNU General Public License v2.0** — see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).
