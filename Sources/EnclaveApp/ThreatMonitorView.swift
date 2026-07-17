import SwiftUI
import EnclaveSDK

/// Threat Monitor — the app's watchdog surface.
///
/// Every row toggles a single notification. No trust demotion happens here;
/// that job belongs to profile rules. This is deliberately a one-purpose
/// screen so users don't confuse "I want an alert" with "I want trust to drop".
struct ThreatMonitorView: View {

    @ObservedObject var store: EnclaveStore

    @AppStorage(AlertSettings.keyNotifyOnLidClosed)     private var notifyLid      = false
    @AppStorage(AlertSettings.keyNotifyOnScreenLocked)  private var notifyLock     = false
    @AppStorage(AlertSettings.keyNotifyOnCameraActive)  private var notifyCamera   = true
    @AppStorage(AlertSettings.keyNotifyOnArpAnomaly)    private var notifyArp      = true
    @AppStorage(AlertSettings.keyNotifyOnInactive)      private var notifyIdle     = false
    @AppStorage(AlertSettings.keyNotifyOnTrustChange)   private var notifyTrust    = true
    @AppStorage(AlertSettings.keyArpWatchEnabled)       private var arpWatchOn     = false
    @AppStorage(AlertSettings.keyIdleThresholdSeconds)  private var idleThreshold  = 300

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero
                watchdogsCard
                idleCard
                arpCard
                trustCard
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Hero

    private var hero: some View {
        HStack(spacing: 16) {
            Image(systemName: "shield.checkerboard")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text("Threat Monitor")
                    .font(.title2.weight(.semibold))
                Text("Get notified when your Mac's environment changes. Each toggle sends a macOS notification — nothing here affects trust or fires actions.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.accentColor.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.accentColor.opacity(0.2), lineWidth: 1)
        )
    }

    // MARK: - Watchdogs

    private var watchdogsCard: some View {
        Card(title: "Watchdogs", symbol: "eye") {
            VStack(spacing: 0) {
                signalRow(
                    icon: "video.fill",
                    title: "Camera activation",
                    subtitle: "Alert when any process starts capturing from the camera. Detects use without opening a stream — no camera permission needed.",
                    isOn: $notifyCamera
                )
                Divider().padding(.leading, 44)
                signalRow(
                    icon: "laptopcomputer",
                    title: "Lid closed / opened",
                    subtitle: "Alert when the laptop lid changes state.",
                    isOn: $notifyLid
                )
                Divider().padding(.leading, 44)
                signalRow(
                    icon: "lock.display",
                    title: "Screen locked / unlocked",
                    subtitle: "Alert when the login window appears or dismisses.",
                    isOn: $notifyLock
                )
            }
        }
    }

    // MARK: - Idle

    private var idleCard: some View {
        Card(title: "Inactivity", symbol: "moon.zzz") {
            VStack(spacing: 0) {
                signalRow(
                    icon: "moon.zzz.fill",
                    title: "Notify when inactive",
                    subtitle: "Alert after no keyboard or mouse input for the threshold below. Uses the same idle signal macOS uses to start the screen saver.",
                    isOn: $notifyIdle
                )
                HStack(alignment: .center, spacing: 12) {
                    Spacer().frame(width: 28)
                    Text("Threshold")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Stepper(
                        value: Binding(
                            get: { max(1, idleThreshold / 60) },
                            set: { idleThreshold = max(30, $0 * 60) }
                        ),
                        in: 1...240,
                        step: 1
                    ) {
                        Text("\(max(1, idleThreshold / 60)) min")
                            .font(.callout.monospacedDigit())
                            .frame(width: 60, alignment: .trailing)
                    }
                    .labelsHidden()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
    }

    // MARK: - ARP watch

    private var arpCard: some View {
        Card(title: "ARP Spoof Detection", symbol: "network.badge.shield.half.filled") {
            VStack(spacing: 0) {
                signalRow(
                    icon: "antenna.radiowaves.left.and.right",
                    title: "Enable ARP watch",
                    subtitle: "Poll the ARP table every 15s and remember the gateway MAC per Wi-Fi network + coarse location. Best-effort — catches naive spoofing, not a full IDS.",
                    isOn: $arpWatchOn
                )
                Divider().padding(.leading, 44)
                signalRow(
                    icon: "exclamationmark.shield",
                    title: "Notify on ARP anomaly",
                    subtitle: "Alert when the gateway MAC changes unexpectedly on a known Wi-Fi network. Requires ARP watch to be on.",
                    isOn: $notifyArp,
                    disabled: !arpWatchOn
                )
                if arpWatchOn {
                    Divider().padding(.leading, 44)
                    arpStatusRow
                }
            }
        }
    }

    private var arpStatusRow: some View {
        let snap = store.snapshot(for: "com.mhds.enclave.sensors.arpwatch")
        let anomaly = snap?.readings.first { $0.key == "anomaly" }.flatMap { r -> Bool? in
            if case .boolean(let b) = r.value { return b } else { return nil }
        } ?? false
        let mac = snap?.readings.first { $0.key == "gatewayMAC" }.map { $0.value.description } ?? "—"
        let ssid = snap?.readings.first { $0.key == "ssid" }.map { $0.value.description } ?? "—"
        return HStack(spacing: 12) {
            Image(systemName: anomaly ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(anomaly ? .orange : .green)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(anomaly ? "Anomaly detected" : "Baseline nominal")
                    .font(.callout.weight(.medium))
                Text("SSID: \(ssid.isEmpty ? "—" : ssid) · Gateway MAC: \(mac.isEmpty ? "—" : mac)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
    }

    // MARK: - Trust changes

    private var trustCard: some View {
        Card(title: "Trust Transitions", symbol: "lock.shield.fill") {
            signalRow(
                icon: "arrow.triangle.swap",
                title: "Notify on trust change",
                subtitle: "Alert whenever the environment's effective trust flips between Trusted and Untrusted. Trust is determined by the currently-active profile's declared trust level.",
                isOn: $notifyTrust
            )
        }
    }

    // MARK: - Row builder

    private func signalRow(
        icon: String,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>,
        disabled: Bool = false
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(disabled ? Color.secondary : Color.accentColor)
                .frame(width: 28, alignment: .center)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(disabled)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .opacity(disabled ? 0.5 : 1.0)
    }
}

// MARK: - Card

private struct Card<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(.secondary)
                Text(title).font(.headline)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)
            content()
                .padding(.bottom, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.06))
        )
    }
}
