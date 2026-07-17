import SwiftUI
import EnclaveSDK

/// The Overview page: at-a-glance status of the current environment.
///
/// Shows which profiles are active, the current trust level of the environment
/// (highest trust among active profiles), and top confidence scores. This is
/// intentionally read-only — a dashboard, not a control panel.
struct OverviewView: View {

    @ObservedObject var store: EnclaveStore

    /// Live effective trust: highest declared trust among active profiles,
    /// then dropped one notch by any active degradation reason (lid closed,
    /// screen locked, expected monitor missing). This is the value guardrails
    /// gate on, so the overview matches what the engine sees.
    private var effectiveTrust: TrustLevel {
        store.effectiveTrust
    }

    /// Reasons the environment's trust is currently degraded, for display.
    private var activeReasons: [EffectiveTrust.DegradationReason] {
        Array(EffectiveTrust.shared.activeReasons).sorted { $0.rawValue < $1.rawValue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                trustHero
                if !activeReasons.isEmpty {
                    degradationCard
                }
                activeProfilesCard
                // Guardrails card intentionally omitted while the Guardrails
                // sidebar entry is hidden. The engine still runs; we just
                // don't surface a summary here.
                nearMissCard
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Degradation card

    private var degradationCard: some View {
        Card(title: "Posture Signals", symbol: "exclamationmark.shield") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(activeReasons, id: \.self) { reason in
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle")
                            .foregroundStyle(.orange)
                        Text(reasonLabel(reason))
                            .font(.callout)
                    }
                }
                Text("Effective trust is one notch below the declared trust of your active profiles.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
        }
    }

    private func reasonLabel(_ reason: EffectiveTrust.DegradationReason) -> String {
        switch reason {
        case .lidClosed:     return "Laptop lid is closed"
        case .screenLocked:  return "Screen is locked"
        case .cameraActive:  return "A camera is currently active"
        case .arpAnomaly:    return "Network ARP anomaly detected"
        case .inactive:      return "Mac has been inactive for a while"
        }
    }

    // MARK: - Guardrails summary

    private var guardrailsCard: some View {
        Card(title: "Guardrails", symbol: "shield.lefthalf.filled") {
            VStack(alignment: .leading, spacing: 6) {
                let enabled = store.guardrails.filter(\.enabled).count
                Text("\(enabled) active · \(store.guardrails.count) total")
                    .font(.callout)
                if let mostRecent = store.guardrails
                    .compactMap({ g -> (Guardrail, Date)? in
                        g.lastTriggeredAt.map { (g, $0) }
                    })
                    .max(by: { $0.1 < $1.1 }) {
                    Text("Last fired: \(mostRecent.0.name) — \(mostRecent.1.formatted(.relative(presentation: .named)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Trust hero

    private var trustHero: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(trustColor.opacity(0.15))
                    .frame(width: 72, height: 72)
                Image(systemName: effectiveTrust.symbolName)
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(trustColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(effectiveTrust.displayName + " Environment")
                    .font(.title2.weight(.semibold))
                Text(heroSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(trustColor.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(trustColor.opacity(0.2), lineWidth: 1)
        )
    }

    private var trustColor: Color {
        switch effectiveTrust {
        case .trusted:   return .green
        case .untrusted: return .orange
        }
    }

    private var heroSubtitle: String {
        switch effectiveTrust {
        case .trusted:
            return "Sensitive actions gated on trust will run when profiles activate."
        case .untrusted:
            return store.activeProfiles.isEmpty
                ? "No profile is active. Sensitive actions are blocked until you enter a Trusted environment."
                : "Sensitive actions are blocked. Mark a profile Trusted to allow them here."
        }
    }

    // MARK: - Active profiles

    private var activeProfilesCard: some View {
        Card(title: "Active Profiles", symbol: "checkmark.seal") {
            if store.activeProfiles.isEmpty {
                Text("Nothing is active right now.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.activeProfiles, id: \.profile.id) { ap in
                        activeRow(ap)
                    }
                }
            }
        }
    }

    private func activeRow(_ ap: ActiveProfile) -> some View {
        HStack(spacing: 10) {
            TrustBadge(level: ap.profile.trustLevel)
                .font(.title3)
            Text(ap.profile.name)
                .font(.body.weight(.medium))
            Spacer()
            Text(String(format: "%.2f", ap.confidence))
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Near-miss (top profiles below threshold)

    /// Show top profiles that are approaching but haven't reached their threshold.
    /// Helps the user diagnose why nothing has activated.
    private var nearMissCard: some View {
        let candidates = store.profiles
            .filter { !store.isActive($0.id) }
            .map { p -> (Profile, Double) in
                (p, store.currentConfidence(for: p.id))
            }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .prefix(3)

        return Card(title: "Approaching Activation", symbol: "chart.line.uptrend.xyaxis") {
            if candidates.isEmpty {
                Text("No inactive profiles are currently gaining confidence.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(candidates), id: \.0.id) { profile, confidence in
                        nearMissRow(profile: profile, confidence: confidence)
                    }
                }
            }
        }
    }

    private func nearMissRow(profile: Profile, confidence: Double) -> some View {
        let threshold = profile.confidenceThreshold
        let fraction = threshold > 0 ? min(confidence / threshold, 1.0) : 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                TrustBadge(level: profile.trustLevel)
                Text(profile.name)
                    .font(.body.weight(.medium))
                Spacer()
                Text(String(format: "%.2f / %.2f", confidence, threshold))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.secondary.opacity(0.15))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(fraction >= 0.75 ? Color.orange : Color.accentColor.opacity(0.6))
                        .frame(width: max(2, geo.size.width * fraction))
                }
            }
            .frame(height: 5)
        }
    }
}

// MARK: - Card wrapper

private struct Card<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.headline)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.06))
        )
    }
}
