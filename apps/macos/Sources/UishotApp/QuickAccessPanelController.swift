import AppKit
import QuickAccessKit
import SwiftUI

/// Painel que nunca vira janela principal/chave, então não tira o foco do app em uso.
private final class QuickAccessPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Contêiner que detecta o mouse sobre o painel mesmo com o app em segundo plano.
private final class HoverTrackingView: NSView {
    var onHoverChange: ((Bool) -> Void)?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onHoverChange?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChange?(false) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class QuickAccessPanelController {
    static let shared = QuickAccessPanelController()

    static let panelSize = CGSize(width: 268, height: 212)
    private static let screenMargin: CGFloat = 6

    private var panel: QuickAccessPanel?

    private init() {}

    func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        reposition(animated: false)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func reposition(animated: Bool) {
        guard let panel else { return }
        let screen = targetScreen()
        let origin = QuickAccessModel.shared.settings.corner.panelOrigin(
            in: screen.visibleFrame,
            size: Self.panelSize,
            margin: Self.screenMargin
        )
        let frame = NSRect(origin: origin, size: Self.panelSize)
        if animated && panel.isVisible {
            panel.setFrame(frame, display: true, animate: true)
        } else {
            panel.setFrame(frame, display: true)
        }
    }

    /// Usa a tela onde está o cursor (de onde o usuário acabou de capturar).
    private func targetScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }

    private func makePanel() -> QuickAccessPanel {
        let panel = QuickAccessPanel(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.sharingType = .none
        panel.animationBehavior = .none

        let container = HoverTrackingView(frame: NSRect(origin: .zero, size: Self.panelSize))
        container.onHoverChange = { hovering in
            MainActor.assumeIsolated {
                QuickAccessModel.shared.isHovering = hovering
            }
        }

        let host = FirstMouseHostingView(rootView: QuickAccessView(model: QuickAccessModel.shared))
        host.sizingOptions = []
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)

        panel.contentView = container
        return panel
    }
}
