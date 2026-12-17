# Contributing to Enclave

Contributions to **Enclave** are very welcome! Enclave is licensed under the
**GNU General Public License v2.0** (see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE)).

---

## Development Setup

Requires **macOS 14+**, **Xcode 15+**, and **Swift 5.9+**.

```bash
# Fast single-architecture build
swift build

# Run unit tests
swift test

# Build universal binaries (arm64 + x86_64)
make build

# Build, sign, install to ~/Applications/Enclave.app + ~/.local/bin/enclavectl, and launch
make run

# Regenerate AppIcon.icns and enclave-logo.png
make icon
```

---

## Adding a Sensor or Action Plugin

1. Create a new directory under `Sources/Sensors/<Name>/` (extending `BaseSensor`) or
   `Sources/Actions/<Name>/` (extending `BaseAction`).
2. Add a library product and target in `Package.swift`, and link it into `EnclaveApp`.
3. Register the plugin in `Sources/EnclaveApp/Backend.swift`.
4. Use the `com.mhds.enclave.sensors.<shortid>` or `com.mhds.enclave.action.<shortid>`
   identifier format so YAML shorthand (`sensor: <shortid>`, `type: <shortid>`) works automatically.
5. Never touch `IOBluetooth` in `isApplicable()` or synchronously during `start()` (TCC crash trap).

---

## Pull Request Checklist

- [ ] `swift build` and `swift test` pass cleanly with no new warnings
- [ ] New sensor or action targets are wired into `Package.swift`, `Backend.swift`, and `README.md`
- [ ] UI changes follow Apple's macOS Human Interface Guidelines (semantic colors, keyboard support, responsive layout)
- [ ] Upstream ControlPlane attribution and copyright notices (`LICENSE`, `NOTICE`, `AboutView.swift`) remain intact
- [ ] No personal paths, credentials, SSIDs, coordinates, or secrets committed

---

## Documentation

- [`CLAUDE.md`](CLAUDE.md) — Architecture & developer reference
- [`docs/configuration-as-code.md`](docs/configuration-as-code.md) — YAML schema & scripting guide
- [`docs/rules-engine.md`](docs/rules-engine.md) — Boolean condition tree & profile activation engine
- [`SECURITY.md`](SECURITY.md) — Threat model & vulnerability reporting
