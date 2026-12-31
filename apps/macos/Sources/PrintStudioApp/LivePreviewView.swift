import AppKit
import CoreGraphics
import SwiftUI

struct LivePreviewView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        ZStack {
            Color(nsColor: .underPageBackgroundColor)
                .ignoresSafeArea()

            if let image = vm.previewImage {
                VStack(spacing: 0) {
                    LiveCanvasView(
                        image: image,
                        cssSize: vm.previewCssSize,
                        onMouse: { type, x, y, btn, count in
                            vm.engine.liveMouse(eventType: type, x: x, y: y, button: btn, clickCount: count)
                        },
                        onWheel: { x, y, dx, dy in
                            vm.engine.liveWheel(x: x, y: y, dx: dx, dy: dy)
                        },
                        onKey: { type, text, key in
                            vm.engine.liveKey(eventType: type, text: text, key: key)
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: vm.previewTheme == "dark" ? .black : .white))
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 10,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 10,
                            style: .continuous
                        )
                    )
                    .overlay(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 10,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 10,
                            style: .continuous
                        )
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.14), radius: 14, y: 4)
                }
                .padding(.top, 24)
                .padding(.horizontal, 28)
            } else if vm.isOpeningLive {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.regular)
                    Text("Abrindo preview ao vivo…")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 0) {
                    DevicesIllustration()
                        .foregroundStyle(.secondary.opacity(0.75))
                        .padding(.bottom, 16)

                    Text("Capture qualquer página em alta qualidade")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(.bottom, 6)

                    HStack(spacing: 4) {
                        Text("Digite um endereço acima e pressione")
                            .foregroundStyle(.secondary)
                        Text("↩")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.primary.opacity(0.08))
                            )
                    }
                    .font(.system(size: 13))
                }
                .multilineTextAlignment(.center)
                .padding(32)
            }
        }
    }
}

private struct DevicesIllustration: View {
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(lineWidth: 2)
                .frame(width: 40, height: 28)
                .offset(x: -18, y: -12)

            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(Color(nsColor: .underPageBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(lineWidth: 2)
                )
                .frame(width: 18, height: 26)
                .offset(x: -6, y: -2)

            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(nsColor: .underPageBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(lineWidth: 2)
                )
                .frame(width: 12, height: 21)
                .offset(x: 4, y: 2)
        }
        .frame(width: 72, height: 50)
    }
}

private struct LiveCanvasView: NSViewRepresentable {
    let image: CGImage
    let cssSize: CGSize
    let onMouse: (String, Double, Double, String, UInt32) -> Void
    let onWheel: (Double, Double, Double, Double) -> Void
    let onKey: (String, String, String) -> Void

    func makeNSView(context: Context) -> LiveCanvasNSView {
        let view = LiveCanvasNSView()
        view.onMouse = onMouse
        view.onWheel = onWheel
        view.onKey = onKey
        return view
    }

    func updateNSView(_ nsView: LiveCanvasNSView, context: Context) {
        nsView.onMouse = onMouse
        nsView.onWheel = onWheel
        nsView.onKey = onKey
        nsView.cssSize = cssSize
        nsView.currentImage = image
    }
}

private final class LiveCanvasNSView: NSView {
    var currentImage: CGImage? {
        didSet { needsDisplay = true }
    }
    var cssSize: CGSize = CGSize(width: 1440, height: 900)
    var onMouse: ((String, Double, Double, String, UInt32) -> Void)?
    var onWheel: ((Double, Double, Double, Double) -> Void)?
    var onKey: ((String, String, String) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    private func imageRect() -> CGRect {
        guard cssSize.width > 0, cssSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return bounds
        }
        let scale = min(bounds.width / cssSize.width, bounds.height / cssSize.height)
        let w = cssSize.width * scale
        let h = cssSize.height * scale
        return CGRect(
            x: (bounds.width - w) / 2,
            y: bounds.height - h,
            width: w,
            height: h
        )
    }

    private func toCssPoint(_ event: NSEvent) -> (Double, Double)? {
        let local = convert(event.locationInWindow, from: nil)
        let rect = imageRect()
        guard rect.contains(local), rect.width > 0, rect.height > 0 else { return nil }
        let nx = (local.x - rect.minX) / rect.width
        let ny = 1.0 - ((local.y - rect.minY) / rect.height)
        return (Double(nx * cssSize.width), Double(ny * cssSize.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext, let img = currentImage else { return }
        let rect = imageRect()
        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.draw(img, in: rect)
        ctx.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let pt = toCssPoint(event) else { return }
        onMouse?("mousePressed", pt.0, pt.1, "left", UInt32(max(1, event.clickCount)))
    }

    override func mouseUp(with event: NSEvent) {
        guard let pt = toCssPoint(event) else { return }
        onMouse?("mouseReleased", pt.0, pt.1, "left", UInt32(max(1, event.clickCount)))
    }

    override func scrollWheel(with event: NSEvent) {
        guard let pt = toCssPoint(event) else { return }
        let dx = Double(-event.scrollingDeltaX) * (event.hasPreciseScrollingDeltas ? 1.0 : 12.0)
        let dy = Double(-event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 1.0 : 12.0)
        onWheel?(pt.0, pt.1, dx, dy)
    }

    override func keyDown(with event: NSEvent) {
        let chars = event.characters ?? ""
        let key = mapKey(event)
        onKey?("keyDown", chars, key)
    }

    override func keyUp(with event: NSEvent) {
        onKey?("keyUp", "", mapKey(event))
    }

    private func mapKey(_ event: NSEvent) -> String {
        switch event.keyCode {
        case 36: return "Enter"
        case 48: return "Tab"
        case 51: return "Backspace"
        case 53: return "Escape"
        case 123: return "ArrowLeft"
        case 124: return "ArrowRight"
        case 125: return "ArrowDown"
        case 126: return "ArrowUp"
        default: return event.charactersIgnoringModifiers ?? ""
        }
    }
}
