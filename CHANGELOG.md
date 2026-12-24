# Changelog

All notable changes to **Enclave** are documented in this file.

## [0.3.0] — 2026-12-18

Initial public open-source release of **Enclave** (forked from the Swift rewrite of [ControlPlane](https://github.com/dustinrue/ControlPlane)).

### Added
- **Configuration as Code (YAML)**: Two-way sync between Enclave and `~/.config/enclave/` (`profiles/<slug>.yaml`, `places.yaml`, `notifications.yaml`), an in-app syntax-highlighted YAML code editor (`⌘S`), automatic external hot-reload, and `enclavectl config path|reload|export`.
- **Recursive Boolean Logic Engine**: Exact `ALL (AND)`, `ANY (OR)`, and `NONE (NOT)` rule groups nestable to any depth, with live per-condition match badges and live sensor value previews.
- **Endpoint & Network Security Watchdogs**:
  - **Camera Activity** (`CoreMediaIO` — zero camera permission)
  - **Microphone Activity** (`CoreAudio` HAL — zero microphone permission)
  - **Persistence Watch** (`kqueue` on `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons`, and `~/.ssh/authorized_keys`)
  - **VPN & System Proxy Posture** (`SCDynamicStore` tunnel & HTTP/HTTPS/SOCKS/PAC proxy detection)
  - **Remote Access Watch** (Darwin `utmpx` incoming SSH & off-console session detection)
  - **ARP Gateway MAC Watch** (per-SSID + coarse-location gateway MAC baselining)
- **First-Class Notifications Hub**:
  - Live telemetry badges per watchdog, customizable `{{variable}}` templates, **Test** buttons, and a live Recent Activity feed.
  - Custom boolean notification rules (`Notifications → Custom Alerts` + presets).
  - Master **All Alerts** toggle, independent **Alert Sound** toggle, and optional top-right floating HUD banner.
  - `Send Notification` (`type: notify`) profile action and `enclavectl notify`.
- **Inline Shell Commands**: `Run Shell Command` (`type: shell`) executes inline `/bin/zsh -lc` commands or script files with `$ENCLAVE_PROFILE_NAME`, `$ENCLAVE_PROFILE_TRUST`, and `$ENCLAVE_TRIGGER`.
- **Manual Profile Pinning**: Pin/unpin profiles active from the UI or `enclavectl profiles pin|unpin`.
- **Verified Auto-Updater & Signed DMG Release Pipeline**: Built-in GitHub Releases updater (`UpdateChecker`) verifying SHA-256 checksums, Apple Developer ID code signatures, and Gatekeeper notarization, alongside automated `.github/workflows/release.yml` notarization and Homebrew Cask (`Casks/enclave.rb`).
- **New Enclave Brand & App Icon**: Pure-CoreGraphics macOS squircle shield icon (`scripts/generate-icon.swift`), full Dock + Menu Bar app lifecycle, responsive SwiftUI layout, `AboutView` credits, `NOTICE`, and unit test suite (`swift test`).
