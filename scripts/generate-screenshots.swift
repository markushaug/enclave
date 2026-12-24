#!/usr/bin/swift
/// Generates studio-quality README showcase images (`docs/hero.png` and `docs/watchdogs.png`)
/// using SwiftUI `ImageRenderer` with zero personal data.
import AppKit
import SwiftUI

let repoRoot: String = {
    let script = CommandLine.arguments[0]
    let full = URL(fileURLWithPath: script).standardizedFileURL.path
    let scriptsDir = (full as NSString).deletingLastPathComponent
    return (scriptsDir as NSString).deletingLastPathComponent
}()

let logoImage: NSImage? = NSImage(contentsOfFile: "\(repoRoot)/Resources/enclave-logo.png")

// MARK: - Palette

let studioTop    = Color(red: 0.043, green: 0.071, blue: 0.114) // #0B121D
let studioBottom = Color(red: 0.024, green: 0.043, blue: 0.075) // #060B13
let emerald      = Color(red: 0.063, green: 0.725, blue: 0.506) // #10B981
let winBg        = Color(red: 0.094, green: 0.110, blue: 0.137) // #181C23
let sidebarBg    = Color(red: 0.075, green: 0.088, blue: 0.112) // #13161C
let cardBg       = Color(red: 0.125, green: 0.145, blue: 0.180) // #20252E
let rowBg        = Color(red: 0.098, green: 0.114, blue: 0.143)
let borderSubtle = Color.white.opacity(0.09)

// MARK: - Reusable Chrome

struct StudioCanvas<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            LinearGradient(colors: [studioTop, studioBottom], startPoint: .topLeading, endPoint: .bottomTrailing)

            // Ambient emerald + blue glows
            Circle()
                .fill(emerald.opacity(0.14))
                .frame(width: 680, height: 680)
                .blur(radius: 130)
                .offset(x: 340, y: 180)

            Circle()
                .fill(Color.blue.opacity(0.10))
                .frame(width: 560, height: 560)
                .blur(radius: 120)
                .offset(x: -380, y: -180)

            content()
        }
        .frame(width: width, height: height)
        .environment(\.colorScheme, .dark)
    }
}

struct TrafficLights: View {
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 11, height: 11)
            Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 11, height: 11)
            Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25)).frame(width: 11, height: 11)
        }
    }
}

struct SwitchPill: View {
    let on: Bool
    var body: some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule()
                .fill(on ? emerald : Color.white.opacity(0.16))
                .frame(width: 34, height: 19)
            Circle()
                .fill(Color.white)
                .frame(width: 15, height: 15)
                .padding(.horizontal, 2)
        }
    }
}

// MARK: - 1. Hero Graphic (1380 × 820)

struct HeroGraphic: View {
    var body: some View {
        StudioCanvas(width: 1380, height: 820) {
            VStack(spacing: 26) {
                ZStack(alignment: .topTrailing) {
                    mainWindow
                        .frame(width: 1180, height: 650)
                        .padding(.trailing, 64)
                        .padding(.top, 28)

                    // Floating HUD notification card (top-right overlap)
                    hudBanner
                        .offset(x: 0, y: 0)
                }

                // Bottom trust badges
                HStack(spacing: 14) {
                    bottomBadge(dot: emerald, text: "100% On-Device · Zero Telemetry")
                    bottomBadge(dot: nil, text: "Signed & Notarized · Built-in Auto-Updater")
                    bottomBadge(dot: nil, text: "24 Live Sensors · 21 Actions")
                    bottomBadge(dot: nil, text: "Pairs with ScreenPrivacy")
                }
            }
            .padding(36)
        }
    }

    private func bottomBadge(dot: Color?, text: String) -> some View {
        HStack(spacing: 8) {
            if let dot {
                Circle().fill(dot).frame(width: 7, height: 7)
            }
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.86))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    private var hudBanner: some View {
        HStack(spacing: 12) {
            Group {
                if let img = logoImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "shield.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(emerald)
                }
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("☕ Public Café — Untrusted")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("now")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                }
                Text("1Password & Keychain locked · ScreenPrivacy active")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.74))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(width: 375)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color(red: 0.125, green: 0.155, blue: 0.205))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(emerald.opacity(0.45), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.45), radius: 24, x: 0, y: 12)
    }

    private var mainWindow: some View {
        HStack(spacing: 0) {
            // 1. Left Navigation Sidebar
            VStack(alignment: .leading, spacing: 4) {
                TrafficLights()
                    .padding(.horizontal, 14)
                    .padding(.top, 14)
                    .padding(.bottom, 14)

                sidebarRow("Overview", icon: "shield.lefthalf.filled", selected: false)
                sidebarRow("Profiles", icon: "square.stack.3d.up", selected: true)
                sidebarRow("Notifications", icon: "bell.badge", selected: false)
                sidebarRow("Places", icon: "mappin.and.ellipse", selected: false)

                Text("System")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.38))
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 2)

                sidebarRow("Sensors", icon: "waveform", selected: false)
                sidebarRow("General", icon: "gearshape", selected: false)
                sidebarRow("About", icon: "info.circle", selected: false)

                Spacer()

                Divider().overlay(borderSubtle)
                HStack(spacing: 7) {
                    Image(systemName: "shield")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.orange)
                    Text("Untrusted")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Text("1 active")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.48))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .frame(width: 178)
            .background(sidebarBg)

            Rectangle().fill(borderSubtle).frame(width: 1)

            // 2. Profiles Column
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Enclave — Profiles")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider().overlay(borderSubtle)

                VStack(spacing: 4) {
                    profileItem(name: "Home", subtitle: "Trusted · 3 cond.", dotColor: emerald, active: false, selected: false)
                    profileItem(name: "Office", subtitle: "Trusted · 2 cond.", dotColor: emerald, active: false, selected: false)
                    profileItem(name: "Public Café", subtitle: "Untrusted · Active", dotColor: .orange, active: true, selected: true)
                }
                .padding(8)

                Spacer()

                Divider().overlay(borderSubtle)
                HStack(spacing: 12) {
                    Image(systemName: "plus").font(.system(size: 12))
                    Image(systemName: "minus").font(.system(size: 12))
                    Spacer()
                }
                .foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .frame(width: 205)
            .background(winBg.opacity(0.96))

            Rectangle().fill(borderSubtle).frame(width: 1)

            // 3. Profile Detail Pane
            VStack(alignment: .leading, spacing: 0) {
                // Header
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.orange)
                        Text("Public Café")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                        HStack(spacing: 6) {
                            Circle().fill(emerald).frame(width: 8, height: 8)
                            Text("Active")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.08)))

                        Spacer()
                    }

                    HStack(spacing: 12) {
                        // Trust segmented control
                        HStack(spacing: 0) {
                            Text("Untrusted")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.16)))
                            Text("Trusted")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.55))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                        }
                        .padding(2)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))

                        Spacer()

                        // Pane tabs
                        HStack(spacing: 0) {
                            Text("Conditions (3)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.16)))
                            Text("Actions (3)")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.6))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                            Text("YAML")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.6))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                        }
                        .padding(2)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                    }
                }
                .padding(18)

                Divider().overlay(borderSubtle)

                // Conditions + Automatic Actions Showcase
                VStack(alignment: .leading, spacing: 14) {
                    // Boolean ALL (AND) Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text("ALL (AND)")
                                .font(.system(size: 11, weight: .bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.accentColor.opacity(0.22)))
                                .foregroundStyle(Color(red: 0.38, green: 0.68, blue: 1.0))

                            Text("All of the following are true")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white.opacity(0.6))

                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill")
                                Text("True")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(emerald)

                            Spacer()
                        }

                        conditionRow(sensor: "Location", prop: "Current Place", op: "≠", val: "Home", live: "now: Outside")
                        andDivider
                        conditionRow(sensor: "Location", prop: "Current Place", op: "≠", val: "Office", live: "now: Outside")
                        andDivider
                        conditionRow(sensor: "Monitors", prop: "External Count", op: "=", val: "0", live: "now: 0")
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(cardBg))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.accentColor.opacity(0.28), lineWidth: 1))

                    // Triggered Actions Preview Card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "bolt.shield.fill")
                                .foregroundStyle(emerald)
                            Text("Triggered Automatically When Entering Public Café")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.88))
                            Spacer()
                        }

                        HStack(spacing: 10) {
                            actionChip(icon: "key.fill", title: "Lock 1Password", detail: "Locks vaults immediately")
                            actionChip(icon: "eye.slash.fill", title: "Open ScreenPrivacy", detail: "Blurs screen & tabs")
                            actionChip(icon: "terminal.fill", title: "ssh-add -D", detail: "Clears loaded SSH keys")
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(cardBg.opacity(0.75)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(borderSubtle, lineWidth: 1))
                }
                .padding(18)

                Spacer()
            }
            .frame(maxWidth: .infinity)
            .background(winBg)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.55), radius: 32, x: 0, y: 18)
    }

    private var andDivider: some View {
        Text("AND")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Color(red: 0.38, green: 0.68, blue: 1.0).opacity(0.85))
            .padding(.leading, 26)
    }

    private func sidebarRow(_ title: String, icon: String, selected: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(selected ? .white : Color(red: 0.38, green: 0.68, blue: 1.0))
                .frame(width: 18)
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? .white : .white.opacity(0.78))
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.85) : Color.clear)
        )
        .padding(.horizontal, 8)
    }

    private func profileItem(name: String, subtitle: String, dotColor: Color, active: Bool, selected: Bool) -> some View {
        HStack(spacing: 9) {
            ZStack {
                Circle().fill(active ? dotColor : dotColor.opacity(0.4)).frame(width: 8, height: 8)
                if active {
                    Circle().stroke(dotColor.opacity(0.6), lineWidth: 1).frame(width: 12, height: 12)
                }
            }
            .frame(width: 14)

            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.system(size: 13, weight: active ? .semibold : .regular))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(active ? emerald : .white.opacity(0.48))
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(selected ? Color.white.opacity(0.11) : Color.clear)
        )
    }

    private func conditionRow(sensor: String, prop: String, op: String, val: String, live: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.square.fill")
                .foregroundStyle(Color.accentColor)
                .font(.system(size: 13))
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(emerald)
                .font(.system(size: 13))
            Text(sensor)
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.09)))
                .foregroundStyle(.white.opacity(0.9))
            Text(prop)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.65))
            Text(op)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(op == "≠" ? Color.orange : .white)
            Text(val)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
            Spacer()
            Text(live)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.40))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(rowBg))
    }

    private func actionChip(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(emerald)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(rowBg))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(borderSubtle, lineWidth: 1))
    }
}

// MARK: - 2. Watchdogs & YAML Dual Showcase (1380 × 720)

struct WatchdogsAndYAMLGraphic: View {
    var body: some View {
        StudioCanvas(width: 1380, height: 720) {
            HStack(spacing: 26) {
                watchdogsPanel
                    .frame(width: 660, height: 630)
                yamlPanel
                    .frame(width: 620, height: 630)
            }
            .padding(36)
        }
    }

    private var watchdogsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                TrafficLights()
                Spacer()
                Text("Notifications — Live Security Watchdogs")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                HStack(spacing: 6) {
                    Text("All Alerts").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                    SwitchPill(on: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(sidebarBg)

            Divider().overlay(borderSubtle)

            VStack(alignment: .leading, spacing: 12) {
                Text("Passive user-space watchdogs — zero root daemons, zero TCC permission prompts.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.60))

                VStack(spacing: 0) {
                    watchdogItem(icon: "video.fill", title: "Camera activation", badge: "Idle · 1 camera", sub: "CoreMediaIO hardware metadata — alerts the instant any app captures video.", hot: false)
                    Divider().overlay(borderSubtle).padding(.leading, 44)
                    watchdogItem(icon: "mic.fill", title: "Microphone activation", badge: "Idle · 2 mics", sub: "CoreAudio HAL metadata — detects audio input capture with zero permissions.", hot: false)
                    Divider().overlay(borderSubtle).padding(.leading, 44)
                    watchdogItem(icon: "doc.badge.gearshape.fill", title: "Persistence watch", badge: "48 items baselined", sub: "Event-driven kqueue watch on LaunchAgents, LaunchDaemons & ~/.ssh/authorized_keys.", hot: false)
                    Divider().overlay(borderSubtle).padding(.leading, 44)
                    watchdogItem(icon: "terminal.fill", title: "Incoming SSH & remote sessions", badge: "No remote logins", sub: "Reads Darwin utmpx user accounting in microseconds.", hot: false)
                    Divider().overlay(borderSubtle).padding(.leading, 44)
                    watchdogItem(icon: "globe.badge.chevron.backward", title: "System proxy & VPN posture", badge: "No proxy · VPN up", sub: "Alerts if HTTP/SOCKS/PAC interception proxies turn on; exposes vpnActive to rules.", hot: false)
                    Divider().overlay(borderSubtle).padding(.leading, 44)
                    watchdogItem(icon: "network.badge.shield.half.filled", title: "ARP Gateway MAC integrity", badge: "Nominal · a4:cf:12:8e:40:01", sub: "Baselines default gateway MAC per Wi-Fi SSID & coarse location cell.", hot: false)
                }
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(cardBg))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(borderSubtle, lineWidth: 1))
            }
            .padding(18)

            Spacer()
        }
        .background(winBg)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 26, x: 0, y: 14)
    }

    private func watchdogItem(icon: String, title: String, badge: String, sub: String, hot: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color(red: 0.38, green: 0.68, blue: 1.0))
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    HStack(spacing: 5) {
                        Circle().fill(hot ? Color.red : emerald).frame(width: 6, height: 6)
                        Text(badge)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                Text(sub)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer()
            SwitchPill(on: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var yamlPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                TrafficLights()
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.5))
                    Text("~/.config/enclave/profiles/public-cafe.yaml")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.78))
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(sidebarBg)

            Divider().overlay(borderSubtle)

            VStack(alignment: .leading, spacing: 5) {
                yamlComment("# Optional Configuration as Code — synced two-way with the UI")
                yamlKV("name", "\"Public Café\"", valColor: Color(red: 0.35, green: 0.86, blue: 0.82))
                yamlKV("trust", "untrusted", valColor: .orange)
                yamlBlock("when:")
                yamlBlock("  all:", color: Color(red: 0.78, green: 0.55, blue: 1.0))
                yamlKV("    - sensor", "location")
                yamlKV("      key", "currentPlace")
                yamlKV("      notEquals", "Home", valColor: Color(red: 0.35, green: 0.86, blue: 0.82))
                yamlKV("    - sensor", "location")
                yamlKV("      key", "currentPlace")
                yamlKV("      notEquals", "Office", valColor: Color(red: 0.35, green: 0.86, blue: 0.82))
                yamlKV("    - sensor", "monitor")
                yamlKV("      key", "externalCount")
                yamlKV("      equals", "0", valColor: emerald)
                yamlBlock("actions:")
                yamlBlock("  onActivate:", color: Color(red: 0.78, green: 0.55, blue: 1.0))
                yamlKV("    - type", "notify")
                yamlKV("      title", "\"☕ Public Café\"", valColor: Color(red: 0.35, green: 0.86, blue: 0.82))
                yamlKV("      body", "\"On {{ssid}} — locking vaults.\"", valColor: Color(red: 0.35, green: 0.86, blue: 0.82))
                yamlKV("    - type", "onepassword.lock")
                yamlKV("    - type", "open")
                yamlKV("      path", "/Applications/ScreenPrivacy.app", valColor: Color(red: 0.35, green: 0.86, blue: 0.82))
                yamlKV("    - type", "shell")
                yamlKV("      command", "\"ssh-add -D\"", valColor: Color(red: 0.35, green: 0.86, blue: 0.82))
            }
            .padding(20)

            Spacer()

            Divider().overlay(borderSubtle)
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(emerald)
                    .font(.system(size: 12))
                Text("Synced with public-cafe.yaml · Hot-reloads external Git & editor changes")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(sidebarBg.opacity(0.7))
        }
        .background(Color(red: 0.075, green: 0.090, blue: 0.115))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 26, x: 0, y: 14)
    }

    private func yamlComment(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5, design: .monospaced))
            .foregroundStyle(.white.opacity(0.40))
            .padding(.bottom, 4)
    }

    private func yamlBlock(_ key: String, color: Color = Color(red: 0.45, green: 0.72, blue: 1.0)) -> some View {
        Text(key)
            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
    }

    private func yamlKV(_ key: String, _ val: String, valColor: Color = .white.opacity(0.9)) -> some View {
        HStack(spacing: 0) {
            Text("\(key): ")
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(Color(red: 0.45, green: 0.72, blue: 1.0))
            Text(val)
                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                .foregroundStyle(valColor)
        }
    }
}

// MARK: - Render & Export

@MainActor
func renderPNG<V: View>(_ view: V, to outputPath: String) throws {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2.0
    guard let cgImage = renderer.cgImage else {
        throw NSError(domain: "Screenshots", code: 1, userInfo: [NSLocalizedDescriptionKey: "ImageRenderer returned nil"])
    }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "Screenshots", code: 2, userInfo: [NSLocalizedDescriptionKey: "PNG encoding failed"])
    }
    try png.write(to: URL(fileURLWithPath: outputPath))
    print("✓ Wrote \(outputPath) (\(cgImage.width)×\(cgImage.height)px)")
}

Task { @MainActor in
    do {
        try renderPNG(HeroGraphic(), to: "\(repoRoot)/docs/hero.png")
        try renderPNG(WatchdogsAndYAMLGraphic(), to: "\(repoRoot)/docs/watchdogs.png")
        exit(0)
    } catch {
        fputs("❌ \(error)\n", stderr)
        exit(1)
    }
}
dispatchMain()
