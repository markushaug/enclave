# Security Policy

## Scope & Threat Model

**Enclave** is a local-only, user-space environment-trust and posture-automation tool for macOS.

### What Enclave guarantees
- **Zero telemetry**: Enclave never phones home, reports analytics, or collects identifiers. All sensor snapshots, places, and YAML configurations stay strictly on your Mac.
- **Optional verified update checks**: By default, Enclave checks `https://api.github.com/repos/markushaug/enclave/releases/latest` at most once every 24 hours for new releases, and verifies **SHA-256 checksums**, **Apple Developer ID code signatures (`TeamIdentifier`)**, and **Apple Gatekeeper notarization** before installing. You can disable automatic update checks in **General → Updates** for strictly zero outbound network connections.
- **No root daemon & no kernel/system extensions**: Every sensor and watchdog operates strictly in standard macOS user space using public Apple frameworks (`CoreMediaIO`, `CoreAudio`, `CoreWLAN`, `CoreLocation`, `SystemConfiguration`, `IOKit`, Darwin `kqueue`, Darwin `utmpx`).
- **Untrusted by default**: New profiles start as `Untrusted`. Actions marked **Only run in Trusted environments** will not fire unless an explicitly `Trusted` profile is active.
- **No silent privilege escalation**: Enclave never prompts for `sudo` or modifies system integrity controls.

### What Enclave is NOT
- Enclave is **not** a kernel-level EDR, antivirus, or packet-filtering firewall.
- Watchdogs (such as **Persistence Watch** and **ARP Watch**) provide high-signal, low-noise visibility in user space and complement — rather than replace — macOS Gatekeeper, XProtect, FileVault, and dedicated firewall tools.
- **YAML Configuration as Code** executes whatever shell commands (`type: shell`) or scripts you configure inside `~/.config/enclave/profiles/*.yaml`. Treat `~/.config/enclave/` with the same care as `~/.zshrc` or `~/.ssh/config` (and keep permissions restricted to your user account).

---

## Reporting a Vulnerability

If you discover a security vulnerability in Enclave (for example: command injection in an action plugin, Unix socket permission issue, or unintended trust-gate bypass):

1. **Do not open a public GitHub issue** with exploit details.
2. Report it privately via GitHub's **Security Advisories** (*Security → Report a vulnerability*) or email **mh@haugmarkus.com** with reproduction steps and affected macOS / Enclave versions.
3. Expect an initial acknowledgement within a few days and coordinated disclosure once a fix is ready.
