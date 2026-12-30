import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Observation
import PrintStudioFFI
import UniformTypeIdentifiers

enum CaptureMode: String, CaseIterable, Identifiable {
    case parallel = "Paralelo"
    case live = "Ao vivo"
    var id: String { rawValue }
}

struct StudioShot: Identifiable, Hashable {
    let id = UUID()
    let filename: String
    let filePath: String
    let thumbnailPath: String
    let mime: String
    let presetId: String
    let theme: String
    let scale: UInt8
    let cssWidth: UInt32
    let cssHeight: UInt32
    let pixelWidth: UInt32
    let pixelHeight: UInt32
    let bytesLen: UInt64
    let elapsedMs: UInt64

    var fileURL: URL { URL(fileURLWithPath: filePath) }
    var thumbURL: URL { URL(fileURLWithPath: thumbnailPath) }

    var formattedSize: String {
        let kb = Double(bytesLen) / 1024.0
        if kb >= 1024 {
            return String(format: "%.1f MB", kb / 1024.0)
        }
        return String(format: "%.0f KB", kb)
    }
}

private final class CaptureCallbackBridge: CaptureEventListener, @unchecked Sendable {
    private let handler: (FfiCaptureEvent) -> Void
    init(_ handler: @escaping (FfiCaptureEvent) -> Void) {
        self.handler = handler
    }
    func onEvent(event: FfiCaptureEvent) {
        handler(event)
    }
}

private final class FrameCallbackBridge: LiveFrameListener, @unchecked Sendable {
    private let handler: (FfiLiveFrame) -> Void
    init(_ handler: @escaping (FfiLiveFrame) -> Void) {
        self.handler = handler
    }
    func onFrame(frame: FfiLiveFrame) {
        handler(frame)
    }
}

@Observable
@MainActor
final class StudioViewModel {
    let engine: PrintStudioEngine
    let presets: [FfiPreset]
    let browserInfo: String?

    var urlText: String = ""
    var selectedPresetIds: Set<String> = ["desktop-app", "mobile-app"]
    var selectedThemes: Set<String> = ["dark", "light"]
    var scale: UInt8 = 2
    var fullPage: Bool = true
    var format: String = "png"
    var optimizePng: Bool = false
    var concurrency: Int = 4
    var openSelector: String = ""
    var cookieHeader: String = ""
    var captureMode: CaptureMode = .parallel

    var previewPresetId: String = "desktop-app"
    var previewImage: CGImage?
    var previewCssSize: CGSize = CGSize(width: 1440, height: 900)
    var isLiveActive: Bool = false
    var isOpeningLive: Bool = false

    var isBusy: Bool = false
    var progressDone: Int = 0
    var progressTotal: Int = 0
    var statusText: String = ""
    var errorMessage: String?

    var shots: [StudioShot] = []
    var quickLookURL: URL?
    var focusUrlTrigger: Int = 0

    private var activeJobId: String?

    init() {
        self.engine = PrintStudioEngine()
        self.presets = self.engine.listPresets()
        self.browserInfo = self.engine.detectBrowser()
    }

    var jobCount: Int {
        selectedPresetIds.count * selectedThemes.count
    }

    var canCapture: Bool {
        !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && jobCount > 0
    }

    var appPresets: [FfiPreset] { presets.filter { $0.group == "app" } }

    func presets(in group: String) -> [FfiPreset] {
        presets.filter { $0.group == group }
    }

    func togglePreset(_ id: String) {
        if selectedPresetIds.contains(id) {
            selectedPresetIds.remove(id)
        } else {
            selectedPresetIds.insert(id)
        }
    }

    func toggleGroup(_ group: String) {
        let ids = presets(in: group).map(\.id)
        let allOn = ids.allSatisfy { selectedPresetIds.contains($0) }
        if allOn {
            for id in ids { selectedPresetIds.remove(id) }
        } else {
            for id in ids { selectedPresetIds.insert(id) }
        }
    }

    func toggleTheme(_ theme: String) {
        if selectedThemes.contains(theme) {
            selectedThemes.remove(theme)
        } else {
            selectedThemes.insert(theme)
        }
    }

    func selectPreviewPreset(_ id: String) {
        previewPresetId = id
        guard let preset = presets.first(where: { $0.id == id }) else { return }
        previewCssSize = CGSize(width: Int(preset.width), height: Int(preset.height))
        if isLiveActive {
            engine.liveResize(width: preset.width, height: preset.height, mobile: preset.mobile)
        }
    }

    func loadUrlInPreview() {
        let raw = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        errorMessage = nil

        if isLiveActive {
            do {
                try engine.liveNavigate(url: raw)
                return
            } catch {
                // Sessão anterior caiu — reabre automaticamente abaixo.
                isLiveActive = false
                engine.liveClose()
            }
        }

        guard let preset = presets.first(where: { $0.id == previewPresetId }) ?? presets.first else {
            return
        }
        let theme = selectedThemes.contains("dark") ? "dark" : "light"
        isOpeningLive = true
        statusText = "Abrindo preview…"

        let bridge = FrameCallbackBridge { [weak self] frame in
            guard let source = CGImageSourceCreateWithData(frame.jpegData as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                return
            }
            let w = CGFloat(frame.cssWidth)
            let h = CGFloat(frame.cssHeight)
            let currentUrl = frame.currentUrl
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.previewImage = cgImage
                self.previewCssSize = CGSize(width: w, height: h)
                if !currentUrl.isEmpty, currentUrl != "about:blank", self.urlText != currentUrl {
                    self.urlText = currentUrl
                }
            }
        }

        let engineRef = self.engine
        Task.detached { [weak self] in
            do {
                try engineRef.liveOpen(
                    url: raw,
                    width: preset.width,
                    height: preset.height,
                    mobile: preset.mobile,
                    theme: theme,
                    frameListener: bridge
                )
                await self?.finishLiveOpen(error: nil)
            } catch {
                await self?.finishLiveOpen(error: error.localizedDescription)
            }
        }
    }

    private func finishLiveOpen(error: String?) {
        isOpeningLive = false
        statusText = ""
        if let error {
            errorMessage = error
        } else {
            isLiveActive = true
        }
    }

    func reloadPreview() {
        engine.liveReload()
    }

    func goBack() { engine.liveGoBack() }
    func goForward() { engine.liveGoForward() }

    func startCapture() {
        guard !isBusy, canCapture else { return }
        errorMessage = nil
        shots = []
        isBusy = true
        progressDone = 0
        progressTotal = jobCount
        statusText = "Iniciando…"

        let orderedPresetIds = presets
            .map(\.id)
            .filter { selectedPresetIds.contains($0) }
        let orderedThemes = ["dark", "light"].filter { selectedThemes.contains($0) }

        let req = FfiCaptureRequest(
            url: urlText.trimmingCharacters(in: .whitespacesAndNewlines),
            presetIds: orderedPresetIds,
            themes: orderedThemes,
            scale: scale,
            waitMs: 400,
            fullPage: fullPage,
            openSelector: openSelector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : openSelector.trimmingCharacters(in: .whitespacesAndNewlines),
            cookieHeader: cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines),
            format: format,
            optimizePng: optimizePng,
            concurrency: UInt32(concurrency),
            outputDir: nil,
            inheritLiveCookies: isLiveActive
        )

        let listener = CaptureCallbackBridge { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleCaptureEvent(event)
            }
        }

        if captureMode == .live && isLiveActive {
            activeJobId = engine.liveCaptureBatch(request: req, listener: listener)
        } else {
            activeJobId = engine.startBatch(request: req, listener: listener)
        }
    }

    func cancelCapture() {
        guard let jobId = activeJobId else { return }
        engine.cancelBatch(jobId: jobId)
        statusText = "Cancelando…"
    }

    private func handleCaptureEvent(_ event: FfiCaptureEvent) {
        switch event {
        case .start(let total, let engineName):
            progressTotal = Int(total)
            progressDone = 0
            statusText = engineName
        case .progress(_, let total, let done, _, _, let label):
            progressTotal = Int(total)
            progressDone = Int(done)
            statusText = label
        case .shot(_, let total, let done, _, _, let label, let shot):
            progressTotal = Int(total)
            progressDone = Int(done)
            statusText = label
            shots.append(
                StudioShot(
                    filename: shot.filename,
                    filePath: shot.filePath,
                    thumbnailPath: shot.thumbnailPath,
                    mime: shot.mime,
                    presetId: shot.presetId,
                    theme: shot.theme,
                    scale: shot.scale,
                    cssWidth: shot.cssWidth,
                    cssHeight: shot.cssHeight,
                    pixelWidth: shot.pixelWidth,
                    pixelHeight: shot.pixelHeight,
                    bytesLen: shot.bytesLen,
                    elapsedMs: shot.elapsedMs
                )
            )
        case .done(_, let done, let elapsedMs, _, _):
            isBusy = false
            activeJobId = nil
            progressDone = Int(done)
            statusText = String(format: "%d print(s) em %.2fs", done, Double(elapsedMs) / 1000.0)
        case .cancelled(let done, let total):
            isBusy = false
            activeJobId = nil
            statusText = "Cancelado (\(done)/\(total))"
        case .error(let error):
            isBusy = false
            activeJobId = nil
            errorMessage = error
            statusText = ""
        }
    }

    func saveSingleShot(_ shot: StudioShot) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = shot.filename
        panel.allowedContentTypes = shot.mime == "image/webp" ? [.webP] : [.png]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: shot.fileURL, to: dest)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func exportAllZip() {
        guard !shots.isEmpty else { return }
        if shots.count == 1 {
            saveSingleShot(shots[0])
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "prints.zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let dest = panel.url else { return }

        let entries = shots.map { FfiZipEntry(filename: $0.filename, filePath: $0.filePath) }
        do {
            let size = try engine.exportZip(entries: entries, destPath: dest.path)
            let kb = Double(size) / 1024.0
            statusText = String(format: "ZIP salvo (%.1f KB)", kb)
            NSWorkspace.shared.activateFileViewerSelecting([dest])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func copyShotToClipboard(_ shot: StudioShot) {
        guard let image = NSImage(contentsOfFile: shot.filePath) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        statusText = "Copiado para a Área de Transferência"
    }

    func revealInFinder(_ shot: StudioShot) {
        NSWorkspace.shared.activateFileViewerSelecting([shot.fileURL])
    }

    deinit {
        engine.liveClose()
    }
}
