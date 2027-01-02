import SwiftUI

enum CropAspectPreset: String, CaseIterable, Identifiable {
    case free = "Livre"
    case r16x9 = "16:9"
    case r1x1 = "1:1"
    case r4x5 = "4:5"
    case r9x16 = "9:16"

    var id: String { rawValue }

    var ratio: Double? {
        switch self {
        case .free: return nil
        case .r16x9: return 16.0 / 9.0
        case .r1x1: return 1.0
        case .r4x5: return 4.0 / 5.0
        case .r9x16: return 9.0 / 16.0
        }
    }
}

struct ViewerCropOverlay: View {
    let frameRect: CGRect
    let cssSize: CGSize
    @Binding var crop: NormalizedCropRect
    let onDragBegin: () -> Void

    @State private var dragStartCrop: NormalizedCropRect? = nil

    private var clamped: NormalizedCropRect { crop.clamped }

    var body: some View {
        let bx = frameRect.minX + clamped.x * frameRect.width
        let by = frameRect.minY + clamped.y * frameRect.height
        let bw = max(20, clamped.width * frameRect.width)
        let bh = max(20, clamped.height * frameRect.height)

        ZStack(alignment: .topLeading) {
            // Máscara escura fora da área selecionada
            Path { path in
                path.addRect(frameRect)
                path.addRect(CGRect(x: bx, y: by, width: bw, height: bh))
            }
            .fill(Color.black.opacity(0.62), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            // Interior arrastável para reposicionar o recorte + grade regra dos terços
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: bw / 3, y: 0))
                    p.addLine(to: CGPoint(x: bw / 3, y: bh))
                    p.move(to: CGPoint(x: bw * 2 / 3, y: 0))
                    p.addLine(to: CGPoint(x: bw * 2 / 3, y: bh))
                    p.move(to: CGPoint(x: 0, y: bh / 3))
                    p.addLine(to: CGPoint(x: bw, y: bh / 3))
                    p.move(to: CGPoint(x: 0, y: bh * 2 / 3))
                    p.addLine(to: CGPoint(x: bw, y: bh * 2 / 3))
                }
                .stroke(Color.white.opacity(0.28), lineWidth: 0.75)
                .allowsHitTesting(false)

                Rectangle()
                    .strokeBorder(Color.uishotBrand, lineWidth: 2)
                    .allowsHitTesting(false)
            }
            .frame(width: bw, height: bh)
            .contentShape(Rectangle())
            .position(x: bx + bw / 2, y: by + bh / 2)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if dragStartCrop == nil {
                            onDragBegin()
                            dragStartCrop = clamped
                        }
                        guard let start = dragStartCrop else { return }
                        let dx = Double(value.translation.width / max(1, frameRect.width))
                        let dy = Double(value.translation.height / max(1, frameRect.height))
                        crop = NormalizedCropRect(
                            x: max(0, min(1 - start.width, start.x + dx)),
                            y: max(0, min(1 - start.height, start.y + dy)),
                            width: start.width,
                            height: start.height
                        )
                    }
                    .onEnded { _ in
                        dragStartCrop = nil
                    }
            )

            // 4 alças de canto
            cornerHandle(x: bx, y: by, left: true, top: true)
            cornerHandle(x: bx + bw, y: by, left: false, top: true)
            cornerHandle(x: bx, y: by + bh, left: true, top: false)
            cornerHandle(x: bx + bw, y: by + bh, left: false, top: false)

            // 4 alças de borda
            edgeHandle(x: bx + bw / 2, y: by, isHorizontal: true, edge: .top)
            edgeHandle(x: bx + bw / 2, y: by + bh, isHorizontal: true, edge: .bottom)
            edgeHandle(x: bx, y: by + bh / 2, isHorizontal: false, edge: .left)
            edgeHandle(x: bx + bw, y: by + bh / 2, isHorizontal: false, edge: .right)
        }
    }

    private enum Edge { case top, bottom, left, right }

    private func cornerHandle(x: CGFloat, y: CGFloat, left: Bool, top: Bool) -> some View {
        Circle()
            .fill(Color.white)
            .frame(width: 14, height: 14)
            .overlay(Circle().strokeBorder(Color.uishotBrand, lineWidth: 2.5))
            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
            .frame(width: 26, height: 26)
            .contentShape(Rectangle())
            .position(x: x, y: y)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if dragStartCrop == nil {
                            onDragBegin()
                            dragStartCrop = clamped
                        }
                        guard let start = dragStartCrop else { return }
                        let dx = Double(value.translation.width / max(1, frameRect.width))
                        let dy = Double(value.translation.height / max(1, frameRect.height))
                        let minSize = 0.2
                        var nx = start.x
                        var ny = start.y
                        var nw = start.width
                        var nh = start.height
                        if left {
                            let rightEdge = start.x + start.width
                            nx = max(0, min(rightEdge - minSize, start.x + dx))
                            nw = rightEdge - nx
                        } else {
                            nw = max(minSize, min(1 - start.x, start.width + dx))
                        }
                        if top {
                            let bottomEdge = start.y + start.height
                            ny = max(0, min(bottomEdge - minSize, start.y + dy))
                            nh = bottomEdge - ny
                        } else {
                            nh = max(minSize, min(1 - start.y, start.height + dy))
                        }
                        crop = NormalizedCropRect(x: nx, y: ny, width: nw, height: nh)
                    }
                    .onEnded { _ in
                        dragStartCrop = nil
                    }
            )
    }

    private func edgeHandle(x: CGFloat, y: CGFloat, isHorizontal: Bool, edge: Edge) -> some View {
        Capsule(style: .continuous)
            .fill(Color.white)
            .frame(width: isHorizontal ? 24 : 6, height: isHorizontal ? 6 : 24)
            .overlay(Capsule(style: .continuous).strokeBorder(Color.uishotBrand, lineWidth: 1.5))
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
            .position(x: x, y: y)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if dragStartCrop == nil {
                            onDragBegin()
                            dragStartCrop = clamped
                        }
                        guard let start = dragStartCrop else { return }
                        let dx = Double(value.translation.width / max(1, frameRect.width))
                        let dy = Double(value.translation.height / max(1, frameRect.height))
                        let minSize = 0.2
                        var nx = start.x
                        var ny = start.y
                        var nw = start.width
                        var nh = start.height
                        switch edge {
                        case .left:
                            let rightEdge = start.x + start.width
                            nx = max(0, min(rightEdge - minSize, start.x + dx))
                            nw = rightEdge - nx
                        case .right:
                            nw = max(minSize, min(1 - start.x, start.width + dx))
                        case .top:
                            let bottomEdge = start.y + start.height
                            ny = max(0, min(bottomEdge - minSize, start.y + dy))
                            nh = bottomEdge - ny
                        case .bottom:
                            nh = max(minSize, min(1 - start.y, start.height + dy))
                        }
                        crop = NormalizedCropRect(x: nx, y: ny, width: nw, height: nh)
                    }
                    .onEnded { _ in
                        dragStartCrop = nil
                    }
            )
    }
}

struct ViewerCropToolbar: View {
    let cssSize: CGSize
    @Binding var crop: NormalizedCropRect
    let onApplyPreset: (CropAspectPreset) -> Void
    let onReset: () -> Void
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(CropAspectPreset.allCases) { preset in
                Button(preset.rawValue) {
                    onApplyPreset(preset)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.90))
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.11)))
            }

            Divider()
                .frame(height: 14)

            if crop.isCropped {
                Button("Resetar") {
                    onReset()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 6)
            }

            Button("Concluir", action: onDone)
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(Capsule(style: .continuous).fill(Color.uishotBrand))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.78))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75))
        )
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }
}

struct ViewerZoomOverlay: View {
    let frameRect: CGRect
    @Binding var zoomScale: Double
    @Binding var focusX: Double
    @Binding var focusY: Double
    let onDragBegin: () -> Void

    @State private var didPushUndo = false

    var body: some View {
        let fx = frameRect.minX + max(0, min(1, focusX)) * frameRect.width
        let fy = frameRect.minY + max(0, min(1, focusY)) * frameRect.height

        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: frameRect.width, height: frameRect.height)
                .contentShape(Rectangle())
                .position(x: frameRect.midX, y: frameRect.midY)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !didPushUndo {
                                didPushUndo = true
                                onDragBegin()
                            }
                            if zoomScale < 1.05 {
                                zoomScale = 1.5
                            }
                            let nx = (value.location.x - frameRect.minX) / max(1, frameRect.width)
                            let ny = (value.location.y - frameRect.minY) / max(1, frameRect.height)
                            focusX = max(0, min(1, Double(nx)))
                            focusY = max(0, min(1, Double(ny)))
                        }
                        .onEnded { _ in
                            didPushUndo = false
                        }
                )

            // Mira indicando o ponto focal do zoom
            ZStack {
                Circle()
                    .strokeBorder(Color.uishotBrand, lineWidth: 2)
                    .frame(width: 28, height: 28)
                Circle()
                    .fill(Color.uishotBrand)
                    .frame(width: 6, height: 6)
            }
            .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
            .allowsHitTesting(false)
            .position(x: fx, y: fy)
        }
    }
}

struct ViewerZoomToolbar: View {
    @Binding var zoomScale: Double
    let onSelectPreset: (Double) -> Void
    let onCenter: () -> Void
    let onDone: () -> Void

    private let presets: [Double] = [1.0, 1.25, 1.5, 2.0, 2.5, 3.0]

    private func label(_ z: Double) -> String {
        if abs(z - 1.25) < 0.01 { return "1.25x" }
        if abs(z - 1.5) < 0.01 { return "1.5x" }
        if abs(z - 2.5) < 0.01 { return "2.5x" }
        return String(format: "%.0fx", z)
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(presets, id: \.self) { value in
                let isActive = abs(zoomScale - value) < 0.04
                Button {
                    onSelectPreset(value)
                } label: {
                    Text(label(value))
                        .font(.system(size: 10.5, weight: isActive ? .semibold : .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(isActive ? 1.0 : 0.78))
                        .padding(.horizontal, 7)
                        .frame(height: 24)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isActive ? Color.uishotBrand : Color.white.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)
            }

            Divider()
                .frame(height: 14)

            Button {
                onCenter()
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.84))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .help("Centralizar foco do zoom")

            Button("Concluir", action: onDone)
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(Capsule(style: .continuous).fill(Color.uishotBrand))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.78))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75))
        )
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }
}

struct ViewerCaptionToolbar: View {
    @Binding var captionText: String
    @Binding var captionPosition: SegmentCaptionPosition
    let segmentTitle: String
    let onClear: () -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "text.bubble.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.uishotBrand)
                Text("Legenda · \(segmentTitle)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))

                Spacer()

                HStack(spacing: 2) {
                    ForEach(SegmentCaptionPosition.allCases) { pos in
                        let isSelected = captionPosition == pos
                        Button {
                            captionPosition = pos
                        } label: {
                            Text(pos.label)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(.white.opacity(isSelected ? 1.0 : 0.65))
                                .padding(.horizontal, 7)
                                .frame(height: 20)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isSelected ? Color.uishotBrand : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
            }

            HStack(spacing: 6) {
                TextField("Digite a legenda deste trecho…", text: $captionText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.10)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
                    .onSubmit(onDone)

                if !captionText.isEmpty {
                    Button(action: onClear) {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .help("Limpar legenda")
                }

                Button("Concluir", action: onDone)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Capsule(style: .continuous).fill(Color.uishotBrand))
            }
        }
        .padding(11)
        .frame(maxWidth: 460)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.82))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75))
        )
        .shadow(color: .black.opacity(0.40), radius: 14, y: 5)
    }
}
