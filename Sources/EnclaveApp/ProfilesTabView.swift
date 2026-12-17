import SwiftUI
import EnclaveSDK

/// Top-level Profiles tab: responsive profile list on the left, detail on the right.
struct ProfilesTabView: View {

    @ObservedObject var store: EnclaveStore
    @ObservedObject var navigation: EnclaveNavigation
    @State private var selectedProfileID: UUID?
    @State private var showingCreateWizard = false

    private var selectedProfile: Profile? {
        store.profiles.first { $0.id == selectedProfileID }
    }

    var body: some View {
        HSplitView {
            profileList
                .frame(minWidth: 185, idealWidth: 215, maxWidth: 260)

            Group {
                if let profile = selectedProfile {
                    ProfileDetailView(profile: profile, store: store)
                        .id(profile.id)
                } else {
                    emptyDetail
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            ensureSelection()
            if navigation.requestNewProfileWizard {
                navigation.requestNewProfileWizard = false
                showingCreateWizard = true
            }
        }
        .onChange(of: navigation.requestNewProfileWizard) { _, requested in
            if requested {
                navigation.requestNewProfileWizard = false
                showingCreateWizard = true
            }
        }
        .onChange(of: store.profiles.count) { _, _ in ensureSelection() }
        .sheet(isPresented: $showingCreateWizard) {
            CreateProfileWizardView(store: store) { newProfileID in
                selectedProfileID = newProfileID
            }
        }
    }

    private func ensureSelection() {
        if let selectedProfileID, store.profiles.contains(where: { $0.id == selectedProfileID }) {
            return
        }
        selectedProfileID = store.activeProfiles.first?.profile.id ?? store.profiles.first?.id
    }

    // MARK: - Empty detail placeholder

    private var emptyDetail: some View {
        VStack(spacing: 12) {
            Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                .font(.system(size: 40))
                .foregroundStyle(Color.accentColor.opacity(0.75))
            Text(store.profiles.isEmpty ? "No profiles yet" : "Select a profile")
                .font(.title3.weight(.semibold))
            Text(store.profiles.isEmpty
                 ? "Create a profile from your current Wi-Fi, location, or connected peripherals."
                 : "Choose a profile on the left to configure its conditions, actions, or YAML.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            if store.profiles.isEmpty {
                Button {
                    showingCreateWizard = true
                } label: {
                    Label("New Profile from Current Environment", systemImage: "plus.circle.fill")
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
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
                        let pinned = store.isPinned(profile.id)
                        Button(pinned ? "Unpin Profile" : "Pin Active") {
                            Task { await store.togglePin(profile) }
                        }
                        Button("Duplicate Profile") {
                            Task { await store.duplicateProfile(profile) }
                        }
                        Divider()
                        Button("Delete Profile", role: .destructive) {
                            Task {
                                await store.deleteProfile(profile)
                                ensureSelection()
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
                        .frame(width: 28, height: 26)
                }
                .buttonStyle(.borderless)
                .help("New profile (⌘N)")

                Button {
                    guard let profile = selectedProfile else { return }
                    Task {
                        await store.deleteProfile(profile)
                        ensureSelection()
                    }
                } label: {
                    Image(systemName: "minus")
                        .frame(width: 28, height: 26)
                }
                .buttonStyle(.borderless)
                .disabled(selectedProfile == nil)
                .help("Delete selected profile")

                Spacer()
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private func profileRow(_ profile: Profile) -> some View {
        let active    = store.isActive(profile.id)
        let pinned    = store.isPinned(profile.id)
        let tree      = store.conditionTree(for: profile)
        let condCount = tree.allLeaves().count

        HStack(spacing: 8) {
            trustDot(profile.trustLevel, active: active)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(profile.name)
                        .fontWeight(active ? .semibold : .regular)
                        .lineLimit(1)
                    if pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                HStack(spacing: 4) {
                    Text(profile.trustLevel.displayName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(pinned ? "Pinned" : (active ? "Active" : "\(condCount) cond."))
                        .font(.caption2)
                        .foregroundStyle(active ? .green : .secondary)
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
            case .untrusted: return active ? .orange : .secondary.opacity(0.6)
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
