import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Observation
import UishotFFI
import UniformTypeIdentifiers

enum CaptureMode: String, CaseIterable, Identifiable {
    case parallel = "Paralelo"
    case live = "Ao vivo"
    var id: String { rawValue }
}

enum ToolbarActionMode: String, CaseIterable, Identifiable {
    case capture
    case record
    var id: String { rawValue }
}

enum AspectRatioPreset: String, CaseIterable, Identifiable {
    case free = "Livre"
    case r16x9 = "16:9"
    case r4x3 = "4:3"
    case r1x1 = "1:1"
    case r4x5 = "4:5"
    case r9x16 = "9:16"

    var id: String { rawValue }

    /// Resolução base 1× limpa para escalar automaticamente com 1× / 2× / 3×.
    var baseSize1x: (width: Int, height: Int)? {
        switch self {
        case .free: return nil
        case .r16x9: return (1280, 720)
        case .r4x3: return (1024, 768)
        case .r1x1: return (540, 540)
        case .r4x5: return (540, 675)
        case .r9x16: return (360, 640)
        }
    }

    var ratioValue: Double? {
        guard let b = baseSize1x else { return nil }
        return Double(b.width) / Double(b.height)
    }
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

    var displayTheme: String {
        theme == "dark" ? "Escuro" : "Claro"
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

private final class BrowserDownloadBridge: BrowserDownloadListener, @unchecked Sendable {
    private let handler: (FfiDownloadProgress) -> Void
    init(_ handler: @escaping (FfiDownloadProgress) -> Void) {
        self.handler = handler
    }
    func onProgress(progress: FfiDownloadProgress) {
        handler(progress)
    }
}

private final class RouteCrawlCallbackBridge: RouteCrawlEventListener, @unchecked Sendable {
    private let handler: (FfiRouteCrawlEvent) -> Void
    init(_ handler: @escaping (FfiRouteCrawlEvent) -> Void) {
        self.handler = handler
    }
    func onEvent(event: FfiRouteCrawlEvent) {
        handler(event)
    }
}

@Observable
@MainActor
final class StudioViewModel {
    static let shared = StudioViewModel()
    static let primaryDeviceIds: [String] = ["mobile-app", "tablet-app", "desktop-app"]
    private static let outputDirDefaultsKey = "outputBaseDirectory"
    private static let preferredBrowserDefaultsKey = "preferredBrowserPath"
    private static let autoCheckUpdatesDefaultsKey = "autoCheckUpdates"
    private static let selectedMicDefaultsKey = "selectedMicId"
    private static let selectedCameraDefaultsKey = "selectedCameraId"
    private static let recordingQualityDefaultsKey = "recordingQuality"

    let engine: UishotEngine
    let presets: [FfiPreset]
    let sessionDirectory: URL

    var availableBrowsers: [FfiBrowserInfo] = []
    var selectedBrowserPath: String = ""
    var isDownloadingBrowser: Bool = false
    var isSilentBrowserDownload: Bool = false
    var pendingPreviewAfterDownload: Bool = false
    var pendingCaptureAfterDownload: Bool = false
    var browserDownloadPhase: String = ""
    var browserDownloadFraction: Double = 0
    var browserDownloadDetail: String = ""
    private var autoDownloadFailed: Bool = false

    var autoCheckUpdates: Bool = true
    var updateState: UpdateCheckState = .idle
    private var periodicUpdateTask: Task<Void, Never>?

    var currentAppVersion: String {
        AppUpdater.currentAppVersion
    }

    var availableUpdate: AppUpdateInfo? {
        if case .available(let info) = updateState {
            return info
        }
        return nil
    }

    var isUpdatingApp: Bool {
        switch updateState {
        case .downloading, .installing: return true
        default: return false
        }
    }

    var hasManagedBrowser: Bool {
        availableBrowsers.contains { $0.source == "managed" }
    }

    var isWaitingForManagedBrowser: Bool {
        isDownloadingBrowser && (pendingPreviewAfterDownload || pendingCaptureAfterDownload)
    }

    var urlText: String = ""
    var selectedPresetIds: Set<String> = ["mobile-app", "tablet-app", "desktop-app"]
    var selectedThemes: Set<String> = ["light", "dark"]
    var scale: UInt8 = 2
    var fullPage: Bool = false
    var format: String = "png"
    var optimizePng: Bool = false
    var concurrency: Int = 4
    var openSelector: String = ""
    var cookieHeader: String = ""
    var captureMode: CaptureMode = .parallel

    var customEnabled: Bool = false
    var customRatio: AspectRatioPreset = .r16x9
    var customWidth: Int = 2560
    var customHeight: Int = 1440

    var windowViewportSize: CGSize = CGSize(width: 920, height: 680)
    var windowDeviceEnabled: Bool = true
    private var resizeDebounceTask: Task<Void, Never>?

    var previewPresetId: String = "window"
    var previewTheme: String = "light"
    var previewImage: CGImage?
    var previewCssSize: CGSize = CGSize(width: 920, height: 680)
    var isLiveActive: Bool = false
    var isOpeningLive: Bool = false
    var canGoBack: Bool = false
    var canGoForward: Bool = false
    var isEditingAddress: Bool = false
    private var lastObservedLiveUrl: String = ""

    var localhostServices: [FfiLocalhostService] = []
    var isScanningLocalhost: Bool = false
    private var periodicLocalhostTask: Task<Void, Never>?

    var pointerConfig = PointerConfig()
    var pagePrimaryColors: [String] = PointerColorUtils.curatedSwatches
    var hasExtractedPageColors: Bool = false
    var toolbarActionMode: ToolbarActionMode = .capture {
        didSet {
            if oldValue != toolbarActionMode {
                syncCameraPreviewState()
            }
        }
    }
    var isRecordingFlow: Bool = false
    var recordingElapsed: TimeInterval = 0
    var recordedStepsCount: Int = 0
    var lastRecordedFlow: RecordedFlowSession?
    var showFlowReviewSheet: Bool = false

    var audioInputDevices: [AudioInputDevice] = []
    var selectedMicId: String = "default"
    var lastNonEmptyMicId: String = "default"
    var micInputLevel: Float = 0
    var isAudioRecordingActive: Bool = false
    var isRecordingMicMuted: Bool = false
    var micWarning: String?
    var transcriptLocale: TranscriptLocale = .ptBR
    private var audioRecorder: FlowAudioRecorder?

    var recordingQuality: RecordingQuality = .high
    var cameraInputDevices: [CameraInputDevice] = []
    var selectedCameraId: String = ""
    var lastNonEmptyCameraId: String = "default"
    var webcamConfig = WebcamConfig() {
        didSet {
            if oldValue.shape != webcamConfig.shape {
                cameraRecorder?.setRemoveBackground(webcamConfig.shape == .cutout)
            }
        }
    }
    var isWebcamActive: Bool = false
    var liveWebcamImage: CGImage?
    var cameraWarning: String?
    private var cameraRecorder: FlowCameraRecorder?
    private var recCameraFrames: [RecordedCameraFrame] = []

    var isMicEnabled: Bool { !selectedMicId.isEmpty }
    var isWebcamEnabled: Bool { !selectedCameraId.isEmpty }

    private var recordingStartUptime: TimeInterval = 0
    private var recordingStartedAtDate: Date = Date()
    private var recordingTimerTask: Task<Void, Never>?
    private var recPageFrames: [RecordedPageFrame] = []
    private var recCursorSamples: [RecordedCursorSample] = []
    private var recClickEvents: [RecordedClickEvent] = []
    private var recSteps: [RecordedFlowStep] = []
    private var lastLiveFrameJpeg: Data?
    private var lastRecordedFrameTime: TimeInterval = -1
    private var lastRecordedCursorTime: TimeInterval = -1
    private var lastRecordedNavUrl: String = ""
    private var lastRecordedNavStepTime: TimeInterval = -10

    var isBusy: Bool = false
    var progressDone: Int = 0
    var progressTotal: Int = 0
    var statusText: String = ""
    var errorMessage: String?

    var shots: [StudioShot] = []
    var quickLookURL: URL?
    var focusUrlTrigger: Int = 0

    var showCapturesOverlay: Bool = false
    var showAdvancedSheet: Bool = false
    var showRouteCrawlSheet: Bool = false
    var savedAllFeedback: Bool = false

    var crawlUrlText: String = ""
    var crawlMaxDepth: UInt8 = 2
    var crawlMaxRoutes: Int = 20
    var isCrawlingRoutes: Bool = false
    var crawlStatusText: String = ""
    var crawlError: String?
    var discoveredRoutes: [FfiDiscoveredRoute] = []
    var selectedRouteUrls: Set<String> = []
    private var activeCrawlJobId: String?

    private var pendingRouteQueue: [String] = []
    private var multiRouteTotalJobs: Int = 0
    private var multiRouteCompletedBase: Int = 0
    private var isMultiRouteCapture: Bool = false
    var lastCapturedUrl: String = ""
    var capturedUrls: [String] = []
    var hasUnsavedShots: Bool = false
    var alreadyConfirmedClose: Bool = false

    var outputBaseDirectory: URL
    var lastRunDirectory: URL?

    private var runCounter: Int = 0
    private var activeJobId: String?

    init() {
        self.engine = UishotEngine()
        self.presets = self.engine.listPresets()
        self.availableBrowsers = self.engine.listBrowsers()
        self.sessionDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("uishot-session-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.sessionDirectory, withIntermediateDirectories: true)

        if let savedBrowser = UserDefaults.standard.string(forKey: Self.preferredBrowserDefaultsKey),
           !savedBrowser.isEmpty,
           FileManager.default.fileExists(atPath: savedBrowser) {
            self.selectedBrowserPath = savedBrowser
            self.engine.setPreferredBrowser(path: savedBrowser)
        } else {
            self.selectedBrowserPath = ""
            self.engine.setPreferredBrowser(path: nil)
        }

        if let saved = UserDefaults.standard.string(forKey: Self.outputDirDefaultsKey), !saved.isEmpty {
            self.outputBaseDirectory = URL(fileURLWithPath: saved, isDirectory: true)
        } else {
            self.outputBaseDirectory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Pictures/Capturas", isDirectory: true)
        }

        // Em modo Automático, baixa o Chromium integrado silenciosamente na 1ª abertura
        // para não depender nem acionar permissões sobre apps em /Applications.
        if self.selectedBrowserPath.isEmpty && !self.availableBrowsers.contains(where: { $0.source == "managed" }) {
            self.startBackgroundManagedBrowserDownload()
        }

        if UserDefaults.standard.object(forKey: Self.autoCheckUpdatesDefaultsKey) == nil {
            self.autoCheckUpdates = true
        } else {
            self.autoCheckUpdates = UserDefaults.standard.bool(forKey: Self.autoCheckUpdatesDefaultsKey)
        }

        if self.autoCheckUpdates {
            self.startPeriodicUpdateChecks()
        }

        self.refreshAudioInputDevices()
        if UserDefaults.standard.object(forKey: Self.selectedMicDefaultsKey) != nil,
           let savedMic = UserDefaults.standard.string(forKey: Self.selectedMicDefaultsKey) {
            self.selectedMicId = savedMic
        } else {
            self.selectedMicId = "default"
        }

        self.refreshCameraInputDevices()
        if let savedCam = UserDefaults.standard.string(forKey: Self.selectedCameraDefaultsKey) {
            self.selectedCameraId = savedCam
            if !savedCam.isEmpty {
                self.lastNonEmptyCameraId = savedCam
            }
        }
        if !self.selectedMicId.isEmpty {
            self.lastNonEmptyMicId = self.selectedMicId
        }
        if let savedQuality = UserDefaults.standard.string(forKey: Self.recordingQualityDefaultsKey),
           let parsedQuality = RecordingQuality(rawValue: savedQuality) {
            self.recordingQuality = parsedQuality
        }

        self.startPeriodicLocalhostScan()
    }

    func refreshCameraInputDevices() {
        cameraInputDevices = CameraDeviceDiscovery.listCameras()
        if !selectedCameraId.isEmpty && selectedCameraId != "default" && !cameraInputDevices.contains(where: { $0.id == selectedCameraId }) {
            selectCamera(id: "default")
        }
    }

    func selectCamera(id: String) {
        if !id.isEmpty {
            lastNonEmptyCameraId = id
        }
        selectedCameraId = id
        UserDefaults.standard.set(id, forKey: Self.selectedCameraDefaultsKey)
        if cameraRecorder != nil {
            cameraRecorder?.stop()
            cameraRecorder = nil
            liveWebcamImage = nil
            isWebcamActive = false
        }
        syncCameraPreviewState()
    }

    func openLastRecordedFlow() {
        guard lastRecordedFlow != nil else { return }
        showFlowReviewSheet = true
        syncCameraPreviewState()
    }

    func syncCameraPreviewState() {
        let wantsCamera = (toolbarActionMode == .record && !selectedCameraId.isEmpty && !showFlowReviewSheet)
            || (isRecordingFlow && isWebcamActive)

        if wantsCamera {
            let targetDeviceId = selectedCameraId.isEmpty ? "default" : selectedCameraId
            if cameraRecorder == nil {
                startWebcamCapture(deviceId: targetDeviceId, forRecording: isRecordingFlow)
            }
        } else {
            if let cam = cameraRecorder {
                cam.stop()
                cameraRecorder = nil
            }
            isWebcamActive = false
            liveWebcamImage = nil
        }
    }

    var selectedCameraDisplayName: String {
        if selectedCameraId.isEmpty { return "Desligada" }
        if selectedCameraId == "default" { return "Câmera padrão" }
        return cameraInputDevices.first { $0.id == selectedCameraId }?.name ?? "Câmera"
    }

    func refreshAudioInputDevices() {
        audioInputDevices = AudioDeviceDiscovery.listMicrophones()
        if !selectedMicId.isEmpty && selectedMicId != "default" && !audioInputDevices.contains(where: { $0.id == selectedMicId }) {
            selectMic(id: "default")
        }
    }

    func setRecordingQuality(_ quality: RecordingQuality) {
        recordingQuality = quality
        UserDefaults.standard.set(quality.rawValue, forKey: Self.recordingQualityDefaultsKey)
    }

    func setMicEnabled(_ enabled: Bool) {
        if enabled {
            let target = lastNonEmptyMicId.isEmpty ? "default" : lastNonEmptyMicId
            selectMic(id: target)
        } else {
            if !selectedMicId.isEmpty {
                lastNonEmptyMicId = selectedMicId
            }
            selectMic(id: "")
        }
    }

    func setWebcamEnabled(_ enabled: Bool) {
        if enabled {
            let target = lastNonEmptyCameraId.isEmpty ? "default" : lastNonEmptyCameraId
            selectCamera(id: target)
        } else {
            if !selectedCameraId.isEmpty {
                lastNonEmptyCameraId = selectedCameraId
            }
            selectCamera(id: "")
        }
    }

    func selectMic(id: String) {
        if !id.isEmpty {
            lastNonEmptyMicId = id
        }
        selectedMicId = id
        UserDefaults.standard.set(id, forKey: Self.selectedMicDefaultsKey)
    }

    var selectedMicDisplayName: String {
        if selectedMicId.isEmpty { return "Sem áudio" }
        if selectedMicId == "default" { return "Microfone padrão" }
        return audioInputDevices.first { $0.id == selectedMicId }?.name ?? "Microfone"
    }

    private func startPeriodicLocalhostScan() {
        periodicLocalhostTask?.cancel()
        periodicLocalhostTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.isLiveActive && !self.isOpeningLive && !self.showCapturesOverlay {
                    self.refreshLocalhostServices()
                }
                try? await Task.sleep(for: .seconds(6))
            }
        }
    }

    func refreshLocalhostServices() {
        guard !isScanningLocalhost else { return }
        isScanningLocalhost = true
        let engineRef = self.engine
        Task.detached { [weak self] in
            let services = engineRef.listLocalhostServices()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.localhostServices = services
                self.isScanningLocalhost = false
            }
        }
    }

    func openLocalhostService(_ service: FfiLocalhostService) {
        isEditingAddress = false
        urlText = service.url
        loadUrlInPreview()
    }

    func setAutoCheckUpdates(_ enabled: Bool) {
        autoCheckUpdates = enabled
        UserDefaults.standard.set(enabled, forKey: Self.autoCheckUpdatesDefaultsKey)
        if enabled {
            startPeriodicUpdateChecks()
        } else {
            periodicUpdateTask?.cancel()
            periodicUpdateTask = nil
        }
    }

    private func startPeriodicUpdateChecks() {
        periodicUpdateTask?.cancel()
        periodicUpdateTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            while !Task.isCancelled {
                guard let self, self.autoCheckUpdates else { return }
                await self.checkForUpdatesAsync(manual: false)
                try? await Task.sleep(for: .seconds(6 * 3600))
            }
        }
    }

    func checkForUpdates(manual: Bool) {
        Task { @MainActor [weak self] in
            await self?.checkForUpdatesAsync(manual: manual)
        }
    }

    private func checkForUpdatesAsync(manual: Bool) async {
        switch updateState {
        case .checking, .downloading, .installing:
            return
        default:
            break
        }

        updateState = .checking
        do {
            if let info = try await AppUpdater.checkForUpdates() {
                updateState = .available(info)
            } else {
                updateState = manual ? .upToDate : .idle
            }
        } catch {
            if manual {
                updateState = .failed(error.localizedDescription)
            } else {
                updateState = .idle
            }
        }
    }

    func installAvailableUpdate() {
        guard case .available(let info) = updateState else { return }
        updateState = .downloading(progress: 0, detail: "Iniciando download…")

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let prepared = try await AppUpdater.downloadVerifyAndPrepare(info) { [weak self] frac, detail in
                    Task { @MainActor [weak self] in
                        self?.updateState = .downloading(progress: frac, detail: detail)
                    }
                }

                if self.hasUnsavedShots && !self.shots.isEmpty {
                    let proceed = self.confirmCloseAndSaveIfNeeded(for: NSApp.keyWindow)
                    if !proceed {
                        try? FileManager.default.removeItem(at: prepared.stagingDir)
                        self.updateState = .available(info)
                        return
                    }
                }

                self.updateState = .installing
                try await AppUpdater.performSwapAndScheduleRelaunch(
                    newAppURL: prepared.newAppURL,
                    stagingDir: prepared.stagingDir
                )
                self.cleanupSessionFiles()
                self.alreadyConfirmedClose = true
                NSApp.terminate(nil)
            } catch {
                self.updateState = .failed(error.localizedDescription)
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func startBackgroundManagedBrowserDownload() {
        guard !isDownloadingBrowser, !hasManagedBrowser else { return }
        installManagedBrowser(silent: true)
    }

    func refreshBrowsers() {
        availableBrowsers = engine.listBrowsers()
        if !selectedBrowserPath.isEmpty && !FileManager.default.fileExists(atPath: selectedBrowserPath) {
            selectBrowser(path: nil)
        }
    }

    func selectBrowser(path: String?) {
        let trimmed = path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if isLiveActive {
            closeLiveSession()
        }
        if trimmed.isEmpty {
            selectedBrowserPath = ""
            UserDefaults.standard.removeObject(forKey: Self.preferredBrowserDefaultsKey)
            engine.setPreferredBrowser(path: nil)
            if !hasManagedBrowser {
                autoDownloadFailed = false
                startBackgroundManagedBrowserDownload()
            }
        } else {
            selectedBrowserPath = trimmed
            UserDefaults.standard.set(trimmed, forKey: Self.preferredBrowserDefaultsKey)
            engine.setPreferredBrowser(path: trimmed)
        }
    }

    func installManagedBrowser(silent: Bool = false) {
        guard !isDownloadingBrowser else { return }
        if !silent {
            errorMessage = nil
        }
        autoDownloadFailed = false
        isSilentBrowserDownload = silent
        isDownloadingBrowser = true
        browserDownloadPhase = "Preparando download…"
        browserDownloadFraction = 0
        browserDownloadDetail = ""

        let bridge = BrowserDownloadBridge { [weak self] progress in
            let frac: Double
            let detail: String
            if progress.totalBytes > 0 {
                frac = min(1.0, max(0.0, Double(progress.downloadedBytes) / Double(progress.totalBytes)))
                let dlMb = Double(progress.downloadedBytes) / (1024.0 * 1024.0)
                let totMb = Double(progress.totalBytes) / (1024.0 * 1024.0)
                detail = String(format: "%.1f / %.1f MB", dlMb, totMb)
            } else {
                frac = 0
                detail = ""
            }
            let phase = progress.phase
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.browserDownloadPhase = phase
                self.browserDownloadFraction = frac
                self.browserDownloadDetail = detail
            }
        }

        let engineRef = self.engine
        Task.detached { [weak self] in
            do {
                let info = try engineRef.downloadManagedBrowser(listener: bridge)
                await self?.finishBrowserDownload(info: info, error: nil)
            } catch {
                await self?.finishBrowserDownload(info: nil, error: error.localizedDescription)
            }
        }
    }

    private func finishBrowserDownload(info: FfiBrowserInfo?, error: String?) {
        let wasSilent = isSilentBrowserDownload
        let runPreview = pendingPreviewAfterDownload
        let runCapture = pendingCaptureAfterDownload

        isDownloadingBrowser = false
        isSilentBrowserDownload = false
        pendingPreviewAfterDownload = false
        pendingCaptureAfterDownload = false

        if let error {
            autoDownloadFailed = true
            browserDownloadPhase = ""
            browserDownloadDetail = ""
            browserDownloadFraction = 0
            if !wasSilent || availableBrowsers.isEmpty {
                errorMessage = error
            } else {
                if runPreview {
                    loadUrlInPreview()
                }
                if runCapture {
                    startCapture()
                }
            }
            return
        }

        refreshBrowsers()
        if let info {
            if !wasSilent {
                selectBrowser(path: info.path)
            }
            statusText = "\(info.name) pronto"
        }
        browserDownloadPhase = ""
        browserDownloadDetail = ""
        browserDownloadFraction = 1

        if runPreview {
            loadUrlInPreview()
        }
        if runCapture {
            startCapture()
        }
    }

    var sessionSubtitle: String {
        if capturedUrls.count <= 1 {
            return lastCapturedUrl
        }
        return "\(capturedUrls.count) páginas"
    }

    var jobCount: Int {
        (selectedPresetIds.count + (windowDeviceEnabled ? 1 : 0) + (customEnabled ? 1 : 0)) * selectedThemes.count
    }

    var customResolved: FfiResolvedCustom {
        let w = UInt32(max(240, min(7680, customWidth)))
        let h = UInt32(max(240, min(7680, customHeight)))
        return engine.resolveCustomPreset(targetWidth: w, targetHeight: h)
    }

    var canCapture: Bool {
        !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && jobCount > 0
    }

    var progressFraction: Double {
        guard progressTotal > 0 else { return 0 }
        return min(1.0, max(0.0, Double(progressDone) / Double(progressTotal)))
    }

    var outputDisplayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = outputBaseDirectory.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    var scaleHint: String {
        switch scale {
        case 1: return "1× usa resolução padrão (arquivos menores)."
        case 3: return "3× é ideal para telas Super Retina e impressão."
        default: return "2× é o padrão de telas Retina."
        }
    }

    var primaryPresets: [FfiPreset] {
        Self.primaryDeviceIds.compactMap { id in presets.first { $0.id == id } }
    }

    var extraPresets: [FfiPreset] {
        let primarySet = Set(Self.primaryDeviceIds)
        return presets.filter { !primarySet.contains($0.id) }
    }

    var selectedExtraPresets: [FfiPreset] {
        extraPresets.filter { selectedPresetIds.contains($0.id) }
    }

    func preset(byId id: String) -> FfiPreset? {
        presets.first { $0.id == id }
    }

    func deviceLabel(for presetId: String) -> String {
        switch presetId {
        case "window": return "Janela"
        case "mobile-app": return "Mobile"
        case "tablet-app": return "Tablet"
        case "desktop-app": return "Desktop"
        case "custom": return "Personalizado"
        default: return preset(byId: presetId)?.label ?? presetId
        }
    }

    func setScale(_ newScale: UInt8) {
        let clamped = max(1, min(3, newScale))
        scale = clamped
        if let base = customRatio.baseSize1x {
            customWidth = max(240, min(7680, base.width * Int(clamped)))
            customHeight = max(240, min(7680, base.height * Int(clamped)))
        }
    }

    func selectCustomRatio(_ ratio: AspectRatioPreset) {
        customRatio = ratio
        customEnabled = true
        if let base = ratio.baseSize1x {
            customWidth = max(240, min(7680, base.width * Int(scale)))
            customHeight = max(240, min(7680, base.height * Int(scale)))
        }
    }

    func setCustomWidth(_ w: Int) {
        let clampedW = max(240, min(7680, w))
        customWidth = clampedW
        if let r = customRatio.ratioValue {
            customHeight = max(240, min(7680, Int((Double(clampedW) / r).rounded())))
        }
    }

    func setCustomHeight(_ h: Int) {
        let clampedH = max(240, min(7680, h))
        customHeight = clampedH
        if let r = customRatio.ratioValue {
            customWidth = max(240, min(7680, Int((Double(clampedH) * r).rounded())))
        }
    }

    func toggleWindowDevice() {
        if windowDeviceEnabled {
            let others = selectedPresetIds.count + (customEnabled ? 1 : 0)
            guard others > 0 else { return }
            windowDeviceEnabled = false
        } else {
            windowDeviceEnabled = true
        }
    }

    func toggleCustomDevice() {
        if customEnabled {
            let others = selectedPresetIds.count + (windowDeviceEnabled ? 1 : 0)
            guard others > 0 else { return }
            customEnabled = false
        } else {
            customEnabled = true
        }
    }

    func togglePreset(_ id: String) {
        if selectedPresetIds.contains(id) {
            let totalActive = selectedPresetIds.count + (windowDeviceEnabled ? 1 : 0) + (customEnabled ? 1 : 0)
            guard totalActive > 1 else { return }
            selectedPresetIds.remove(id)
        } else {
            selectedPresetIds.insert(id)
        }
    }

    func toggleExtraPreset(_ id: String) {
        togglePreset(id)
    }

    func selectPrimaryDevices() {
        selectedPresetIds = Set(Self.primaryDeviceIds)
    }

    func toggleTheme(_ theme: String) {
        if selectedThemes.contains(theme) {
            guard selectedThemes.count > 1 else { return }
            selectedThemes.remove(theme)
        } else {
            selectedThemes.insert(theme)
        }
    }

    func setBothThemes() {
        selectedThemes = ["light", "dark"]
    }

    func setPreviewTheme(_ theme: String) {
        previewTheme = theme
        if isLiveActive {
            engine.liveSetTheme(theme: theme)
        }
    }

    func selectWindowPreview() {
        previewPresetId = "window"
        let w = max(280, Int(windowViewportSize.width.rounded()))
        let h = max(240, Int(windowViewportSize.height.rounded()))
        previewCssSize = CGSize(width: w, height: h)
        if isLiveActive {
            engine.liveResize(width: UInt32(w), height: UInt32(h), mobile: w < 600 && h > w)
        }
    }

    func updateWindowCanvasSize(_ size: CGSize) {
        let w = max(280, Int(size.width.rounded()))
        let h = max(240, Int(size.height.rounded()))
        let prevW = Int(windowViewportSize.width.rounded())
        let prevH = Int(windowViewportSize.height.rounded())
        if abs(w - prevW) < 2 && abs(h - prevH) < 2 {
            return
        }
        windowViewportSize = CGSize(width: w, height: h)
        guard previewPresetId == "window" else { return }
        previewCssSize = CGSize(width: w, height: h)
        guard isLiveActive else { return }

        resizeDebounceTask?.cancel()
        let engineRef = self.engine
        resizeDebounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            engineRef.liveResize(width: UInt32(w), height: UInt32(h), mobile: w < 600 && h > w)
        }
    }

    func selectPreviewPreset(_ id: String) {
        previewPresetId = id
        guard let preset = preset(byId: id) else { return }
        previewCssSize = CGSize(width: Int(preset.width), height: Int(preset.height))
        if isLiveActive {
            engine.liveResize(width: preset.width, height: preset.height, mobile: preset.mobile)
        }
    }

    func selectCustomPreview() {
        let resolved = customResolved
        previewPresetId = "custom"
        previewCssSize = CGSize(width: Int(resolved.cssWidth), height: Int(resolved.cssHeight))
        if isLiveActive {
            engine.liveResize(width: resolved.cssWidth, height: resolved.cssHeight, mobile: resolved.mobile)
        }
    }

    func pasteAndGo() {
        guard let raw = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty
        else { return }
        isEditingAddress = false
        urlText = raw
        loadUrlInPreview()
    }

    func loadUrlInPreview() {
        let raw = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        errorMessage = nil

        if isLiveActive {
            statusText = "Carregando…"
            let engineRef = self.engine
            Task.detached { [weak self] in
                do {
                    try engineRef.liveNavigate(url: raw)
                    await MainActor.run { [weak self] in
                        self?.lastObservedLiveUrl = raw
                        self?.statusText = ""
                    }
                } catch {
                    engineRef.liveClose()
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.isLiveActive = false
                        self.lastObservedLiveUrl = ""
                        self.openLiveSession(url: raw)
                    }
                }
            }
            return
        }

        openLiveSession(url: raw)
    }

    private func openLiveSession(url raw: String) {
        if selectedBrowserPath.isEmpty && !hasManagedBrowser && !autoDownloadFailed {
            pendingPreviewAfterDownload = true
            if !isDownloadingBrowser {
                installManagedBrowser(silent: true)
            }
            return
        }

        let openWidth: UInt32
        let openHeight: UInt32
        let openMobile: Bool
        if previewPresetId == "window" {
            let w = max(280, Int(windowViewportSize.width.rounded()))
            let h = max(240, Int(windowViewportSize.height.rounded()))
            openWidth = UInt32(w)
            openHeight = UInt32(h)
            openMobile = w < 600 && h > w
        } else if previewPresetId == "custom" {
            let resolved = customResolved
            openWidth = resolved.cssWidth
            openHeight = resolved.cssHeight
            openMobile = resolved.mobile
        } else if let preset = preset(byId: previewPresetId) ?? presets.first {
            openWidth = preset.width
            openHeight = preset.height
            openMobile = preset.mobile
        } else {
            return
        }
        previewCssSize = CGSize(width: Int(openWidth), height: Int(openHeight))
        let theme = previewTheme
        isOpeningLive = true
        lastObservedLiveUrl = raw
        statusText = "Abrindo preview…"

        let bridge = FrameCallbackBridge { [weak self] frame in
            let jpegData = frame.jpegData
            guard let source = CGImageSourceCreateWithData(jpegData as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                return
            }
            let w = CGFloat(frame.cssWidth)
            let h = CGFloat(frame.cssHeight)
            let currentUrl = frame.currentUrl
            let back = frame.canGoBack
            let forward = frame.canGoForward
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.previewImage = cgImage
                self.previewCssSize = CGSize(width: w, height: h)
                self.lastLiveFrameJpeg = jpegData
                if self.canGoBack != back { self.canGoBack = back }
                if self.canGoForward != forward { self.canGoForward = forward }
                if !currentUrl.isEmpty,
                   currentUrl != "about:blank",
                   currentUrl != self.lastObservedLiveUrl {
                    self.lastObservedLiveUrl = currentUrl
                    if !self.isEditingAddress {
                        self.urlText = currentUrl
                    }
                    self.schedulePageColorRefresh()
                }
                if self.isRecordingFlow {
                    self.ingestRecordedFrame(jpegData: jpegData, cssSize: CGSize(width: w, height: h), currentUrl: currentUrl)
                }
            }
        }

        let engineRef = self.engine
        Task.detached { [weak self] in
            do {
                try engineRef.liveOpen(
                    url: raw,
                    width: openWidth,
                    height: openHeight,
                    mobile: openMobile,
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
            schedulePageColorRefresh()
        }
    }

    private func schedulePageColorRefresh() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, self.isLiveActive else { return }
            self.refreshPagePrimaryColors()
        }
    }

    func refreshPagePrimaryColors() {
        guard isLiveActive else { return }
        let engineRef = self.engine
        let snapshotImage = self.previewImage
        Task.detached { [weak self] in
            let domColors = engineRef.liveExtractPrimaryColors()
            let result = PointerColorUtils.extractPrimaryColors(from: snapshotImage, domColors: domColors)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.pagePrimaryColors = result.colors
                self.hasExtractedPageColors = result.fromPage
            }
        }
    }

    func closeLiveSession() {
        if isRecordingFlow {
            stopFlowRecording()
        } else {
            syncCameraPreviewState()
        }
        engine.liveClose()
        isLiveActive = false
        isOpeningLive = false
        canGoBack = false
        canGoForward = false
        lastObservedLiveUrl = ""
        lastLiveFrameJpeg = nil
        previewImage = nil
        pagePrimaryColors = PointerColorUtils.curatedSwatches
        hasExtractedPageColors = false
        statusText = ""
        refreshLocalhostServices()
    }

    // MARK: - Gravação de Fluxo (Telas + GIF + Ponteiro Vetorial)

    private func recordingTimestamp() -> TimeInterval {
        max(0, ProcessInfo.processInfo.systemUptime - recordingStartUptime)
    }

    func startFlowRecording() {
        guard isLiveActive, !isRecordingFlow else { return }
        errorMessage = nil

        recordingStartUptime = ProcessInfo.processInfo.systemUptime
        recordingStartedAtDate = Date()
        recordingElapsed = 0
        recPageFrames.removeAll(keepingCapacity: true)
        recCameraFrames.removeAll(keepingCapacity: true)
        recCursorSamples.removeAll(keepingCapacity: true)
        recClickEvents.removeAll(keepingCapacity: true)
        recSteps.removeAll(keepingCapacity: true)
        lastRecordedFrameTime = -1
        lastRecordedCursorTime = -1
        let startUrl = lastObservedLiveUrl.isEmpty ? urlText : lastObservedLiveUrl
        lastRecordedNavUrl = startUrl
        lastRecordedNavStepTime = 0

        if let jpeg = lastLiveFrameJpeg {
            recPageFrames.append(RecordedPageFrame(timestamp: 0, jpegData: jpeg, cssSize: previewCssSize))
            lastRecordedFrameTime = 0
            recSteps.append(
                RecordedFlowStep(
                    id: UUID(),
                    title: "Início",
                    url: startUrl,
                    timestamp: 0,
                    kind: .initial,
                    clickCssPoint: nil,
                    selector: nil,
                    jpegData: jpeg,
                    cssSize: previewCssSize,
                    isIncluded: true
                )
            )
        }
        recordedStepsCount = recSteps.count
        toolbarActionMode = .record
        isRecordingFlow = true
        micWarning = nil
        micInputLevel = 0
        isAudioRecordingActive = false
        isRecordingMicMuted = false
        cameraWarning = nil
        refreshPagePrimaryColors()

        // Ajusta resolução real do screencast para a qualidade escolhida (ex: 2x Retina).
        engine.liveSetScreencastQuality(
            scale: recordingQuality.scale,
            jpegQuality: recordingQuality.jpegQuality
        )

        if !selectedCameraId.isEmpty {
            if cameraRecorder != nil {
                isWebcamActive = true
            } else {
                startWebcamCapture(deviceId: selectedCameraId, forRecording: true)
            }
        } else {
            isWebcamActive = false
            liveWebcamImage = nil
        }

        if !selectedMicId.isEmpty {
            let deviceId = selectedMicId
            let audioURL = sessionDirectory.appendingPathComponent("flow-audio-\(UUID().uuidString).m4a")
            Task { @MainActor [weak self] in
                let granted = await FlowAudioRecorder.requestPermission()
                guard let self, self.isRecordingFlow else { return }
                guard granted else {
                    self.micWarning = FlowAudioError.permissionDenied.localizedDescription
                    return
                }
                let recorder = FlowAudioRecorder()
                do {
                    try recorder.start(deviceId: deviceId, outputURL: audioURL) { [weak self] level in
                        Task { @MainActor [weak self] in
                            self?.micInputLevel = level
                        }
                    }
                    self.audioRecorder = recorder
                    self.isAudioRecordingActive = true
                } catch {
                    self.micWarning = error.localizedDescription
                }
            }
        }

        recordingTimerTask?.cancel()
        recordingTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, self.isRecordingFlow else { return }
                self.recordingElapsed = self.recordingTimestamp()
            }
        }
    }

    private func ingestRecordedFrame(jpegData: Data, cssSize: CGSize, currentUrl: String) {
        let t = recordingTimestamp()
        let minInterval = recordingQuality.minFrameInterval
        let maxFrames = recordingQuality.maxBufferedFrames
        if t - lastRecordedFrameTime >= minInterval && recPageFrames.count < maxFrames {
            recPageFrames.append(RecordedPageFrame(timestamp: t, jpegData: jpegData, cssSize: cssSize))
            lastRecordedFrameTime = t
        }

        if !currentUrl.isEmpty && currentUrl != "about:blank" && currentUrl != lastRecordedNavUrl {
            let prevUrl = lastRecordedNavUrl
            lastRecordedNavUrl = currentUrl
            if t - lastRecordedNavStepTime >= 0.45 && currentUrl != prevUrl {
                lastRecordedNavStepTime = t
                let stepTitle = Self.routeTitle(for: currentUrl)
                recSteps.append(
                    RecordedFlowStep(
                        id: UUID(),
                        title: stepTitle,
                        url: currentUrl,
                        timestamp: t,
                        kind: .navigation,
                        clickCssPoint: nil,
                        selector: nil,
                        jpegData: jpegData,
                        cssSize: cssSize,
                        isIncluded: true
                    )
                )
                recordedStepsCount = recSteps.count
            }
        }
    }

    func recordCursorSample(cssPoint: CGPoint, isVisible: Bool, isPressed: Bool) {
        guard isRecordingFlow else { return }
        let t = recordingTimestamp()
        if isVisible && !isPressed && t - lastRecordedCursorTime < 0.032 {
            return
        }
        lastRecordedCursorTime = t
        recCursorSamples.append(
            RecordedCursorSample(
                timestamp: t,
                cssPoint: cssPoint,
                isVisible: isVisible,
                isPressed: isPressed
            )
        )
    }

    func recordFlowClick(cssPoint: CGPoint) {
        guard isRecordingFlow else { return }
        let t = recordingTimestamp()
        recClickEvents.append(RecordedClickEvent(timestamp: t, cssPoint: cssPoint))
        recCursorSamples.append(
            RecordedCursorSample(timestamp: t, cssPoint: cssPoint, isVisible: true, isPressed: true)
        )

        guard let jpeg = lastLiveFrameJpeg else { return }
        let stepId = UUID()
        let currentUrl = lastObservedLiveUrl.isEmpty ? urlText : lastObservedLiveUrl
        let stepIndex = recSteps.count + 1
        recSteps.append(
            RecordedFlowStep(
                id: stepId,
                title: "Clique \(stepIndex)",
                url: currentUrl,
                timestamp: t,
                kind: .click,
                clickCssPoint: cssPoint,
                selector: nil,
                jpegData: jpeg,
                cssSize: previewCssSize,
                isIncluded: true
            )
        )
        recordedStepsCount = recSteps.count

        // Inspeciona o elemento clicado em background para nomear o passo e salvar o seletor.
        let engineRef = self.engine
        let x = Double(cssPoint.x)
        let y = Double(cssPoint.y)
        Task.detached { [weak self] in
            guard let info = engineRef.liveInspectPoint(x: x, y: y) else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                let cleanLabel = info.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let title = cleanLabel.isEmpty ? nil : "Clique em \"\(cleanLabel)\""
                self.updateStepMetadata(id: stepId, title: title, selector: info.selector)
            }
        }

        // Atualiza o thumbnail ~280ms após o clique para capturar o modal/estado resultante.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            guard let self, let settled = self.lastLiveFrameJpeg else { return }
            self.updateStepFrame(id: stepId, jpegData: settled)
        }
    }

    func markManualFlowStep() {
        guard isRecordingFlow, let jpeg = lastLiveFrameJpeg else { return }
        let t = recordingTimestamp()
        let currentUrl = lastObservedLiveUrl.isEmpty ? urlText : lastObservedLiveUrl
        let num = recSteps.count + 1
        recSteps.append(
            RecordedFlowStep(
                id: UUID(),
                title: "Tela \(num)",
                url: currentUrl,
                timestamp: t,
                kind: .manual,
                clickCssPoint: nil,
                selector: nil,
                jpegData: jpeg,
                cssSize: previewCssSize,
                isIncluded: true
            )
        )
        recordedStepsCount = recSteps.count
    }

    private func startWebcamCapture(deviceId: String, forRecording: Bool) {
        guard cameraRecorder == nil else {
            if forRecording { isWebcamActive = true }
            return
        }
        cameraWarning = nil
        Task { @MainActor [weak self] in
            let granted = await FlowCameraRecorder.requestPermission()
            guard let self else { return }
            let stillWants = (self.toolbarActionMode == .record && !self.selectedCameraId.isEmpty && !self.showFlowReviewSheet)
                || (self.isRecordingFlow && forRecording)
            guard stillWants else { return }
            guard granted else {
                self.cameraWarning = FlowCameraError.permissionDenied.localizedDescription
                return
            }
            guard self.cameraRecorder == nil else {
                if self.isRecordingFlow { self.isWebcamActive = true }
                return
            }
            let recorder = FlowCameraRecorder()
            do {
                try recorder.start(
                    deviceId: deviceId,
                    removeBackground: self.webcamConfig.shape == .cutout
                ) { [weak self] image, jpegData in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let allowStandby = self.toolbarActionMode == .record && !self.showFlowReviewSheet && !self.selectedCameraId.isEmpty
                        guard allowStandby || (self.isRecordingFlow && self.isWebcamActive) else { return }
                        self.liveWebcamImage = image
                        if self.isRecordingFlow && self.isWebcamActive && self.recCameraFrames.count < 1200 {
                            let t = self.recordingTimestamp()
                            self.recCameraFrames.append(RecordedCameraFrame(timestamp: t, jpegData: jpegData))
                        }
                    }
                }
                self.cameraRecorder = recorder
                self.isWebcamActive = self.isRecordingFlow ? true : !self.selectedCameraId.isEmpty
            } catch {
                self.cameraWarning = error.localizedDescription
            }
        }
    }

    func toggleRecordingWebcam() {
        guard isRecordingFlow else { return }
        if isWebcamActive {
            cameraRecorder?.stop()
            cameraRecorder = nil
            isWebcamActive = false
            liveWebcamImage = nil
        } else {
            isWebcamActive = true
            let deviceId = selectedCameraId.isEmpty ? "default" : selectedCameraId
            startWebcamCapture(deviceId: deviceId, forRecording: true)
        }
    }

    func toggleRecordingMicMute() {
        guard isRecordingFlow, let recorder = audioRecorder else { return }
        isRecordingMicMuted.toggle()
        recorder.setMuted(isRecordingMicMuted)
        isAudioRecordingActive = !isRecordingMicMuted
        if isRecordingMicMuted {
            micInputLevel = 0
        }
    }

    func stopFlowRecording() {
        guard isRecordingFlow else { return }
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        let duration = max(0.3, recordingTimestamp())
        isRecordingFlow = false
        isAudioRecordingActive = false
        isRecordingMicMuted = false
        isWebcamActive = false
        liveWebcamImage = nil
        micInputLevel = 0
        recordingElapsed = duration

        if let cam = cameraRecorder {
            cam.stop()
            cameraRecorder = nil
        }

        // Restaura preview ao vivo leve após finalizar a gravação.
        if isLiveActive {
            engine.liveSetScreencastQuality(scale: 1.0, jpegQuality: 82)
        }

        if let jpeg = lastLiveFrameJpeg, recPageFrames.isEmpty {
            recPageFrames.append(RecordedPageFrame(timestamp: 0, jpegData: jpeg, cssSize: previewCssSize))
        }

        let startedAt = recordingStartedAtDate
        let cssSize = previewCssSize
        let baseUrl = lastObservedLiveUrl.isEmpty ? urlText : lastObservedLiveUrl
        let theme = previewTheme
        let presetId = previewPresetId
        let colors = pagePrimaryColors
        let frames = recPageFrames
        let camFrames = recCameraFrames
        let cursors = recCursorSamples
        let clicks = recClickEvents
        let steps = recSteps
        let recorder = audioRecorder
        audioRecorder = nil

        if let recorder {
            Task { @MainActor [weak self] in
                let savedAudioURL = await recorder.stop()
                guard let self else { return }
                let session = RecordedFlowSession(
                    startedAt: startedAt,
                    duration: duration,
                    cssSize: cssSize,
                    baseUrl: baseUrl,
                    theme: theme,
                    presetId: presetId,
                    pageColors: colors,
                    audioURL: savedAudioURL,
                    transcript: [],
                    pageFrames: frames,
                    cameraFrames: camFrames,
                    cursorSamples: cursors,
                    clickEvents: clicks,
                    steps: steps
                )
                self.lastRecordedFlow = session
                self.showFlowReviewSheet = true
            }
        } else {
            let session = RecordedFlowSession(
                startedAt: startedAt,
                duration: duration,
                cssSize: cssSize,
                baseUrl: baseUrl,
                theme: theme,
                presetId: presetId,
                pageColors: colors,
                audioURL: nil,
                transcript: [],
                pageFrames: frames,
                cameraFrames: camFrames,
                cursorSamples: cursors,
                clickEvents: clicks,
                steps: steps
            )
            lastRecordedFlow = session
            showFlowReviewSheet = true
        }
    }

    func updateRecordedTranscript(_ segments: [TranscriptSegment]) {
        guard var flow = lastRecordedFlow else { return }
        flow.transcript = segments
        lastRecordedFlow = flow
    }

    private func updateStepMetadata(id: UUID, title: String?, selector: String?) {
        if let idx = recSteps.firstIndex(where: { $0.id == id }) {
            if let title { recSteps[idx].title = title }
            if let selector { recSteps[idx].selector = selector }
        }
        if var flow = lastRecordedFlow, let idx = flow.steps.firstIndex(where: { $0.id == id }) {
            if let title { flow.steps[idx].title = title }
            if let selector { flow.steps[idx].selector = selector }
            lastRecordedFlow = flow
        }
    }

    private func updateStepFrame(id: UUID, jpegData: Data) {
        if let idx = recSteps.firstIndex(where: { $0.id == id }) {
            recSteps[idx].jpegData = jpegData
        }
        if var flow = lastRecordedFlow, let idx = flow.steps.firstIndex(where: { $0.id == id }) {
            flow.steps[idx].jpegData = jpegData
            lastRecordedFlow = flow
        }
    }

    private static func routeTitle(for rawUrl: String) -> String {
        guard let url = URL(string: rawUrl) else { return "Navegação" }
        let path = url.path
        if path.isEmpty || path == "/" {
            return url.host ?? "Início"
        }
        return path
    }

    func addFlowStepsToGallery(
        steps: [RecordedFlowStep],
        includePointer: Bool,
        pointerConfig: PointerConfig
    ) {
        let included = steps.filter(\.isIncluded)
        guard !included.isEmpty else { return }
        let baseUrl = lastRecordedFlow?.baseUrl ?? urlText
        guard let runDir = makeRunDirectory(for: baseUrl) else {
            errorMessage = "Não foi possível criar a pasta da sessão para os prints do fluxo."
            return
        }
        lastRunDirectory = runDir

        let theme = lastRecordedFlow?.theme ?? previewTheme
        let presetId = lastRecordedFlow?.presetId ?? previewPresetId
        let scaleValue = scale
        let capturedUrl = baseUrl

        Task.detached { [weak self] in
            var created: [StudioShot] = []
            for (idx, step) in included.enumerated() {
                let slug = FlowExporter.slugify(step.title)
                let filename = String(format: "%02d-%@.png", idx + 1, slug)
                let thumbName = String(format: "%02d-%@.thumb.jpg", idx + 1, slug)
                let outURL = runDir.appendingPathComponent(filename)
                let thumbURL = runDir.appendingPathComponent(thumbName)
                if let result = try? FlowExporter.writeStepPNG(
                    step: step,
                    includePointer: includePointer,
                    pointerConfig: pointerConfig,
                    outputURL: outURL,
                    thumbURL: thumbURL
                ) {
                    created.append(
                        StudioShot(
                            filename: filename,
                            filePath: outURL.path,
                            thumbnailPath: thumbURL.path,
                            mime: "image/png",
                            presetId: presetId,
                            theme: theme,
                            scale: scaleValue,
                            cssWidth: UInt32(max(1, Int(step.cssSize.width.rounded()))),
                            cssHeight: UInt32(max(1, Int(step.cssSize.height.rounded()))),
                            pixelWidth: UInt32(max(1, result.pixelWidth)),
                            pixelHeight: UInt32(max(1, result.pixelHeight)),
                            bytesLen: result.bytesLen,
                            elapsedMs: 0
                        )
                    )
                }
            }

            let finalShots = created
            await MainActor.run { [weak self] in
                guard let self else { return }
                if !finalShots.isEmpty {
                    self.shots.append(contentsOf: finalShots)
                    self.lastCapturedUrl = capturedUrl
                    if !capturedUrl.isEmpty && !self.capturedUrls.contains(capturedUrl) {
                        self.capturedUrls.append(capturedUrl)
                    }
                    self.hasUnsavedShots = true
                    self.showFlowReviewSheet = false
                    self.showCapturesOverlay = true
                }
            }
        }
    }

    func saveFlowStepsToFolder(
        steps: [RecordedFlowStep],
        includePointer: Bool,
        pointerConfig: PointerConfig
    ) {
        let included = steps.filter(\.isIncluded)
        guard !included.isEmpty else { return }

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Salvar prints"
        panel.message = "Escolha a pasta onde salvar as telas do fluxo"
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        Task.detached { [weak self] in
            var savedCount = 0
            for (idx, step) in included.enumerated() {
                let slug = FlowExporter.slugify(step.title)
                let filename = String(format: "%02d-%@.png", idx + 1, slug)
                let outURL = folder.appendingPathComponent(filename)
                if (try? FlowExporter.writeStepPNG(
                    step: step,
                    includePointer: includePointer,
                    pointerConfig: pointerConfig,
                    outputURL: outURL,
                    thumbURL: nil
                )) != nil {
                    savedCount += 1
                }
            }
            let count = savedCount
            await MainActor.run { [weak self] in
                guard let self else { return }
                if count > 0 {
                    self.statusText = "\(count) telas salvas"
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                }
            }
        }
    }

    func reloadPreview() {
        engine.liveReload()
    }

    func goBack() { engine.liveGoBack() }
    func goForward() { engine.liveGoForward() }

    private func makeRunDirectory(for rawUrl: String) -> URL? {
        runCounter += 1
        let slug: String
        if let parsed = URL(string: rawUrl.contains("://") ? rawUrl : "https://\(rawUrl)"),
           let host = parsed.host, !host.isEmpty {
            slug = host
                .replacingOccurrences(of: "www.", with: "")
                .replacingOccurrences(of: ".", with: "-")
        } else {
            slug = "captura"
        }

        let runName = String(format: "run-%03d_%@", runCounter, slug)
        let runDir = sessionDirectory.appendingPathComponent(runName, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: runDir, withIntermediateDirectories: true)
            return runDir
        } catch {
            return nil
        }
    }

    func startCapture() {
        guard !isBusy, canCapture else { return }
        if selectedBrowserPath.isEmpty && !hasManagedBrowser && !autoDownloadFailed {
            pendingCaptureAfterDownload = true
            if !isDownloadingBrowser {
                installManagedBrowser(silent: true)
            }
            return
        }
        let rawUrl = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        errorMessage = nil
        savedAllFeedback = false
        lastCapturedUrl = rawUrl
        if !capturedUrls.contains(rawUrl) {
            capturedUrls.append(rawUrl)
        }
        isBusy = true
        progressDone = 0
        progressTotal = jobCount
        statusText = "Iniciando…"

        let runDir = makeRunDirectory(for: rawUrl)
        lastRunDirectory = runDir

        let orderedPresetIds = presets
            .map(\.id)
            .filter { selectedPresetIds.contains($0) }
        let orderedThemes = ["light", "dark"].filter { selectedThemes.contains($0) }

        var customList: [FfiCustomPreset] = []
        if windowDeviceEnabled {
            customList.append(
                FfiCustomPreset(
                    id: "window",
                    label: "Janela",
                    targetWidth: UInt32(max(280, Int(windowViewportSize.width.rounded()))),
                    targetHeight: UInt32(max(240, Int(windowViewportSize.height.rounded()))),
                    preserveCssViewport: true
                )
            )
        }
        if customEnabled {
            customList.append(
                FfiCustomPreset(
                    id: "custom",
                    label: "Personalizado",
                    targetWidth: UInt32(max(240, min(7680, customWidth))),
                    targetHeight: UInt32(max(240, min(7680, customHeight))),
                    preserveCssViewport: false
                )
            )
        }

        let req = FfiCaptureRequest(
            url: rawUrl,
            presetIds: orderedPresetIds,
            customPresets: customList,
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
            outputDir: runDir?.path,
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
        pendingRouteQueue.removeAll()
        isMultiRouteCapture = false
        guard let jobId = activeJobId else { return }
        engine.cancelBatch(jobId: jobId)
        statusText = "Cancelando…"
    }

    func openRouteCrawlSheet() {
        let current = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !current.isEmpty {
            crawlUrlText = current
        }
        crawlError = nil
        showRouteCrawlSheet = true
    }

    func startRouteCrawl() {
        let rawUrl = crawlUrlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawUrl.isEmpty, !isCrawlingRoutes else { return }
        crawlError = nil
        discoveredRoutes = []
        selectedRouteUrls = []
        isCrawlingRoutes = true
        crawlStatusText = "Iniciando mapeamento…"

        let req = FfiRouteCrawlRequest(
            url: rawUrl,
            maxDepth: crawlMaxDepth,
            maxRoutes: UInt32(max(1, min(60, crawlMaxRoutes))),
            includeSitemap: true,
            cookieHeader: cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines),
            inheritLiveCookies: isLiveActive
        )

        let bridge = RouteCrawlCallbackBridge { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleRouteCrawlEvent(event)
            }
        }

        activeCrawlJobId = engine.startRouteCrawl(request: req, listener: bridge)
    }

    func cancelRouteCrawl() {
        guard let jobId = activeCrawlJobId else { return }
        engine.cancelBatch(jobId: jobId)
        crawlStatusText = "Cancelando mapeamento…"
    }

    private func handleRouteCrawlEvent(_ event: FfiRouteCrawlEvent) {
        switch event {
        case .progress(let visited, let discovered, let currentPath):
            crawlStatusText = "Visitando \(currentPath) (\(visited) visitadas, \(discovered) encontradas)"
        case .routeFound(let route):
            if !discoveredRoutes.contains(where: { $0.url == route.url }) {
                discoveredRoutes.append(route)
                selectedRouteUrls.insert(route.url)
            }
        case .done(let routes, let elapsedMs):
            isCrawlingRoutes = false
            activeCrawlJobId = nil
            discoveredRoutes = routes
            selectedRouteUrls = Set(routes.map(\.url))
            crawlStatusText = String(format: "%d rota(s) encontrada(s) em %.1fs", routes.count, Double(elapsedMs) / 1000.0)
        case .cancelled(let routes):
            isCrawlingRoutes = false
            activeCrawlJobId = nil
            discoveredRoutes = routes
            selectedRouteUrls = Set(routes.map(\.url))
            crawlStatusText = "Mapeamento cancelado (\(routes.count) rotas)"
        case .error(let error):
            isCrawlingRoutes = false
            activeCrawlJobId = nil
            crawlError = error
            crawlStatusText = ""
        }
    }

    func toggleRouteSelection(_ url: String) {
        if selectedRouteUrls.contains(url) {
            selectedRouteUrls.remove(url)
        } else {
            selectedRouteUrls.insert(url)
        }
    }

    func selectAllRoutes() {
        selectedRouteUrls = Set(discoveredRoutes.map(\.url))
    }

    func selectMenuRoutesOnly() {
        selectedRouteUrls = Set(
            discoveredRoutes
                .filter { $0.source == "root" || $0.source == "nav" }
                .map(\.url)
        )
    }

    func deselectAllRoutes() {
        selectedRouteUrls.removeAll()
    }

    func startMultiRouteCapture() {
        let queue = discoveredRoutes
            .map(\.url)
            .filter { selectedRouteUrls.contains($0) }
        guard !queue.isEmpty, jobCount > 0, !isBusy else { return }

        pendingRouteQueue = queue
        isMultiRouteCapture = true
        multiRouteTotalJobs = queue.count * jobCount
        multiRouteCompletedBase = 0
        errorMessage = nil
        savedAllFeedback = false
        isBusy = true
        progressDone = 0
        progressTotal = multiRouteTotalJobs
        startNextQueuedRoute()
    }

    private func startNextQueuedRoute() {
        guard !pendingRouteQueue.isEmpty else {
            isBusy = false
            isMultiRouteCapture = false
            activeJobId = nil
            statusText = "\(multiRouteCompletedBase) print(s) concluídos em lote"
            return
        }

        let targetUrl = pendingRouteQueue.removeFirst()
        lastCapturedUrl = targetUrl
        if !capturedUrls.contains(targetUrl) {
            capturedUrls.append(targetUrl)
        }

        let runDir = makeRunDirectory(for: targetUrl)
        lastRunDirectory = runDir
        let orderedPresetIds = presets
            .map(\.id)
            .filter { selectedPresetIds.contains($0) }
        let orderedThemes = ["light", "dark"].filter { selectedThemes.contains($0) }

        var customList: [FfiCustomPreset] = []
        if windowDeviceEnabled {
            customList.append(
                FfiCustomPreset(
                    id: "window",
                    label: "Janela",
                    targetWidth: UInt32(max(280, Int(windowViewportSize.width.rounded()))),
                    targetHeight: UInt32(max(240, Int(windowViewportSize.height.rounded()))),
                    preserveCssViewport: true
                )
            )
        }
        if customEnabled {
            customList.append(
                FfiCustomPreset(
                    id: "custom",
                    label: "Personalizado",
                    targetWidth: UInt32(max(240, min(7680, customWidth))),
                    targetHeight: UInt32(max(240, min(7680, customHeight))),
                    preserveCssViewport: false
                )
            )
        }

        let req = FfiCaptureRequest(
            url: targetUrl,
            presetIds: orderedPresetIds,
            customPresets: customList,
            themes: orderedThemes,
            scale: scale,
            waitMs: 400,
            fullPage: fullPage,
            openSelector: nil,
            cookieHeader: cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines),
            format: format,
            optimizePng: optimizePng,
            concurrency: UInt32(concurrency),
            outputDir: runDir?.path,
            inheritLiveCookies: isLiveActive
        )

        let listener = CaptureCallbackBridge { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleCaptureEvent(event)
            }
        }

        statusText = targetUrl
        activeJobId = engine.startBatch(request: req, listener: listener)
    }

    func removeShot(_ shot: StudioShot) {
        shots.removeAll { $0.id == shot.id }
        try? FileManager.default.removeItem(at: shot.fileURL)
        try? FileManager.default.removeItem(at: shot.thumbURL)
        if shots.isEmpty {
            hasUnsavedShots = false
            showCapturesOverlay = false
        }
    }

    func clearShots() {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: sessionDirectory, includingPropertiesForKeys: nil) {
            for item in items {
                try? fm.removeItem(at: item)
            }
        }
        shots = []
        capturedUrls = []
        lastCapturedUrl = ""
        lastRunDirectory = nil
        hasUnsavedShots = false
        showCapturesOverlay = false
        savedAllFeedback = false
        statusText = ""
    }

    func inspectLatestShot() {
        guard let last = shots.last else { return }
        quickLookURL = last.fileURL
    }

    private func handleCaptureEvent(_ event: FfiCaptureEvent) {
        switch event {
        case .start(let total, let engineName):
            if isMultiRouteCapture {
                progressTotal = multiRouteTotalJobs
            } else {
                progressTotal = Int(total)
                progressDone = 0
            }
            statusText = engineName
        case .progress(_, let total, let done, _, _, let label):
            if isMultiRouteCapture {
                progressTotal = multiRouteTotalJobs
                progressDone = multiRouteCompletedBase + Int(done)
            } else {
                progressTotal = Int(total)
                progressDone = Int(done)
            }
            statusText = label
        case .shot(_, let total, let done, _, _, let label, let shot):
            if isMultiRouteCapture {
                progressTotal = multiRouteTotalJobs
                progressDone = multiRouteCompletedBase + Int(done)
            } else {
                progressTotal = Int(total)
                progressDone = Int(done)
            }
            statusText = label
            hasUnsavedShots = true
            savedAllFeedback = false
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
        case .done(_, let done, let elapsedMs, _, let outputDir):
            activeJobId = nil
            if !outputDir.isEmpty {
                lastRunDirectory = URL(fileURLWithPath: outputDir, isDirectory: true)
            }
            if isMultiRouteCapture {
                multiRouteCompletedBase += Int(done)
                progressDone = multiRouteCompletedBase
                if !pendingRouteQueue.isEmpty {
                    startNextQueuedRoute()
                    return
                }
                isBusy = false
                isMultiRouteCapture = false
                statusText = "\(multiRouteCompletedBase) print(s) concluídos em lote"
            } else {
                isBusy = false
                progressDone = Int(done)
                statusText = String(format: "%d print(s) em %.2fs", done, Double(elapsedMs) / 1000.0)
            }
        case .cancelled(let done, let total):
            let wasMulti = isMultiRouteCapture
            let doneCount = wasMulti ? multiRouteCompletedBase + Int(done) : Int(done)
            let totalCount = wasMulti ? multiRouteTotalJobs : Int(total)
            pendingRouteQueue.removeAll()
            isMultiRouteCapture = false
            isBusy = false
            activeJobId = nil
            statusText = "Cancelado (\(doneCount)/\(totalCount))"
        case .error(let error):
            pendingRouteQueue.removeAll()
            isMultiRouteCapture = false
            isBusy = false
            activeJobId = nil
            errorMessage = error
            statusText = ""
        }
    }

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Selecionar"
        panel.message = "Escolha onde as capturas serão salvas."
        panel.directoryURL = outputBaseDirectory
        guard panel.runModal() == .OK, let url = panel.url else { return }
        outputBaseDirectory = url
        UserDefaults.standard.set(url.path, forKey: Self.outputDirDefaultsKey)
    }

    func openOutputFolder() {
        let target = shots.isEmpty ? outputBaseDirectory : sessionDirectory
        if !FileManager.default.fileExists(atPath: target.path) {
            try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        }
        NSWorkspace.shared.open(target)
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

    @discardableResult
    func saveAllToFolder() -> Bool {
        guard !shots.isEmpty else { return false }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Salvar"
        panel.message = "Escolha a pasta para salvar as \(shots.count) capturas da sessão."
        panel.directoryURL = outputBaseDirectory
        guard panel.runModal() == .OK, let destDir = panel.url else { return false }

        let fm = FileManager.default
        var used: [String: Int] = [:]
        var copied = 0
        do {
            try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
            for shot in shots {
                let count = (used[shot.filename] ?? 0) + 1
                used[shot.filename] = count
                let finalName: String
                if count == 1 {
                    finalName = shot.filename
                } else if let dot = shot.filename.lastIndex(of: ".") {
                    finalName = "\(shot.filename[..<dot])_\(count)\(shot.filename[dot...])"
                } else {
                    finalName = "\(shot.filename)_\(count)"
                }
                let target = destDir.appendingPathComponent(finalName)
                if fm.fileExists(atPath: target.path) {
                    try fm.removeItem(at: target)
                }
                try fm.copyItem(at: shot.fileURL, to: target)
                copied += 1
            }
            outputBaseDirectory = destDir
            UserDefaults.standard.set(destDir.path, forKey: Self.outputDirDefaultsKey)
            hasUnsavedShots = false
            savedAllFeedback = true
            statusText = "\(copied) captura(s) salva(s) em \(outputDisplayPath)"
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.savedAllFeedback = false
            }
            NSWorkspace.shared.open(destDir)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func exportAllZip() -> Bool {
        guard !shots.isEmpty else { return false }
        if shots.count == 1 {
            saveSingleShot(shots[0])
            return true
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "capturas.zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let dest = panel.url else { return false }

        let entries = shots.map { FfiZipEntry(filename: $0.filename, filePath: $0.filePath) }
        do {
            let size = try engine.exportZip(entries: entries, destPath: dest.path)
            let kb = Double(size) / 1024.0
            statusText = String(format: "ZIP salvo (%.1f KB)", kb)
            hasUnsavedShots = false
            savedAllFeedback = true
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.savedAllFeedback = false
            }
            NSWorkspace.shared.activateFileViewerSelecting([dest])
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func cleanupSessionFiles() {
        engine.liveClose()
        try? FileManager.default.removeItem(at: sessionDirectory)
    }

    func confirmCloseAndSaveIfNeeded(for window: NSWindow?) -> Bool {
        if alreadyConfirmedClose {
            return true
        }
        if !hasUnsavedShots || shots.isEmpty {
            cleanupSessionFiles()
            alreadyConfirmedClose = true
            return true
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = shots.count == 1
            ? "Deseja salvar a captura antes de sair?"
            : "Deseja salvar as \(shots.count) capturas antes de sair?"
        alert.informativeText = "Se você sair sem salvar, as capturas desta sessão serão apagadas."
        alert.addButton(withTitle: "Salvar em pasta…")
        let discardButton = alert.addButton(withTitle: "Sair sem salvar")
        discardButton.hasDestructiveAction = true
        alert.addButton(withTitle: "Cancelar")

        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            if saveAllToFolder() {
                cleanupSessionFiles()
                alreadyConfirmedClose = true
                return true
            }
            return false
        case .alertSecondButtonReturn:
            cleanupSessionFiles()
            alreadyConfirmedClose = true
            return true
        default:
            return false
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
