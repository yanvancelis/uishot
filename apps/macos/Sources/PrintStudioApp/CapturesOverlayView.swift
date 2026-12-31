import AppKit
import SwiftUI

struct CapturesOverlayView: View {
    @Bindable var vm: StudioViewModel

    private let columns = [
        GridItem(.adaptive(minimum: 220, maximum: 340), spacing: 24, alignment: .bottom)
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture {
                    closeOverlay()
                }

            GeometryReader { geo in
                VStack(spacing: 0) {
                    // Header
                    HStack(spacing: 10) {
                        Text("\(vm.shots.count) \(vm.shots.count == 1 ? "captura" : "capturas")")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)

                        if !vm.lastCapturedUrl.isEmpty {
                            Text("· \(vm.lastCapturedUrl)")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer(minLength: 12)

                        Button {
                            vm.openOutputFolder()
                        } label: {
                            Label("Mostrar no Finder", systemImage: "folder")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)

                        Button {
                            vm.exportAllZip()
                        } label: {
                            Label(
                                vm.savedAllFeedback ? "Salvas ✓" : "Salvar todas",
                                systemImage: vm.savedAllFeedback ? "checkmark" : "arrow.down.to.line"
                            )
                            .font(.system(size: 12.5, weight: .medium))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                        .disabled(vm.shots.isEmpty)

                        Button {
                            closeOverlay()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.escape, modifiers: [])
                        .help("Fechar (Esc)")
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 52)
                    .background(.bar)
                    .overlay(alignment: .bottom) {
                        Divider()
                    }

                    // Grid
                    if vm.shots.isEmpty {
                        VStack(spacing: 10) {
                            ProgressView()
                            Text("Capturando páginas…")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .underPageBackgroundColor))
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, alignment: .center, spacing: 28) {
                                ForEach(vm.shots) { shot in
                                    ShotPreviewCard(shot: shot, vm: vm)
                                }
                            }
                            .padding(24)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .underPageBackgroundColor))
                    }
                }
                .frame(width: geo.size.width * 0.88, height: geo.size.height * 0.86)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.35), radius: 36, y: 14)
                .frame(width: geo.size.width, height: geo.size.height)
            }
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
            return 108
        case "tablet-app", "ig-portrait":
            return 162
        case "custom", "window":
            let r = CGFloat(shot.pixelWidth) / CGFloat(max(1, shot.pixelHeight))
            if r < 0.72 { return 118 }
            if r <= 1.15 { return 180 }
            return 280
        default:
            return 280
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
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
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
                            .background(Circle().fill(Color.black.opacity(0.6)))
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
            }

            VStack(spacing: 2) {
                Text(
                    shot.presetId == "custom"
                        ? "Personalizado · \(shot.pixelWidth)×\(shot.pixelHeight)"
                        : shot.presetId == "window"
                            ? "Janela · \(shot.cssWidth)×\(shot.cssHeight)"
                            : "\(vm.deviceLabel(for: shot.presetId)) · \(shot.cssWidth)"
                )
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                Text("\(shot.displayTheme) · \(shot.scale)x · \(shot.formattedSize)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .multilineTextAlignment(.center)
        }
    }
}
