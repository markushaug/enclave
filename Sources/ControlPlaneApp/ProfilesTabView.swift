import SwiftUI
import ControlPlaneSDK

/// Top-level Profiles tab: profile list on the left, detail (rules + actions) on the right.
struct ProfilesTabView: View {

    @ObservedObject var store: ControlPlaneStore
    @State private var selectedProfileID: UUID?
    @State private var showingCreateWizard = false

    private var selectedProfile: Profile? {
        store.profiles.first { $0.id == selectedProfileID }
    }

    var body: some View {
        HSplitView {
            profileList
                .frame(minWidth: 220, maxWidth: 280)

            if let profile = selectedProfile {
                ProfileDetailView(profile: profile, store: store)
                    .id(profile.id)   // force fresh view (and fresh @State) on selection change
            } else {
                emptyDetail
            }
        }
        .sheet(isPresented: $showingCreateWizard) {
            CreateProfileWizardView(store: store) { newProfileID in
                selectedProfileID = newProfileID
            }
        }
    }

    // MARK: - Empty detail placeholder

    private var emptyDetail: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 42))
                .foregroundStyle(Color.accentColor.opacity(0.7))
            Text(store.profiles.isEmpty
                 ? "No profiles yet"
                 : "Select a profile")
                .font(.title3.weight(.semibold))
            Text(store.profiles.isEmpty
                 ? "Create one from your current environment to get started."
                 : "Choose one on the left to configure its rules and actions.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            if store.profiles.isEmpty {
                Button {
                    showingCreateWizard = true
                } label: {
                    Label("New Profile from Current Environment", systemImage: "wand.and.stars")
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Profile list

    private var profileList: some View {
        VStack(spacing: 0) {
            List(store.profiles, id: \.id, selection: $selectedProfileID) { profile in
                profileRow(profile)
                    .contextMenu {
                        Button("Duplicate Profile") {
                            Task { await store.duplicateProfile(profile) }
                        }
                        Divider()
                        Button("Delete Profile", role: .destructive) {
                            Task {
                                await store.deleteProfile(profile)
                                if selectedProfileID == profile.id {
                                    selectedProfileID = nil
                                }
                            }
                        }
                    }
            }
            .listStyle(.sidebar)

            Divider()
            HStack(spacing: 0) {
                Button {
                    showingCreateWizard = true
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 28, height: 24)
                }
                .buttonStyle(.borderless)
                .help("New profile")

                Button {
                    guard let profile = selectedProfile else { return }
                    Task {
                        await store.deleteProfile(profile)
                        selectedProfileID = nil
                    }
                } label: {
                    Image(systemName: "minus")
                        .frame(width: 28, height: 24)
                }
                .buttonStyle(.borderless)
                .disabled(selectedProfile == nil)
                .help("Delete selected profile")

                Spacer()
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private func profileRow(_ profile: Profile) -> some View {
        let active = store.isActive(profile.id)
        let conf   = store.confidence(for: profile.id) ?? store.currentConfidence(for: profile.id)

        HStack(spacing: 8) {
            trustDot(profile.trustLevel, active: active)

            VStack(alignment: .leading, spacing: 1) {
                Text(profile.name)
                    .fontWeight(active ? .semibold : .regular)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(profile.trustLevel.displayName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(String(format: "%.2f", conf))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private func trustDot(_ level: TrustLevel, active: Bool) -> some View {
        let color: Color = {
            switch level {
            case .trusted:   return .green
            case .untrusted: return .red
            case .unknown:   return .secondary.opacity(0.6)
            }
        }()
        return ZStack {
            Circle()
                .fill(active ? color : color.opacity(0.35))
                .frame(width: 9, height: 9)
            if active {
                Circle()
                    .stroke(color.opacity(0.5), lineWidth: 1)
                    .frame(width: 13, height: 13)
            }
        }
        .frame(width: 14, height: 14)
    }
}
