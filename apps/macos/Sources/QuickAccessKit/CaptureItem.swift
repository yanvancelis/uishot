import Foundation

/// Tipo de mídia de um item de captura. Hoje só `.image` é produzido pelo app;
/// os demais existem para que a futura captura de micro-interações (clipes curtos)
/// possa reutilizar o mesmo modelo e a mesma miniatura flutuante.
public enum CaptureItemKind: String, Codable, Sendable, CaseIterable {
    case image
    case animatedGIF
    case animatedWebP
    case video

    public var isAnimated: Bool { self != .image }
    public var isVideo: Bool { self == .video }

    /// Infere o tipo pela extensão do arquivo. Extensões desconhecidas viram `.image`.
    public static func infer(from url: URL) -> CaptureItemKind {
        switch url.pathExtension.lowercased() {
        case "gif": return .animatedGIF
        case "mp4", "mov", "m4v": return .video
        default: return .image
        }
    }

    /// WebP pode ser estático ou animado; o chamador que souber disso informa o tipo explicitamente.
    public static func infer(from url: URL, webPIsAnimated: Bool) -> CaptureItemKind {
        if url.pathExtension.lowercased() == "webp" {
            return webPIsAnimated ? .animatedWebP : .image
        }
        return infer(from: url)
    }
}

/// Item genérico exibido na miniatura flutuante: um arquivo em disco (`fileURL`) e uma
/// imagem estática para pré-visualização (`previewURL`). Para imagens o próprio arquivo
/// serve de preview; para vídeos/GIFs o preview é um quadro-pôster gerado pelo chamador.
public struct CaptureItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let kind: CaptureItemKind
    public let fileURL: URL
    public let previewURL: URL?
    public let title: String
    public let createdAt: Date
    public let pixelWidth: Int?
    public let pixelHeight: Int?
    /// Duração em segundos; só faz sentido para `.video` e formatos animados.
    public let duration: TimeInterval?

    public init(
        id: UUID = UUID(),
        kind: CaptureItemKind? = nil,
        fileURL: URL,
        previewURL: URL? = nil,
        title: String? = nil,
        createdAt: Date = Date(),
        pixelWidth: Int? = nil,
        pixelHeight: Int? = nil,
        duration: TimeInterval? = nil
    ) {
        self.id = id
        self.kind = kind ?? CaptureItemKind.infer(from: fileURL)
        self.fileURL = fileURL
        self.previewURL = previewURL
        self.title = title ?? fileURL.lastPathComponent
        self.createdAt = createdAt
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
    }

    /// Arquivo que deve ser usado para desenhar a miniatura. `nil` quando não há imagem estática
    /// disponível (ex.: vídeo sem quadro-pôster), caso em que a UI mostra um ícone do tipo.
    public var displayImageURL: URL? {
        if let previewURL { return previewURL }
        return kind == .image ? fileURL : nil
    }
}
