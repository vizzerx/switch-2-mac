import AppKit
import SwiftUI

/// Shows a message over the game for a moment, without taking the focus.
@MainActor
final class ScreenBanner {
    enum Style {
        case plain, success
        /// Stays up long enough to act on.
        case warning

        var color: Color? {
            switch self {
            case .plain: nil
            case .success: .green
            case .warning: .orange
            }
        }

        var seconds: Double {
            switch self {
            case .plain: 1.5
            case .success: 2.5
            case .warning: 5
            }
        }
    }

    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?

    func show(_ title: String, detail: String?, style: Style = .plain) {
        let panel = panel ?? makePanel()
        self.panel = panel
        let host = NSHostingView(rootView: BannerView(title: title, detail: detail, color: style.color))
        panel.contentView = host
        let size = host.fittingSize
        let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        panel.setFrame(
            NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 40, width: size.width, height: size.height),
            display: true
        )
        // Through the animator, which also ends a fade that is still running
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().alphaValue = 1
        }
        // Works while another app is active, and leaves it active
        panel.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: [title, detail].compactMap(\.self).joined(separator: ", "),
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])

        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(style.seconds))
            guard !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                panel.animator().alphaValue = 0
            }
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }
}

private struct BannerView: View {
    let title: String
    let detail: String?
    let color: Color?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "gamecontroller.fill").font(.title2)
                .foregroundStyle(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: .capsule)
        .overlay {
            if let color {
                Capsule().strokeBorder(color, lineWidth: 2)
            } else {
                Capsule().strokeBorder(.quaternary)
            }
        }
        .fixedSize()
        .padding(4)
    }
}
