import AppKit
import SwiftUI

struct RegionSelectionOverlayView: View {
    let contentRect: CGRect
    let logicalSize: CGSize
    let scaleFactor: CGFloat
    @Binding var selection: CGRect?
    let isCapturing: Bool
    var bottomSafeInset: CGFloat = 0
    let onCapture: () -> Void
    let onCopy: () -> Void
    let onCancel: () -> Void

    private enum DragMode {
        case create(start: CGPoint)
        case move(startNorm: CGRect, startPoint: CGPoint)
        case resize(handle: ResizeHandle, startNorm: CGRect, startPoint: CGPoint)
    }

    private enum ResizeHandle {
        case topLeft
        case top
        case topRight
        case right
        case bottomRight
        case bottom
        case bottomLeft
        case left
    }

    @State private var dragMode: DragMode?
    @State private var isInteracting: Bool = false

    private let minVisualDrag: CGFloat = 8
    private let minBoxSide: CGFloat = 16
    private let handleHitSize: CGFloat = 20

    private var activeBoxInParent: CGRect? {
        guard let norm = selection, contentRect.width > 1, contentRect.height > 1 else {
            return nil
        }
        return CGRect(
            x: contentRect.minX + norm.minX * contentRect.width,
            y: contentRect.minY + norm.minY * contentRect.height,
            width: norm.width * contentRect.width,
            height: norm.height * contentRect.height
        )
    }

    private var pixelDimensions: (width: Int, height: Int)? {
        guard let norm = selection else { return nil }
        let safeScale = max(1.0, scaleFactor)
        let w = max(1, Int((norm.width * logicalSize.width * safeScale).rounded()))
        let h = max(1, Int((norm.height * logicalSize.height * safeScale).rounded()))
        return (w, h)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // Atalhos de teclado durante a seleção
                Button("") { onCancel() }
                    .keyboardShortcut(.escape, modifiers: [])
                    .opacity(0)
                    .frame(width: 0, height: 0)

                if selection != nil {
                    Button("") { onCapture() }
                        .keyboardShortcut(.return, modifiers: [])
                        .opacity(0)
                        .frame(width: 0, height: 0)
                }

                // Fundo translúcido com recorte da região selecionada
                selectionScrim(containerSize: geo.size)
                    .allowsHitTesting(false)

                // Superfície nativa AppKit para criar, mover ou redimensionar a seleção
                RegionInteractionSurface(
                    onDragChanged: { localPoint in
                        handleDragChanged(localPoint)
                    },
                    onDragEnded: { localPoint in
                        handleDragEnded(localPoint)
                    },
                    cursorForPoint: { localPoint in
                        cursor(forLocalPoint: localPoint)
                    }
                )
                .frame(width: contentRect.width, height: contentRect.height)
                .position(x: contentRect.midX, y: contentRect.midY)

                // Barra de instrução quando ainda não há seleção desenhada
                if selection == nil && !isInteracting {
                    instructionPill
                        .position(
                            x: contentRect.midX,
                            y: min(geo.size.height - 28, max(28, contentRect.minY + 30))
                        )
                }

                // Borda, guias, alças e controles da seleção
                if let box = activeBoxInParent {
                    selectionChrome(box: box, containerSize: geo.size)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    @ViewBuilder
    private func selectionScrim(containerSize: CGSize) -> some View {
        if let box = activeBoxInParent {
            Path { path in
                path.addRect(CGRect(origin: .zero, size: containerSize))
                path.addRect(box)
            }
            .fill(Color.black.opacity(0.38), style: FillStyle(eoFill: true))
        } else {
            Path { path in
                path.addRect(contentRect)
            }
            .fill(Color.black.opacity(0.16))
        }
    }

    private var instructionPill: some View {
        HStack(spacing: 8) {
            Image(systemName: "crop")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.uishotAccent)

            Text("Arraste para selecionar a área · Esc para cancelar")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.primary)

            Button {
                onCancel()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Color.secondary)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Cancelar seleção (Esc)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(height: 32)
        .modifier(RegionGlassCapsuleModifier())
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
    }

    @ViewBuilder
    private func selectionChrome(box: CGRect, containerSize: CGSize) -> some View {
        // Borda principal tracejada estilo macOS (contorno escuro sutil + tracejado branco nítido)
        Rectangle()
            .strokeBorder(Color.black.opacity(0.45), lineWidth: 2.0)
            .frame(width: box.width, height: box.height)
            .position(x: box.midX, y: box.midY)
            .allowsHitTesting(false)

        Rectangle()
            .strokeBorder(
                Color.white.opacity(0.95),
                style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])
            )
            .frame(width: box.width, height: box.height)
            .position(x: box.midX, y: box.midY)
            .allowsHitTesting(false)

        // Guias de terços durante o arraste
        if isInteracting && box.width >= 60 && box.height >= 60 {
            Path { path in
                let x1 = box.minX + box.width / 3
                let x2 = box.minX + (box.width * 2) / 3
                let y1 = box.minY + box.height / 3
                let y2 = box.minY + (box.height * 2) / 3
                path.move(to: CGPoint(x: x1, y: box.minY))
                path.addLine(to: CGPoint(x: x1, y: box.maxY))
                path.move(to: CGPoint(x: x2, y: box.minY))
                path.addLine(to: CGPoint(x: x2, y: box.maxY))
                path.move(to: CGPoint(x: box.minX, y: y1))
                path.addLine(to: CGPoint(x: box.maxX, y: y1))
                path.move(to: CGPoint(x: box.minX, y: y2))
                path.addLine(to: CGPoint(x: box.maxX, y: y2))
            }
            .stroke(Color.white.opacity(0.32), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            .allowsHitTesting(false)
        }

        // Alças visuais nos 8 pontos (4 cantos + 4 bordas, estilo ⌘⇧5 do macOS)
        let handles: [CGPoint] = [
            CGPoint(x: box.minX, y: box.minY),
            CGPoint(x: box.midX, y: box.minY),
            CGPoint(x: box.maxX, y: box.minY),
            CGPoint(x: box.maxX, y: box.midY),
            CGPoint(x: box.maxX, y: box.maxY),
            CGPoint(x: box.midX, y: box.maxY),
            CGPoint(x: box.minX, y: box.maxY),
            CGPoint(x: box.minX, y: box.midY),
        ]
        ForEach(Array(handles.enumerated()), id: \.offset) { _, pt in
            Circle()
                .fill(Color.white)
                .frame(width: 8, height: 8)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1.0))
                .shadow(color: .black.opacity(0.32), radius: 2, y: 1)
                .position(pt)
                .allowsHitTesting(false)
        }

        // Badge de dimensões no canto superior esquerdo
        if let dims = pixelDimensions {
            let badgeW: CGFloat = 86
            let preferredY = box.minY - 16
            let badgeY = preferredY >= 16 ? preferredY : min(containerSize.height - 16, box.minY + 18)
            let badgeX = min(
                max(badgeW / 2 + 8, box.minX + badgeW / 2),
                max(badgeW / 2 + 8, containerSize.width - badgeW / 2 - 8)
            )
            Text("\(dims.width)×\(dims.height)")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .modifier(RegionGlassCapsuleModifier())
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                .position(x: badgeX, y: badgeY)
                .allowsHitTesting(false)
        }

        // Barra rápida (Cancelar + Copiar + Capturar) na quina inferior direita da seleção
        if !isInteracting || isCapturing {
            let barWidth: CGFloat = 206
            let barHeight: CGFloat = 30
            let safeBottom = containerSize.height - max(6, bottomSafeInset)
            let fitsOutsideBottom = (box.maxY + 10 + barHeight) <= safeBottom
            let centerY = fitsOutsideBottom
                ? (box.maxY + 10 + barHeight / 2)
                : max(barHeight / 2 + 8, min(safeBottom - barHeight / 2, box.maxY - 10 - barHeight / 2))
            let rightEdge = fitsOutsideBottom ? box.maxX : (box.maxX - 10)
            let centerX = min(
                max(barWidth / 2 + 8, rightEdge - barWidth / 2),
                max(barWidth / 2 + 8, containerSize.width - barWidth / 2 - 8)
            )

            quickCaptureBar
                .position(x: centerX, y: centerY)
                .transition(.scale(scale: 0.90).combined(with: .opacity))
        }
    }

    private var quickCaptureBar: some View {
        HStack(spacing: 6) {
            Button {
                onCancel()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.primary)
                    .frame(width: 28, height: 28)
                    .modifier(RegionGlassCircleModifier())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(isCapturing)
            .help("Cancelar seleção (Esc)")

            Button {
                onCopy()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("Copiar")
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .modifier(RegionGlassCapsuleModifier())
                .shadow(color: .black.opacity(0.22), radius: 6, y: 2)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isCapturing)
            .help("Capturar e copiar área para a área de transferência")

            Button {
                onCapture()
            } label: {
                HStack(spacing: 5) {
                    if isCapturing {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    Text(isCapturing ? "Salvando" : "Capturar")
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(Capsule(style: .continuous).fill(Color.uishotBrand))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.26), radius: 6, y: 2)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isCapturing)
            .help("Capturar área selecionada e salvar na sessão (Return)")
        }
    }

    // MARK: - Lógica de Arraste (Criar, Mover e Redimensionar)

    private func handleDragChanged(_ localPoint: CGPoint) {
        let clampedLocal = clampLocal(localPoint)
        guard contentRect.width > 1, contentRect.height > 1 else { return }

        if dragMode == nil {
            isInteracting = true
            if let existing = selection {
                let boxLocal = CGRect(
                    x: existing.minX * contentRect.width,
                    y: existing.minY * contentRect.height,
                    width: existing.width * contentRect.width,
                    height: existing.height * contentRect.height
                )
                if let handle = hitTestHandle(point: localPoint, box: boxLocal) {
                    dragMode = .resize(handle: handle, startNorm: existing, startPoint: clampedLocal)
                } else if boxLocal.contains(localPoint) {
                    dragMode = .move(startNorm: existing, startPoint: clampedLocal)
                } else {
                    dragMode = .create(start: clampedLocal)
                }
            } else {
                dragMode = .create(start: clampedLocal)
            }
        }

        guard let mode = dragMode else { return }
        switch mode {
        case .create(let start):
            let rect = CGRect(
                x: min(start.x, clampedLocal.x),
                y: min(start.y, clampedLocal.y),
                width: abs(clampedLocal.x - start.x),
                height: abs(clampedLocal.y - start.y)
            )
            if rect.width >= minVisualDrag || rect.height >= minVisualDrag {
                selection = normalizedRect(fromLocal: rect)
            }

        case .move(let startNorm, let startPoint):
            let dx = (clampedLocal.x - startPoint.x) / contentRect.width
            let dy = (clampedLocal.y - startPoint.y) / contentRect.height
            let newX = min(max(0, startNorm.minX + dx), 1.0 - startNorm.width)
            let newY = min(max(0, startNorm.minY + dy), 1.0 - startNorm.height)
            selection = CGRect(x: newX, y: newY, width: startNorm.width, height: startNorm.height)

        case .resize(let handle, let startNorm, let startPoint):
            let dx = (clampedLocal.x - startPoint.x) / contentRect.width
            let dy = (clampedLocal.y - startPoint.y) / contentRect.height
            let minNormW = min(1.0, minBoxSide / contentRect.width)
            let minNormH = min(1.0, minBoxSide / contentRect.height)

            var minX = startNorm.minX
            var maxX = startNorm.maxX
            var minY = startNorm.minY
            var maxY = startNorm.maxY

            switch handle {
            case .topLeft:
                minX = min(max(0, startNorm.minX + dx), maxX - minNormW)
                minY = min(max(0, startNorm.minY + dy), maxY - minNormH)
            case .top:
                minY = min(max(0, startNorm.minY + dy), maxY - minNormH)
            case .topRight:
                maxX = max(min(1.0, startNorm.maxX + dx), minX + minNormW)
                minY = min(max(0, startNorm.minY + dy), maxY - minNormH)
            case .right:
                maxX = max(min(1.0, startNorm.maxX + dx), minX + minNormW)
            case .bottomRight:
                maxX = max(min(1.0, startNorm.maxX + dx), minX + minNormW)
                maxY = max(min(1.0, startNorm.maxY + dy), minY + minNormH)
            case .bottom:
                maxY = max(min(1.0, startNorm.maxY + dy), minY + minNormH)
            case .bottomLeft:
                minX = min(max(0, startNorm.minX + dx), maxX - minNormW)
                maxY = max(min(1.0, startNorm.maxY + dy), minY + minNormH)
            case .left:
                minX = min(max(0, startNorm.minX + dx), maxX - minNormW)
            }
            selection = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }

    private func handleDragEnded(_ localPoint: CGPoint) {
        defer {
            dragMode = nil
            isInteracting = false
        }
        if case .create(let start) = dragMode {
            let clamped = clampLocal(localPoint)
            let w = abs(clamped.x - start.x)
            let h = abs(clamped.y - start.y)
            if w < minVisualDrag || h < minVisualDrag {
                selection = nil
                return
            }
            let rect = CGRect(
                x: min(start.x, clamped.x),
                y: min(start.y, clamped.y),
                width: max(minBoxSide, w),
                height: max(minBoxSide, h)
            )
            selection = normalizedRect(fromLocal: rect)
        }
    }

    private func hitTestHandle(point: CGPoint, box: CGRect) -> ResizeHandle? {
        let cornerHalf: CGFloat = 14
        let edgeTolerance: CGFloat = 10

        let corners: [(ResizeHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: box.minX, y: box.minY)),
            (.topRight, CGPoint(x: box.maxX, y: box.minY)),
            (.bottomLeft, CGPoint(x: box.minX, y: box.maxY)),
            (.bottomRight, CGPoint(x: box.maxX, y: box.maxY)),
        ]
        for (handle, pt) in corners {
            if abs(point.x - pt.x) <= cornerHalf && abs(point.y - pt.y) <= cornerHalf {
                return handle
            }
        }

        if abs(point.y - box.minY) <= edgeTolerance
            && point.x >= box.minX - edgeTolerance
            && point.x <= box.maxX + edgeTolerance {
            return .top
        }
        if abs(point.y - box.maxY) <= edgeTolerance
            && point.x >= box.minX - edgeTolerance
            && point.x <= box.maxX + edgeTolerance {
            return .bottom
        }
        if abs(point.x - box.minX) <= edgeTolerance
            && point.y >= box.minY - edgeTolerance
            && point.y <= box.maxY + edgeTolerance {
            return .left
        }
        if abs(point.x - box.maxX) <= edgeTolerance
            && point.y >= box.minY - edgeTolerance
            && point.y <= box.maxY + edgeTolerance {
            return .right
        }
        return nil
    }

    private func cursor(forLocalPoint localPoint: CGPoint) -> NSCursor {
        if case .move = dragMode {
            return .closedHand
        }
        guard let existing = selection, contentRect.width > 1, contentRect.height > 1 else {
            return .crosshair
        }
        let boxLocal = CGRect(
            x: existing.minX * contentRect.width,
            y: existing.minY * contentRect.height,
            width: existing.width * contentRect.width,
            height: existing.height * contentRect.height
        )
        if let handle = hitTestHandle(point: localPoint, box: boxLocal) {
            switch handle {
            case .left, .right:
                return .resizeLeftRight
            case .top, .bottom:
                return .resizeUpDown
            case .topLeft, .topRight, .bottomLeft, .bottomRight:
                return .crosshair
            }
        }
        if boxLocal.contains(localPoint) {
            return isInteracting ? .closedHand : .openHand
        }
        return .crosshair
    }

    private func clampLocal(_ pt: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(0, pt.x), contentRect.width),
            y: min(max(0, pt.y), contentRect.height)
        )
    }

    private func normalizedRect(fromLocal rect: CGRect) -> CGRect {
        let x = min(max(0, rect.minX / contentRect.width), 1.0)
        let y = min(max(0, rect.minY / contentRect.height), 1.0)
        let maxW = 1.0 - x
        let maxH = 1.0 - y
        let w = min(max(0, rect.width / contentRect.width), maxW)
        let h = min(max(0, rect.height / contentRect.height), maxH)
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

private struct RegionInteractionSurface: NSViewRepresentable {
    let onDragChanged: (CGPoint) -> Void
    let onDragEnded: (CGPoint) -> Void
    let cursorForPoint: (CGPoint) -> NSCursor

    func makeNSView(context: Context) -> InteractionNSView {
        let view = InteractionNSView()
        view.onDragChanged = onDragChanged
        view.onDragEnded = onDragEnded
        view.cursorForPoint = cursorForPoint
        return view
    }

    func updateNSView(_ nsView: InteractionNSView, context: Context) {
        nsView.onDragChanged = onDragChanged
        nsView.onDragEnded = onDragEnded
        nsView.cursorForPoint = cursorForPoint
    }

    final class InteractionNSView: NSView {
        var onDragChanged: ((CGPoint) -> Void)?
        var onDragEnded: ((CGPoint) -> Void)?
        var cursorForPoint: ((CGPoint) -> NSCursor)?
        private var trackingArea: NSTrackingArea?

        override var isFlipped: Bool { true }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            NSColor(white: 0, alpha: 0.001).setFill()
            dirtyRect.fill()
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingArea {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
        }

        private func updateCursor(for event: NSEvent) {
            let pt = convert(event.locationInWindow, from: nil)
            (cursorForPoint?(pt) ?? .crosshair).set()
        }

        override func mouseEntered(with event: NSEvent) {
            updateCursor(for: event)
        }

        override func mouseMoved(with event: NSEvent) {
            updateCursor(for: event)
        }

        override func mouseExited(with event: NSEvent) {
            NSCursor.arrow.set()
        }

        override func mouseDown(with event: NSEvent) {
            let pt = convert(event.locationInWindow, from: nil)
            onDragChanged?(pt)
            updateCursor(for: event)
        }

        override func mouseDragged(with event: NSEvent) {
            let pt = convert(event.locationInWindow, from: nil)
            onDragChanged?(pt)
            updateCursor(for: event)
        }

        override func mouseUp(with event: NSEvent) {
            let pt = convert(event.locationInWindow, from: nil)
            onDragEnded?(pt)
            updateCursor(for: event)
        }
    }
}

private struct RegionGlassCapsuleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                )
        }
    }
}

private struct RegionGlassCircleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                )
        }
    }
}

// MARK: - Overlay de Seleção de Área em Tela Inteira (estilo ⌘⇧5 do macOS)

private final class DesktopRegionOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

@MainActor
final class DesktopRegionOverlayController {
    private var panel: DesktopRegionOverlayPanel?
    private var hostingView: NSHostingView<DesktopFullscreenRegionOverlayView>?

    private func resolveScreen(for displayID: CGDirectDisplayID?) -> NSScreen {
        if let displayID {
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            if let match = NSScreen.screens.first(where: { ($0.deviceDescription[key] as? CGDirectDisplayID) == displayID }) {
                return match
            }
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    func show(vm: StudioViewModel, displayID: CGDirectDisplayID?) {
        let screen = resolveScreen(for: displayID)

        if let panel, let hostingView {
            hostingView.rootView = DesktopFullscreenRegionOverlayView(vm: vm)
            panel.setFrame(screen.frame, display: true)
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            return
        }

        let host = NSHostingView(rootView: DesktopFullscreenRegionOverlayView(vm: vm))
        host.frame = CGRect(origin: .zero, size: screen.frame.size)
        host.autoresizingMask = [.width, .height]

        let newPanel = DesktopRegionOverlayPanel(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        newPanel.level = .statusBar
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        newPanel.isOpaque = false
        newPanel.backgroundColor = NSColor.black.withAlphaComponent(0.001)
        newPanel.ignoresMouseEvents = false
        newPanel.acceptsMouseMovedEvents = true
        newPanel.hasShadow = false
        newPanel.hidesOnDeactivate = false
        newPanel.sharingType = .none
        newPanel.contentView = host
        newPanel.setFrame(screen.frame, display: true)

        self.panel = newPanel
        self.hostingView = host
        NSApp.activate(ignoringOtherApps: true)
        newPanel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        if let panel {
            panel.orderOut(nil)
            panel.close()
        }
        panel = nil
        hostingView = nil
    }
}

private struct DesktopFullscreenRegionOverlayView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        GeometryReader { geo in
            RegionSelectionOverlayView(
                contentRect: CGRect(origin: .zero, size: geo.size),
                logicalSize: geo.size,
                scaleFactor: CGFloat(max(1, vm.desktopScale)),
                selection: $vm.regionSelectionRect,
                isCapturing: vm.isBusy || vm.isCountdownActive,
                bottomSafeInset: 108,
                onCapture: { vm.captureSelectedRegion(copyToClipboard: false) },
                onCopy: { vm.captureSelectedRegion(copyToClipboard: true) },
                onCancel: { vm.clearRegionSelection() }
            )
            .opacity(vm.isCountdownActive ? 0.25 : 1.0)
        }
        .ignoresSafeArea()
        .background(Color.clear)
    }
}
