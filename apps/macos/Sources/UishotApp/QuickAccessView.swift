import AppKit
import QuickAccessKit
import SwiftUI

struct QuickAccessView: View {
    @Bindable var model: QuickAccessModel

    private let cardSize = CGSize(width: 204, height: 138)

    private var items: [CaptureItem] { model.items }
    private var corner: QuickAccessCorner { model.settings.corner }
    private var slideInOffset: CGFloat { corner.isRight ? 56 : -56 }

    var body: some View {
        ZStack {
            if !items.isEmpty {
                stackedCards
            }
        }
        .frame(width: QuickAccessPanelController.panelSize.width, height: QuickAccessPanelController.panelSize.height)
        .offset(x: model.swipeOffset + (model.isPresented ? 0 : slideInOffset))
        .opacity(model.isPresented ? max(0.25, 1 - abs(model.swipeOffset) / 300) : 0)
    }

    private var stackedCards: some View {
        ZStack {
            if items.count > 2 {
                backingCard(rotation: corner.isRight ? -7 : 7, dx: corner.isRight ? -10 : 10)
            }
            if items.count > 1 {
                backingCard(rotation: corner.isRight ? 4 : -4, dx: corner.isRight ? -5 : 5)
            }
            frontCard
        }
        .frame(width: cardSize.width, height: cardSize.height)
    }

    private func backingCard(rotation: Double, dx: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color(nsColor: .windowBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5)
            )
            .frame(width: cardSize.width, height: cardSize.height)
            .rotationEffect(.degrees(rotation))
            .offset(x: dx, y: 2)
            .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
    }

    private var frontCard: some View {
        let newest = items.last
        return ZStack {
            preview(for: newest)

            QuickAccessDragSurface(
                fileURLs: items.map(\.fileURL),
                previewURLs: items.map(\.displayImageURL),
                onClick: { model.openInGallery() },
                onDragBegan: { model.isDragging = true },
                onDragEnded: { model.dragFinished(success: $0) },
                onSwipeChanged: { model.updateSwipe(translation: $0) },
                onSwipeEnded: { model.endSwipe(translation: $0) }
            )

            if model.isHovering || model.isDragging {
                Color.black.opacity(0.38)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            badges(for: newest)
                .allowsHitTesting(false)

            if model.isHovering {
                hoverControls
                    .transition(.opacity)
            }

            if let feedback = model.feedback {
                Text(feedback)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.uishotBrand))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 8)
                    .allowsHitTesting(false)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .animation(.easeOut(duration: 0.14), value: model.isHovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: model.feedback)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(items.count > 1 ? "\(items.count) capturas recentes" : "Captura recente")
    }

    private func preview(for item: CaptureItem?) -> some View {
        QuickAccessPreviewImage(
            url: item?.displayImageURL,
            isVideo: item?.kind.isVideo == true,
            size: cardSize
        )
    }

    private func badges(for item: CaptureItem?) -> some View {
        ZStack {
            if items.count > 1 {
                Text("\(items.count)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Capsule().fill(Color.uishotBrand))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(8)
            }
            if let item, item.kind != .image {
                HStack(spacing: 4) {
                    Image(systemName: item.kind.isVideo ? "play.fill" : "sparkles")
                        .font(.system(size: 9, weight: .bold))
                    Text(kindLabel(item.kind))
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.black.opacity(0.6)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(8)
            }
        }
    }

    private func kindLabel(_ kind: CaptureItemKind) -> String {
        switch kind {
        case .image: return "IMG"
        case .animatedGIF: return "GIF"
        case .animatedWebP: return "WEBP"
        case .video: return "VÍDEO"
        }
    }

    private var hoverControls: some View {
        ZStack {
            HStack(spacing: 10) {
                circleButton("eye", help: "Quick Look", label: "Visualizar com Quick Look") { model.quickLookAll() }
                circleButton("doc.on.doc", help: "Copiar", label: "Copiar para a área de transferência") { model.copyAll() }
                circleButton("folder", help: "Mostrar no Finder", label: "Mostrar no Finder") { model.revealAll() }
                circleButton("photo.on.rectangle", help: "Abrir na galeria", label: "Abrir na galeria") { model.openInGallery() }
            }

            circleButton("xmark", help: "Fechar", label: "Fechar miniatura", size: 24, iconSize: 10) {
                model.dismissAll()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(8)
        }
    }

    private func circleButton(
        _ systemName: String,
        help: String,
        label: String,
        size: CGFloat = 34,
        iconSize: CGFloat = 14,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.black.opacity(0.62)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }
}

/// Carrega a imagem uma única vez por URL, para que o swipe (que reavalia a view 60x/s)
/// não releia o arquivo do disco a cada quadro.
private struct QuickAccessPreviewImage: View {
    let url: URL?
    let isVideo: Bool
    let size: CGSize

    @State private var image: NSImage?

    init(url: URL?, isVideo: Bool, size: CGSize) {
        self.url = url
        self.isVideo = isVideo
        self.size = size
        _image = State(initialValue: url.flatMap { NSImage(contentsOf: $0) })
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .clipped()
            } else {
                ZStack {
                    Rectangle().fill(Color(white: 0.14))
                    Image(systemName: isVideo ? "film" : "photo")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .onChange(of: url) { _, newURL in
            image = newURL.flatMap { NSImage(contentsOf: $0) }
        }
    }
}
