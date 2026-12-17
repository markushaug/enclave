import AppKit
import SwiftUI

/// Non-activating top-right macOS notification banner HUD.
///
/// Ensures Enclave's security & posture alerts appear visibly in the top-right
/// corner of the active display even when macOS Focus / Do Not Disturb suppresses
/// standard Notification Center banners, without stealing keyboard focus.
@MainActor
final class EnclaveBannerHUD {

    static let shared = EnclaveBannerHUD()

    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    func show(title: String, subtitle: String? = nil, body: String? = nil, playSound: Bool = true) {
        dismissTask?.cancel()

        if playSound {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }

        let bannerView = HUDBannerCard(
            title: title,
            subtitle: subtitle,
            bodyText: body,
            onClose: { [weak self] in self?.dismiss() }
        )

        let width: CGFloat = 356
        let hosting = NSHostingView(rootView: bannerView)
        let fittingHeight = max(68, min(140, hosting.fittingSize.height))
        let size = NSSize(width: width, height: fittingHeight)

        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: visible.maxX - size.width - 16,
            y: visible.maxY - size.height - 14
        )
        let targetFrame = NSRect(origin: origin, size: size)

        let activePanel: NSPanel
        if let existing = panel {
            activePanel = existing
            activePanel.contentView = hosting
            activePanel.setFrame(targetFrame, display: true)
        } else {
            let p = NSPanel(
                contentRect: targetFrame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.hidesOnDeactivate = false
            p.ignoresMouseEvents = false
            p.contentView = hosting
            self.panel = p
            activePanel = p
        }

        activePanel.alphaValue = 0.0
        activePanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            activePanel.animator().alphaValue = 1.0
        }

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        guard let activePanel = panel else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            activePanel.animator().alphaValue = 0.0
        }, completionHandler: { [weak activePanel] in
            activePanel?.orderOut(nil)
        })
    }
}

private struct HUDBannerCard: View {
    let title: String
    let subtitle: String?
    let bodyText: String?
    let onClose: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            appIcon
                .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let bodyText, !bodyText.isEmpty {
                    Text(bodyText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 4)

            if hovering {
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 356, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 0.8)
        )
        .onHover { hovering = $0 }
        .onTapGesture { onClose() }
    }

    private var appIcon: some View {
        Group {
            if let img = NSApp.applicationIconImage {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.green)
            }
        }
    }
}
