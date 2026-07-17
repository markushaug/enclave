import SwiftUI
import AppKit

/// Simple About page rendered inside the Preferences sidebar.
///
/// Deliberately understated — one card with app name, version, macOS version,
/// credits, and a link to the source. No telemetry disclosure copy here; if
/// we ever add network calls we'll change this.
struct AboutView: View {

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    private var systemVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero
                infoCard
                creditsCard
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Hero

    private var hero: some View {
        HStack(spacing: 16) {
            appIcon
                .frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text("Enclave")
                    .font(.largeTitle.weight(.semibold))
                Text("Posture-aware automation for macOS.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var appIcon: some View {
        Group {
            if let img = NSApp.applicationIconImage {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "airplane")
                    .font(.system(size: 42))
                    .foregroundStyle(Color.accentColor)
            }
        }
    }

    // MARK: - Info card

    private var infoCard: some View {
        card(title: "About this build") {
            row("Version", value: appVersion)
            Divider()
            row("Build", value: buildNumber)
            Divider()
            row("System", value: systemVersion)
        }
    }

    // MARK: - Credits card

    private var creditsCard: some View {
        card(title: "Credits") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Enclave is a Swift rewrite of the original ControlPlane, created by David Symonds and maintained more recently by Dustin Rue and contributors.")
                    .font(.callout)
                    .foregroundStyle(.primary)
                Text("The original project's sensor-and-rule model still shapes this one; the trust-zone, guardrail, and UI work are new to Enclave.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Link(destination: URL(string: "https://github.com/dustinrue/ControlPlane")!) {
                        Label("Original ControlPlane source", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.link)
                }
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Helpers

    private func row(_ label: String, value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.callout)
    }

    private func card<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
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
