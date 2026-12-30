import AppKit
import CoreGraphics
import SwiftUI

struct LivePreviewView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Text("Preview")
                        .foregroundStyle(.secondary)
                    if let preset = vm.presets.first(where: { $0.id == vm.previewPresetId }) {
                        Text(preset.label)
                            .fontWeight(.semibold)
                    }
                    if vm.isLiveActive {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                        Text("Ao vivo (CDP)")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 12))

                Spacer()

                HStack(spacing: 4) {
                    ForEach(vm.appPresets, id: \.id) { preset in
                        let active = vm.previewPresetId == preset.id
                        Button {
                            vm.selectPreviewPreset(preset.id)
                        } label: {
                            HStack(spacing: 4) {
                                Text(preset.mobile ? (preset.id == "mobile-app-large" ? "Mobile+" : "Mobile") : "Desktop")
                                Text("\(preset.width)×\(preset.height)")
                                    .foregroundStyle(.tertiary)
                                    .monospacedDigit()
                            }
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(active ? Color.accentColor.opacity(0.16) : Color.clear)
                            .foregroundStyle(active ? Color.accentColor : Color.secondary)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.isBusy)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(nsColor: .black).opacity(0.88))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                    )

                if let image = vm.previewImage {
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
                    .padding(14)
                } else if vm.isOpeningLive {
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Conectando ao Chromium via CDP…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("Cole uma URL na barra superior e pressione Enter para abrir o preview ao vivo.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text("Ou clique direto em Capturar para rodar o lote em paralelo sem abrir o preview.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(24)
                }
            }
            .padding(.horizontal, 16)
        }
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
            y: (bounds.height - h) / 2,
            width: w,
            height: h
        )
    }

    private func toCssPoint(_ event: NSEvent) -> (Double, Double)? {
        let local = convert(event.locationInWindow, from: nil)
        let rect = imageRect()
        guard rect.contains(local), rect.width > 0, rect.height > 0 else { return nil }
        let nx = (local.x - rect.minX) / rect.width
        // Em AppKit a origem é inferior-esquerda; em CDP é superior-esquerda.
        let ny = 1.0 - ((local.y - rect.minY) / rect.height)
        return (Double(nx * cssSize.width), Double(ny * cssSize.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext, let img = currentImage else { return }
        let rect = imageRect()
        ctx.saveGState()
        let path = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.addPath(path)
        ctx.clip()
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
