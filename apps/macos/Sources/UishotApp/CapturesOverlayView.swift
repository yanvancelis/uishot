import AppKit
import ImageIO
import SwiftUI

@MainActor
func shotCardTitle(for shot: StudioShot, vm: StudioViewModel) -> String {
    if let custom = shot.customName, !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return custom
    }
    switch shot.presetId {
    case "custom":
        return "Personalizado · \(String(shot.pixelWidth))×\(String(shot.pixelHeight))"
    case "window":
        return "Janela · \(String(shot.cssWidth))×\(String(shot.cssHeight))"
    default:
        return "\(vm.deviceLabel(for: shot.presetId)) · \(String(shot.cssWidth))"
    }
}

struct CapturesOverlayView: View {
    @Bindable var vm: StudioViewModel
    @State private var expandedShotId: UUID?
    @State private var lastCardTap: (id: UUID, date: Date)?

    private let columns = [
        GridItem(.adaptive(minimum: 220, maximum: 340), spacing: 28, alignment: .bottom)
    ]

    private var expandedShot: StudioShot? {
        guard let id = expandedShotId else { return nil }
        return vm.shots.first { $0.id == id }
    }

    var body: some View {
        ZStack {
            // Fundo fullscreen translúcido escurecido sobre todo o app
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.45))
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    if expandedShot != nil {
                        collapseExpanded()
                    } else {
                        closeOverlay()
                    }
                }

            VStack(spacing: 0) {
                headerView

                Divider()
                    .overlay(Color.white.opacity(0.12))

                // Prints apresentados diretamente sobre o overlay com scroll vertical
                // e estágio expandido inline ao clicar em um print.
                ZStack {
                    if vm.shots.isEmpty {
                        VStack(spacing: 10) {
                            ProgressView()
                            Text("Capturando páginas…")
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView(.vertical) {
                            LazyVGrid(columns: columns, alignment: .center, spacing: 32) {
                                ForEach(vm.shots) { shot in
                                    ShotPreviewCard(
                                        shot: shot,
                                        vm: vm,
                                        onSingleTap: {
                                            handleCardSingleTap(shot)
                                        },
                                        onDoubleTap: {
                                            handleCardDoubleTap(shot)
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal, 36)
                            .padding(.vertical, 28)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity(expandedShot == nil ? 1 : 0)
                        .allowsHitTesting(expandedShot == nil)
                    }

                    if let shot = expandedShot {
                        ExpandedShotStageView(
                            shot: shot,
                            vm: vm,
                            canNavigate: vm.shots.count > 1,
                            onPrevious: { navigateExpanded(delta: -1) },
                            onNext: { navigateExpanded(delta: 1) },
                            onSingleTapImage: {
                                if let tap = lastCardTap,
                                   tap.id == shot.id,
                                   Date().timeIntervalSince(tap.date) < 0.38 {
                                    lastCardTap = nil
                                    vm.quickLookURL = shot.fileURL
                                }
                            },
                            onDoubleTapImage: {
                                lastCardTap = nil
                                vm.quickLookURL = shot.fileURL
                            },
                            onDismiss: {
                                collapseExpanded()
                            }
                        )
                        .transition(.scale(scale: 0.93).combined(with: .opacity))
                        .zIndex(5)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .environment(\.colorScheme, .dark)
        }
        .onChange(of: vm.shots.count) { _, _ in
            if let id = expandedShotId, !vm.shots.contains(where: { $0.id == id }) {
                expandedShotId = nil
            }
        }
    }

    @ViewBuilder
    private var headerView: some View {
        if let shot = expandedShot {
            HStack(spacing: 10) {
                Button {
                    collapseExpanded()
                } label: {
                    Label("Todas", systemImage: "chevron.left")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Text(shotCardTitle(for: shot, vm: vm))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text("· \(shot.displayTheme) · \(shot.scale)x · \(shot.formattedSize)")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.68))
                    .monospacedDigit()
                    .lineLimit(1)

                Spacer(minLength: 12)

                Button {
                    vm.copyShotToClipboard(shot)
                } label: {
                    Label("Copiar", systemImage: "doc.on.doc")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button {
                    vm.saveSingleShot(shot)
                } label: {
                    Label("Salvar", systemImage: "arrow.down.to.line")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button {
                    vm.quickLookURL = shot.fileURL
                } label: {
                    Label("Quick Look", systemImage: "eye")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)

                Button {
                    closeOrCollapse()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
                .help("Voltar para a galeria (Esc)")
            }
            .padding(.horizontal, 24)
            .frame(height: 52)
        } else {
            HStack(spacing: 10) {
                Text("\(vm.shots.count) \(vm.shots.count == 1 ? "captura" : "capturas")")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                if !vm.sessionSubtitle.isEmpty {
                    Text("· \(vm.sessionSubtitle)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 12)

                Button {
                    vm.openOutputFolder()
                } label: {
                    Label("Mostrar no Finder", systemImage: "folder")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button {
                    vm.saveAllToFolder()
                } label: {
                    Label(
                        vm.savedAllFeedback ? "Salvas ✓" : "Salvar todas",
                        systemImage: vm.savedAllFeedback ? "checkmark" : "arrow.down.to.line"
                    )
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(vm.shots.isEmpty)

                Button {
                    closeOrCollapse()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
                .help("Fechar (Esc)")
            }
            .padding(.horizontal, 24)
            .frame(height: 52)
        }
    }

    private func handleCardSingleTap(_ shot: StudioShot) {
        lastCardTap = (shot.id, Date())
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            expandedShotId = shot.id
        }
    }

    private func handleCardDoubleTap(_ shot: StudioShot) {
        lastCardTap = nil
        vm.quickLookURL = shot.fileURL
    }

    private func navigateExpanded(delta: Int) {
        guard let currentId = expandedShotId,
              let idx = vm.shots.firstIndex(where: { $0.id == currentId }),
              vm.shots.count > 1 else { return }
        let count = vm.shots.count
        let nextIdx = (idx + delta + count) % count
        withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
            expandedShotId = vm.shots[nextIdx].id
        }
    }

    private func collapseExpanded() {
        withAnimation(.easeOut(duration: 0.18)) {
            expandedShotId = nil
        }
    }

    private func closeOrCollapse() {
        if expandedShotId != nil {
            collapseExpanded()
        } else {
            closeOverlay()
        }
    }

    private func closeOverlay() {
        withAnimation(.easeOut(duration: 0.16)) {
            vm.showLibraryOverlay = false
        }
    }
}

struct ExpandedShotStageView: View {
    let shot: StudioShot
    let vm: StudioViewModel
    let canNavigate: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onSingleTapImage: () -> Void
    let onDoubleTapImage: () -> Void
    let onDismiss: () -> Void

    @State private var loadedImage: (id: UUID, image: NSImage)?

    private var displayImage: NSImage? {
        if let loaded = loadedImage, loaded.id == shot.id {
            return loaded.image
        }
        return NSImage(contentsOfFile: shot.thumbnailPath)
    }

    var body: some View {
        ZStack {
            // Margens clicáveis para voltar ao grid sem fechar o overlay inteiro.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    onDismiss()
                }

            VStack(spacing: 12) {
                Group {
                    if let img = displayImage {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(0.45), radius: 28, y: 12)
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .onTapGesture(count: 2) {
                                onDoubleTapImage()
                            }
                            .onTapGesture(count: 1) {
                                onSingleTapImage()
                            }
                            .draggable(shot.fileURL)
                            .contextMenu {
                                Button("Quick Look") { vm.quickLookURL = shot.fileURL }
                                Button("Abrir na Pré-Visualização") { NSWorkspace.shared.open(shot.fileURL) }
                                Button("Copiar imagem") { vm.copyShotToClipboard(shot) }
                                Button("Salvar como…") { vm.saveSingleShot(shot) }
                                Button("Revelar no Finder") { vm.revealInFinder(shot) }
                                Divider()
                                Button("Remover da sessão", role: .destructive) { vm.removeShot(shot) }
                            }
                    } else {
                        ProgressView()
                            .controlSize(.large)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, canNavigate ? 56 : 44)
                .padding(.top, 24)

                Text("Clique duas vezes para abrir na visualização do sistema · Esc para voltar")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.bottom, 16)
            }

            if canNavigate {
                HStack {
                    Button(action: onPrevious) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .help("Anterior (←)")

                    Spacer()

                    Button(action: onNext) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .help("Próxima (→)")
                }
                .padding(.horizontal, 18)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: shot.id) {
            let shotId = shot.id
            let fileURL = shot.fileURL
            let cgImage = await Task.detached(priority: .userInitiated) {
                Self.loadPreviewCGImage(from: fileURL, maxPixelSize: 3600)
            }.value
            if !Task.isCancelled, let cgImage {
                let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                loadedImage = (shotId, nsImage)
            }
        }
    }

    private nonisolated static func loadPreviewCGImage(from url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return cgImage
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

private struct ShotPreviewCard: View {
    let shot: StudioShot
    let vm: StudioViewModel
    let onSingleTap: () -> Void
    let onDoubleTap: () -> Void
    @State private var isHovered = false

    private var aspectRatio: CGFloat {
        switch shot.presetId {
        case "mobile-app", "mobile-app-large", "ig-story":
            return 9.0 / 19.5
        case "tablet-app", "ig-portrait":
            return 3.0 / 4.0
        case "custom", "window":
            let r = CGFloat(shot.pixelWidth) / CGFloat(max(1, shot.pixelHeight))
            return min(21.0 / 9.0, max(9.0 / 19.5, r))
        default:
            return 16.0 / 10.0
        }
    }

    private var frameCornerRadius: CGFloat {
        switch shot.presetId {
        case "mobile-app", "mobile-app-large", "ig-story":
            return 16
        case "tablet-app", "ig-portrait":
            return 12
        case "custom", "window":
            return shot.pixelHeight > shot.pixelWidth ? 12 : 9
        default:
            return 9
        }
    }

    private var frameMaxWidth: CGFloat {
        switch shot.presetId {
        case "mobile-app", "mobile-app-large", "ig-story":
            return 112
        case "tablet-app", "ig-portrait":
            return 168
        case "custom", "window":
            let r = CGFloat(shot.pixelWidth) / CGFloat(max(1, shot.pixelHeight))
            if r < 0.72 { return 122 }
            if r <= 1.15 { return 184 }
            return 290
        default:
            return 290
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let nsImage = NSImage(contentsOfFile: shot.thumbnailPath) {
                        Image(nsImage: nsImage)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    } else {
                        Rectangle()
                            .fill(shot.theme == "dark" ? Color(white: 0.08) : Color.white)
                    }
                }
                .aspectRatio(aspectRatio, contentMode: .fit)
                .frame(maxWidth: frameMaxWidth)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: frameCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: frameCornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.32), radius: 18, y: 8)
                .onTapGesture(count: 2) {
                    onDoubleTap()
                }
                .onTapGesture(count: 1) {
                    onSingleTap()
                }

                if isHovered {
                    Button {
                        vm.saveSingleShot(shot)
                    } label: {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.black.opacity(0.65)))
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                    .help("Salvar captura")
                    .transition(.opacity)
                }
            }
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.14)) {
                    isHovered = hovering
                }
            }
            .draggable(shot.fileURL)
            .contextMenu {
                Button("Quick Look") { vm.quickLookURL = shot.fileURL }
                Button("Abrir na Pré-Visualização") { NSWorkspace.shared.open(shot.fileURL) }
                Button("Copiar imagem") { vm.copyShotToClipboard(shot) }
                Button("Salvar como…") { vm.saveSingleShot(shot) }
                Button("Revelar no Finder") { vm.revealInFinder(shot) }
                Divider()
                Button("Remover da sessão", role: .destructive) { vm.removeShot(shot) }
            }

            VStack(spacing: 2) {
                Text(shotCardTitle(for: shot, vm: vm))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                Text("\(shot.displayTheme) · \(shot.scale)x · \(shot.formattedSize)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.68))
                    .monospacedDigit()
            }
            .multilineTextAlignment(.center)
        }
    }
}
