import SwiftUI
import EnclaveSDK

/// At-a-glance status of the current environment.
///
/// Deliberately calm and uncluttered: shows current trust + detected context,
/// active profiles (with manual pin support), and only surfaces "Approaching
/// Activation" when an inactive profile actually has partial confidence.
struct OverviewView: View {

    @ObservedObject var store: EnclaveStore
    @ObservedObject var navigation: EnclaveNavigation
    @State private var showingCreateWizard = false

    private var effectiveTrust: TrustLevel {
        store.effectiveTrust
    }

    private var nearMissCandidates: [(Profile, Double)] {
        Array(
            store.profiles
                .filter { !store.isActive($0.id) }
                .map { ($0, store.currentConfidence(for: $0.id)) }
                .filter { $0.1 > 0 }
                .sorted { $0.1 > $1.1 }
                .prefix(3)
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                trustHero

                if store.profiles.isEmpty {
                    onboardingCard
                } else {
                    activeProfilesCard
                    if !nearMissCandidates.isEmpty {
                        nearMissCard
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .sheet(isPresented: $showingCreateWizard) {
            CreateProfileWizardView(store: store) { _ in
                navigation.selection = .profiles
            }
        }
    }

    // MARK: - Trust Hero

    private var trustHero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(trustColor.opacity(0.15))
                        .frame(width: 60, height: 60)
                    Image(systemName: effectiveTrust.symbolName)
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(trustColor)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(effectiveTrust.displayName) Environment")
                        .font(.title2.weight(.semibold))
                    Text(heroSubtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()
            }

            let chips = environmentChips
            if !chips.isEmpty {
                HStack(spacing: 8) {
                    ForEach(chips, id: \.label) { chip in
                        HStack(spacing: 5) {
                            Image(systemName: chip.symbol)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(chip.label)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.06))
                        )
                    }
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(trustColor.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(trustColor.opacity(0.20), lineWidth: 1)
        )
    }

    private var trustColor: Color {
        switch effectiveTrust {
        case .trusted:   return .green
        case .untrusted: return store.activeProfiles.isEmpty ? .secondary : .orange
        }
    }

    private var heroSubtitle: String {
        switch effectiveTrust {
        case .trusted:
            return "Trusted profile active. Trust-gated actions are permitted."
        case .untrusted:
            return store.activeProfiles.isEmpty
                ? "No profile is active. Trust-gated actions remain locked."
                : "Untrusted profile active. Trust-gated actions remain locked."
        }
    }

    /// Live environment context pills (Wi-Fi SSID, matched Place, power source).
    private var environmentChips: [(symbol: String, label: String)] {
        var out: [(String, String)] = []

        if let locSnap = store.snapshot(for: "com.mhds.enclave.sensors.location"),
           let placeReading = locSnap.readings.first(where: { $0.key == "currentPlace" }),
           case .string(let place) = placeReading.value, !place.isEmpty {
            out.append(("mappin.and.ellipse", place))
        }

        if let wifiSnap = store.snapshot(for: "com.mhds.enclave.sensors.wifi"),
           let ssidReading = wifiSnap.readings.first(where: { $0.key == "ssid" }),
           case .string(let ssid) = ssidReading.value, !ssid.isEmpty {
            out.append(("wifi", ssid))
        }

        if let powerSnap = store.snapshot(for: "com.mhds.enclave.sensors.power"),
           let srcReading = powerSnap.readings.first(where: { $0.key == "source" }),
           case .string(let src) = srcReading.value, !src.isEmpty {
            let isAC = src.lowercased() == "ac"
            out.append((isAC ? "bolt.fill" : "battery.75percent", isAC ? "AC Power" : "Battery"))
        }

        return out
    }

    // MARK: - First-run Onboarding Card

    private var onboardingCard: some View {
        OverviewCard(title: "Get Started", symbol: "sparkles") {
            VStack(alignment: .leading, spacing: 12) {
                Text("Capture your current Wi-Fi, location, or connected displays as a profile. Mark known-safe places like Home or Office as Trusted; everything else stays Untrusted by default.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    showingCreateWizard = true
                } label: {
                    Label("New Profile from Current Environment", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
            .padding(.top, 2)
        }
    }

    // MARK: - Active Profiles

    private var activeProfilesCard: some View {
        OverviewCard(
            title: "Active Profiles",
            symbol: "checkmark.seal",
            trailing: {
                if !store.profiles.isEmpty {
                    Menu {
                        ForEach(store.profiles) { profile in
                            let pinned = store.isPinned(profile.id)
                            Button {
                                Task { await store.togglePin(profile) }
                            } label: {
                                Label(
                                    pinned ? "Unpin \(profile.name)" : "Pin \(profile.name) Active",
                                    systemImage: pinned ? "pin.slash" : "pin"
                                )
                            }
                        }
                    } label: {
                        Label("Override", systemImage: "pin")
                            .font(.caption)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
        ) {
            if store.activeProfiles.isEmpty {
                HStack {
                    Text("No profile matches your current environment.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Manage Profiles") {
                        navigation.selection = .profiles
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                }
                .padding(.vertical, 4)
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

            if ap.isPinned {
                HStack(spacing: 3) {
                    Image(systemName: "pin.fill")
                    Text("Pinned")
                }
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                .foregroundStyle(Color.accentColor)
            }

            Spacer()

            if ap.isPinned {
                Button("Unpin") {
                    Task { await store.setPinned(ap.profile, pinned: false) }
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text("Matched")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
            }
        }
        .padding(.vertical, 3)
    }

    // MARK: - Near-miss (only rendered when non-empty)

    private var nearMissCard: some View {
        OverviewCard(title: "Partial Condition Matches", symbol: "checklist") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(nearMissCandidates, id: \.0.id) { profile, fraction in
                    nearMissRow(profile: profile, fraction: fraction)
                }
            }
        }
    }

    private func nearMissRow(profile: Profile, fraction: Double) -> some View {
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                TrustBadge(level: profile.trustLevel)
                Text(profile.name)
                    .font(.body.weight(.medium))
                Spacer()
                Text(String(format: "%.0f%% of conditions met", fraction * 100))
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
                        .frame(width: max(2, geo.size.width * min(fraction, 1.0)))
                }
            }
            .frame(height: 5)
        }
    }
}

// MARK: - Card wrapper

private struct OverviewCard<Trailing: View, Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    init(
        title: String,
        symbol: String,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.symbol = symbol
        self.trailing = trailing
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.headline)
                Spacer()
                trailing()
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
