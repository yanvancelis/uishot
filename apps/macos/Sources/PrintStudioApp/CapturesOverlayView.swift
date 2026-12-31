import AppKit
import SwiftUI

struct CapturesOverlayView: View {
    @Bindable var vm: StudioViewModel

    private let columns = [
        GridItem(.adaptive(minimum: 220, maximum: 340), spacing: 28, alignment: .bottom)
    ]

    var body: some View {
        ZStack {
            // Fundo fullscreen translúcido escurecido sobre todo o app
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.45))
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    closeOverlay()
                }

            VStack(spacing: 0) {
                // Header fixo no topo do overlay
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
                        closeOverlay()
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

                Divider()
                    .overlay(Color.white.opacity(0.12))

                // Prints apresentados diretamente sobre o overlay com scroll vertical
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
                                ShotPreviewCard(shot: shot, vm: vm)
                            }
                        }
                        .padding(.horizontal, 36)
                        .padding(.vertical, 28)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .environment(\.colorScheme, .dark)
        }
    }

    private func closeOverlay() {
        withAnimation(.easeOut(duration: 0.16)) {
            vm.showCapturesOverlay = false
        }
    }
}

private struct ShotPreviewCard: View {
    let shot: StudioShot
    let vm: StudioViewModel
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

    private var cardTitle: String {
        switch shot.presetId {
        case "custom":
            return "Personalizado · \(String(shot.pixelWidth))×\(String(shot.pixelHeight))"
        case "window":
            return "Janela · \(String(shot.cssWidth))×\(String(shot.cssHeight))"
        default:
            return "\(vm.deviceLabel(for: shot.presetId)) · \(String(shot.cssWidth))"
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
                .onTapGesture {
                    vm.quickLookURL = shot.fileURL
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
                Button("Copiar imagem") { vm.copyShotToClipboard(shot) }
                Button("Salvar como…") { vm.saveSingleShot(shot) }
                Button("Revelar no Finder") { vm.revealInFinder(shot) }
                Divider()
                Button("Remover da sessão", role: .destructive) { vm.removeShot(shot) }
            }

            VStack(spacing: 2) {
                Text(cardTitle)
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
