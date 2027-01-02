import AppKit
import Quartz
import QuickAccessKit
import UniformTypeIdentifiers

/// Ações rápidas da miniatura flutuante. Não dependem da janela principal estar visível.
@MainActor
enum QuickAccessActions {
    /// Copia para a área de transferência e devolve a mensagem de confirmação.
    static func copy(_ items: [CaptureItem]) -> String {
        let pasteboard = NSPasteboard.general

        guard items.count == 1, let item = items.first else {
            pasteboard.clearContents()
            pasteboard.writeObjects(items.map { $0.fileURL as NSURL })
            return "\(items.count) arquivos copiados"
        }

        let entry = NSPasteboardItem()
        entry.setData(item.fileURL.dataRepresentation, forType: .fileURL)
        var message = "Copiado"

        switch item.kind {
        case .image:
            if let png = pngData(for: item.fileURL) {
                entry.setData(png, forType: .png)
            }
            message = "Imagem copiada"
        case .animatedGIF:
            if let data = try? Data(contentsOf: item.fileURL) {
                entry.setData(data, forType: NSPasteboard.PasteboardType(UTType.gif.identifier))
            }
            message = "GIF copiado"
        case .animatedWebP:
            if let data = try? Data(contentsOf: item.fileURL) {
                entry.setData(data, forType: NSPasteboard.PasteboardType(UTType.webP.identifier))
            }
            message = "WebP copiado"
        case .video:
            message = "Vídeo copiado"
        }

        pasteboard.clearContents()
        pasteboard.writeObjects([entry])
        return message
    }

    static func reveal(_ items: [CaptureItem]) {
        NSWorkspace.shared.activateFileViewerSelecting(items.map(\.fileURL))
    }

    static func quickLook(_ items: [CaptureItem]) {
        QuickAccessQuickLook.shared.show(urls: items.map(\.fileURL))
    }

    /// Traz a janela principal para a frente (saindo do modo de barra flutuante, se preciso)
    /// e abre a sessão ativa na biblioteca.
    static func openInGallery(vm: StudioViewModel) {
        vm.restoreMainWindowFromDockIfNeeded()
        vm.openActiveSessionInLibrary()
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows
            .first { !($0 is NSPanel) && $0.canBecomeMain }?
            .makeKeyAndOrderFront(nil)
    }

    private static func pngData(for url: URL) -> Data? {
        if url.pathExtension.lowercased() == "png", let raw = try? Data(contentsOf: url) {
            return raw
        }
        guard let image = NSImage(contentsOf: url),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff)
        else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

/// Quick Look nativo sem depender da janela principal (que pode estar oculta no modo barra flutuante).
final class QuickAccessQuickLook: NSObject, QLPreviewPanelDataSource {
    @MainActor static let shared = QuickAccessQuickLook()

    private var urls: [URL] = []

    @MainActor
    func show(urls: [URL]) {
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        self.urls = urls
        panel.dataSource = self
        panel.reloadData()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        urls[index] as NSURL
    }
}
