import AppKit
import SwiftUI

/// Superfície transparente sobre a miniatura que:
/// - inicia um arraste nativo de arquivos (um ou vários, via `NSURL` como `NSPasteboardWriting`),
///   o mesmo formato `public.file-url` que `.draggable(URL)` usa na galeria;
/// - trata clique simples;
/// - converte o swipe horizontal de dois dedos no trackpad em deslocamento do cartão.
struct QuickAccessDragSurface: NSViewRepresentable {
    let fileURLs: [URL]
    let previewURLs: [URL?]
    var onClick: () -> Void
    var onDragBegan: () -> Void
    var onDragEnded: (Bool) -> Void
    var onSwipeChanged: (CGFloat) -> Void
    var onSwipeEnded: (CGFloat) -> Void

    func makeNSView(context: Context) -> DragSurfaceView {
        DragSurfaceView()
    }

    func updateNSView(_ view: DragSurfaceView, context: Context) {
        view.fileURLs = fileURLs
        view.previewURLs = previewURLs
        view.onClick = onClick
        view.onDragBegan = onDragBegan
        view.onDragEnded = onDragEnded
        view.onSwipeChanged = onSwipeChanged
        view.onSwipeEnded = onSwipeEnded
    }
}

final class DragSurfaceView: NSView, NSDraggingSource {
    var fileURLs: [URL] = []
    var previewURLs: [URL?] = []
    var onClick: () -> Void = {}
    var onDragBegan: () -> Void = {}
    var onDragEnded: (Bool) -> Void = { _ in }
    var onSwipeChanged: (CGFloat) -> Void = { _ in }
    var onSwipeEnded: (CGFloat) -> Void = { _ in }

    private var mouseDownEvent: NSEvent?
    private var didStartDrag = false
    private var swipeTranslation: CGFloat = 0
    private var isHorizontalSwipe = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // MARK: - Mouse / arraste

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent, !didStartDrag, !fileURLs.isEmpty else { return }
        let dx = event.locationInWindow.x - down.locationInWindow.x
        let dy = event.locationInWindow.y - down.locationInWindow.y
        guard hypot(dx, dy) >= 4 else { return }
        didStartDrag = true
        beginDrag(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownEvent = nil }
        if !didStartDrag {
            onClick()
        }
    }

    private func beginDrag(with event: NSEvent) {
        let count = fileURLs.count
        var draggingItems: [NSDraggingItem] = []

        for (index, url) in fileURLs.enumerated() {
            let image = dragImage(at: index, fallbackFor: url)
            let size = fittedSize(for: image, maxSide: 132)
            // A captura mais recente fica por cima; só as 3 primeiras camadas têm deslocamento visível.
            let layer = CGFloat(min(count - 1 - index, 3))
            let frame = NSRect(
                x: bounds.midX - size.width / 2 + layer * 7,
                y: bounds.midY - size.height / 2 - layer * 7,
                width: size.width,
                height: size.height
            )
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            item.setDraggingFrame(frame, contents: image)
            draggingItems.append(item)
        }

        onDragBegan()
        let session = beginDraggingSession(with: draggingItems, event: event, source: self)
        session.draggingFormation = .pile
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    private func dragImage(at index: Int, fallbackFor url: URL) -> NSImage {
        if index < previewURLs.count,
           let previewURL = previewURLs[index],
           let image = NSImage(contentsOf: previewURL) {
            return image
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    private func fittedSize(for image: NSImage, maxSide: CGFloat) -> NSSize {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return NSSize(width: maxSide, height: maxSide) }
        let scale = min(maxSide / size.width, maxSide / size.height, 1)
        return NSSize(width: size.width * scale, height: size.height * scale)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let success = !operation.isEmpty
        mouseDownEvent = nil
        didStartDrag = false
        onDragEnded(success)
    }

    // MARK: - Swipe com dois dedos

    override func scrollWheel(with event: NSEvent) {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return }

        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            swipeTranslation = 0
            isHorizontalSwipe = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        }

        if event.phase.contains(.changed) || event.phase.contains(.began) {
            guard isHorizontalSwipe else { return }
            // `scrollingDeltaX` segue o "scroll natural"; aqui queremos o sentido físico dos dedos.
            let fingerDX = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
            swipeTranslation += fingerDX
            onSwipeChanged(swipeTranslation)
        }

        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            if isHorizontalSwipe, swipeTranslation != 0 {
                onSwipeEnded(swipeTranslation)
            }
            swipeTranslation = 0
            isHorizontalSwipe = false
        }
    }
}
