# Enclave — Architecture Reference

Posture-aware environment trust, endpoint watchdogs, and Configuration-as-Code
automation for macOS. Forked from the modern Swift rewrite of
[ControlPlane](https://github.com/dustinrue/ControlPlane) by Dustin Rue (originally
created by David Symonds), rebranded and extended as **Enclave** by **Markus Haug**
(`com.mhds.enclave.*`).

---

## Core Model

24 sensors observe the Mac's environment (Wi-Fi, Places, camera, microphone,
LaunchAgent persistence, VPN & system proxy posture, remote SSH logins, ARP
gateway MAC baselines, monitors, power, Bluetooth, USB, idle state, etc.).

Profiles and custom notification rules evaluate recursive **Boolean Condition Trees**
(`ALL` = AND, `ANY` = OR, `NONE` = NOT) synced two-way with YAML files in
`~/.config/enclave/`:

```text
~/.config/enclave/profiles/*.yaml    ◄──►  ProfileStore (SQLite)
~/.config/enclave/places.yaml        ◄──►  PlaceStore (SQLite)
~/.config/enclave/notifications.yaml ◄──►  AlertSettings & Custom NotificationRules

Sensor snapshots → RuleEngine.evaluate()
  → recursive boolean evaluation (ALL / ANY / NONE) per profile & custom alert
  → exclusive sibling resolution + manual user pins (ProfileActivationManager)
  → EffectiveTrust = max(active profile trustLevel) ?? .untrusted
  → Profile actions fire (gated on effective trust >= action.minTrustLevel)
```

---

## Process & App Architecture

**Single process** — `Enclave.app` (installed to `~/Applications/Enclave.app` by `make run`)
is both the native Dock + Menu Bar macOS application and the local backend.

- `enclavectl` communicates over a **Unix domain socket** defined in
  `Sources/EnclaveSDK/EnclaveSocket.swift` (`~/Library/Application Support/Enclave/enclavectl.sock`).
- `SocketServer` in `EnclaveApp` listens; `RequestHandler` dispatches commands.
- `ConfigSyncManager` mirrors DB state to `~/.config/enclave/*.yaml` and hot-reloads
  external edits every ~2.5 s (or immediately via `enclavectl config reload`).

---

## Directory Layout

```text
Sources/
  EnclaveSDK/             # Shared types, ConditionTree, EnclaveYAML, ConfigCodeCodec, protocols
  EnclaveApp/             # Dock + Menu Bar macOS app, SwiftUI UI, YAML editor, GRDB stores, engine
  Sensors/                # 24 Swift Package targets (one per sensor plugin)
  Evaluators/
    Default/              # BuiltinEvaluator module (DefaultEvaluator class)
  Actions/                # 19 Swift Package targets (21 action plugins)
  enclavectl/             # CLI tool (ArgumentParser)

Tests/
  EnclaveTests/           # Unit tests for YAML codec, boolean rules, evaluator & templates

Resources/
  Enclave-Info.plist      # App bundle metadata & copyright
  AppIcon.icns            # Multi-resolution macOS squircle shield icon
  enclave-logo.png        # 512×512 PNG preview for documentation

scripts/
  generate-icon.swift     # Pure CoreGraphics vector generator for AppIcon.icns
```

---

## Plugin Conventions

1. All plugins subclass `NSObject` (`BaseSensor` for sensors, `BaseAction` for actions).
2. Every plugin module is a separate target in `Package.swift`.
3. **Module name must differ from principal class name** when needed (e.g. module
   `BuiltinEvaluator`, class `DefaultEvaluator`; module `NotifyActionPlugin`, class
   `SendNotificationAction`).
4. All cross-module symbols must be marked `public`.
5. Bundle identifier prefix is `com.mhds.enclave.*` (legacy `com.controlplane.*` databases
   are automatically imported and rewritten on first launch by `AppDatabase`).
6. Never touch `IOBluetooth` in `isApplicable()` or synchronously in `start()` — defer
   Bluetooth calls so macOS TCC cannot crash startup.
7. Never use `NSGraphicsContext` in headless icon generation scripts — use raw `CGContext`.

---

## Build, Test & Run

```bash
swift build        # Fast single-arch debug build
swift test         # Run EnclaveTests unit test suite
make build         # Universal (arm64 + x86_64) fat binaries
make run           # Assemble, sign, install ~/Applications/Enclave.app + enclavectl, launch
make icon          # Regenerate AppIcon.icns + enclave-logo.png
```

---

## Credits & License

- **Enclave**: Copyright © 2026 Markus Haug (`mh@haugmarkus.com`).
- **Upstream ControlPlane**: Created by David Symonds, maintained and rewritten in Swift
  by Dustin Rue and contributors (https://github.com/dustinrue/ControlPlane).
- **License**: GNU General Public License v2.0 — see `LICENSE` and `NOTICE`.
