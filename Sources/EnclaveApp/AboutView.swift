import SwiftUI
import AppKit

/// About page rendered inside the Enclave window.
///
/// Displays the Enclave app icon, build details, copyright notice for Markus Haug,
/// open-source lineage credits (ControlPlane by David Symonds, Dustin Rue, and
/// contributors), third-party libraries, and GPL-2.0 license notice.
struct AboutView: View {

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.3.0"
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    private var systemVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                copyrightCard
                creditsCard
                buildCard
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Hero

    private var hero: some View {
        HStack(spacing: 16) {
            appIcon
                .frame(width: 76, height: 76)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Enclave")
                        .font(.largeTitle.weight(.bold))
                    Text("v\(appVersion)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text("Posture-aware environment trust & automation for macOS.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("Copyright © 2026 Markus Haug")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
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
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(.green)
            }
        }
    }

    // MARK: - Copyright & License

    private var copyrightCard: some View {
        card(title: "Copyright & License") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Copyright © 2026 Markus Haug. All rights reserved under the terms of the GNU General Public License v2.0.")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)

                Text("Enclave is free and open-source software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 2 of the License, or (at your option) any later version. Distributed without any warranty.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Link(destination: URL(string: "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html")!) {
                    Label("GNU General Public License v2.0", systemImage: "doc.text")
                        .font(.caption)
                }
                .buttonStyle(.link)
                .padding(.top, 2)
            }
        }
    }

    // MARK: - Credits & Lineage

    private var creditsCard: some View {
        card(title: "Credits & Open-Source Acknowledgments") {
            VStack(alignment: .leading, spacing: 10) {
                creditRow(
                    role: "Enclave Author & Maintainer",
                    detail: "Markus Haug — two-state trust zones, recursive boolean rule logic, YAML Configuration-as-Code with live editor, Places geofencing, live security watchdogs (camera, microphone, persistence, remote SSH, proxy/VPN, ARP), inline shell & notification actions, and native macOS UI."
                )

                Divider()

                creditRow(
                    role: "Upstream ControlPlane Project",
                    detail: "Forked from the modern Swift rewrite of ControlPlane by Dustin Rue, originally created as MarcoPolo / ControlPlane by David Symonds, together with all open-source ControlPlane contributors."
                )

                HStack(spacing: 16) {
                    Link(destination: URL(string: "https://github.com/markushaug/enclave")!) {
                        Label("Enclave on GitHub", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.link)

                    Link(destination: URL(string: "https://github.com/dustinrue/ControlPlane")!) {
                        Label("Upstream ControlPlane", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.link)
                }
                .font(.caption)

                Divider()

                creditRow(
                    role: "Third-Party Libraries",
                    detail: "GRDB.swift by Gwendal Roué (MIT License) · swift-argument-parser by Apple Inc. (Apache License 2.0)."
                )
            }
        }
    }

    // MARK: - Build info

    private var buildCard: some View {
        card(title: "Build Information") {
            row("Version", value: "\(appVersion) (\(buildNumber))")
            Divider()
            row("System", value: systemVersion)
            Divider()
            row("Bundle ID", value: Bundle.main.bundleIdentifier ?? "com.mhds.enclave.app")
        }
    }

    // MARK: - Helpers

    private func creditRow(role: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(role)
                .font(.callout.weight(.semibold))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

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
