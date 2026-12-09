import AppKit
import SwiftUI

/// A small capsule that appears for a moment near the bottom of the screen when a gesture runs,
/// so it's clear the gesture was recognized. It never takes focus or clicks.
@MainActor
final class GestureHUD {
    static let shared = GestureHUD()
    static let enabledKey = "showGestureHUD"

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    private var panel: NSPanel?
    private var host: NSHostingView<HUDView>?
    private var hideWork: DispatchWorkItem?

    func show(symbol: String, title: String) {
        guard Self.enabled else { return }
        let panel = self.panel ?? makePanel()
        host?.rootView = HUDView(symbol: symbol, title: title)
        let size = host?.fittingSize ?? NSSize(width: 200, height: 40)

        // The screen with the pointer, a little above the Dock
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            panel.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.minY + 70, width: size.width, height: size.height), display: true)
        }

        hideWork?.cancel()
        if !panel.isVisible || panel.alphaValue < 1 {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let panel = self?.panel else { return }
                NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; panel.animator().alphaValue = 0 },
                                                     completionHandler: { MainActor.assumeIsolated { if panel.alphaValue == 0 { panel.orderOut(nil) } } })
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: work)
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 40),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.isReleasedWhenClosed = false
        let h = NSHostingView(rootView: HUDView(symbol: "hand.raised", title: ""))
        p.contentView = h
        host = h
        panel = p
        return p
    }
}

struct HUDView: View {
    let symbol: String
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.tint)
            Text(title).font(.callout.weight(.medium)).lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        .padding(10)
        .environment(\.layoutDirection, Lang.direction)
        .tint(.appTint)
        .fixedSize()
    }
}
