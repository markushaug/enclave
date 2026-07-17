import SwiftUI
import EnclaveSDK

/// The Trust Center: user-facing toggles that control which posture signals
/// forcibly demote the environment's effective trust to Untrusted.
///
/// Each toggle binds to `UserDefaults` via `@AppStorage` on the key defined by
/// `TrustCenterSettings`. The backend reads the same values on every sensor
/// tick, so changes take effect within one poll interval without a restart.
struct TrustCenterView: View {

    @ObservedObject var store: EnclaveStore

    // Bind directly to the same UserDefaults keys the backend reads.
    @AppStorage(TrustCenterSettings.keyDemoteOnLidClosed)     private var demoteOnLid       = true
    @AppStorage(TrustCenterSettings.keyDemoteOnScreenLocked)  private var demoteOnLock      = true
    @AppStorage(TrustCenterSettings.keyDemoteOnCameraActive)  private var demoteOnCamera    = false
    @AppStorage(TrustCenterSettings.keyArpWatchEnabled)       private var arpWatchEnabled   = false
    @AppStorage(TrustCenterSettings.keyDemoteOnArpAnomaly)    private var demoteOnArp       = false
    @AppStorage(TrustCenterSettings.keyDemoteOnInactive)      private var demoteOnInactive  = false
    @AppStorage(TrustCenterSettings.keyIdleThresholdSeconds)  private var idleThreshold     = 300
    @AppStorage(TrustCenterSettings.keyAlertsEnabled)         private var alertsEnabled     = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroCard
                alertsCard
                signalsCard
                arpCard
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Alerts

    /// Master alerts toggle. Sits above the signals card so users can flip
    /// notifications off without touching individual signal toggles — useful
    /// for meetings or presentations where a lid-close banner would be
    /// disruptive but you still want trust demotion to happen.
    private var alertsCard: some View {
        Card(title: "Alerts", symbol: "bell.badge") {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: alertsEnabled ? "bell.fill" : "bell.slash")
                    .font(.title3)
                    .foregroundStyle(alertsEnabled ? Color.accentColor : .secondary)
                    .frame(width: 28)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Notify me when posture signals fire")
                        .font(.body.weight(.medium))
                    Text("Sends a macOS notification each time a signal starts or clears — e.g. \"📷 Camera became active\", \"💻 Lid closed\". Trust transitions also send notifications. Turning this off silences alerts but leaves the underlying posture behaviour running.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: $alertsEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        HStack(spacing: 16) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 56)

            VStack(alignment: .leading, spacing: 4) {
                Text("Trust Center")
                    .font(.title2.weight(.semibold))
                Text("Signals that force the environment to Untrusted, regardless of active profile. Anything the environment declares as Trusted stops being Trusted the moment any of these fires.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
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

    // MARK: - Signals

    private var signalsCard: some View {
        Card(title: "Posture Signals", symbol: "sensor.tag.radiowaves.forward") {
            VStack(spacing: 0) {
                signalRow(
                    icon: "laptopcomputer",
                    title: "Lid closed",
                    subtitle: "Demote to Untrusted when the laptop lid is closed.",
                    isOn: $demoteOnLid,
                    isActive: reasonActive(.lidClosed)
                )
                Divider().padding(.leading, 44)
                signalRow(
                    icon: "lock.display",
                    title: "Screen locked",
                    subtitle: "Demote while the login window is showing.",
                    isOn: $demoteOnLock,
                    isActive: reasonActive(.screenLocked)
                )
                Divider().padding(.leading, 44)
                signalRow(
                    icon: "video.fill",
                    title: "Camera active",
                    subtitle: "Demote when any process is capturing from the camera. Detects camera use without opening a stream.",
                    isOn: $demoteOnCamera,
                    isActive: reasonActive(.cameraActive)
                )
                Divider().padding(.leading, 44)
                idleRow
            }
        }
    }

    /// Inactivity row is special-shaped: a toggle plus a threshold stepper.
    /// The threshold applies whether or not the toggle is on — it's read by
    /// the IdleSensor to compute the `inactive` reading, which rules can use
    /// independently. The toggle only controls whether inactivity forces a
    /// trust demotion.
    private var idleRow: some View {
        VStack(spacing: 0) {
            signalRow(
                icon: "moon.zzz",
                title: "Inactive for a while",
                subtitle: "Demote after no keyboard or mouse input for the threshold below. Uses the same idle signal macOS uses to start the screen saver.",
                isOn: $demoteOnInactive,
                isActive: reasonActive(.inactive)
            )
            HStack(alignment: .center, spacing: 12) {
                // Line up under the icon column above.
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

    // MARK: - ARP

    private var arpCard: some View {
        Card(title: "ARP Watch", symbol: "network.badge.shield.half.filled") {
            VStack(spacing: 0) {
                signalRow(
                    icon: "antenna.radiowaves.left.and.right",
                    title: "Enable ARP watch",
                    subtitle: "Poll the ARP table every 15s and remember the gateway MAC address for each Wi-Fi network + coarse location. Warns if the gateway MAC unexpectedly changes for a network you've seen before.",
                    isOn: $arpWatchEnabled,
                    isActive: false
                )
                Divider().padding(.leading, 44)
                signalRow(
                    icon: "exclamationmark.shield.fill",
                    title: "Demote on ARP anomaly",
                    subtitle: "When a gateway MAC change is detected on a known network, force the environment to Untrusted until the anomaly clears. Requires ARP watch to be enabled.",
                    isOn: $demoteOnArp,
                    isActive: reasonActive(.arpAnomaly),
                    disabled: !arpWatchEnabled
                )
                if arpWatchEnabled {
                    Divider().padding(.leading, 44)
                    arpStatusRow
                }
                Divider().padding(.leading, 44)
                Text("ARP watch is a **best-effort** detector. It catches naive gateway impersonation and captive-portal-style redirection, but is not a substitute for a real network intrusion detection system.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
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

    // MARK: - Row builder

    private func signalRow(
        icon: String,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>,
        isActive: Bool,
        disabled: Bool = false
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(disabled ? Color.secondary : Color.accentColor)
                .frame(width: 28, alignment: .center)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.body.weight(.medium))
                    if isActive {
                        Text("Firing now")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(
                                Capsule().fill(Color.orange.opacity(0.2))
                            )
                            .foregroundStyle(.orange)
                    }
                }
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

    private func reasonActive(_ reason: EffectiveTrust.DegradationReason) -> Bool {
        EffectiveTrust.shared.activeReasons.contains(reason)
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
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.headline)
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
