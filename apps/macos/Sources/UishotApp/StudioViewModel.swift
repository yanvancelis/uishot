import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Observation
import QuickAccessKit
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

enum CaptureTimerDelay: Int, CaseIterable, Identifiable {
    case off = 0
    case three = 3
    case five = 5
    case ten = 10

    var id: Int { rawValue }

    var shortLabel: String {
        self == .off ? "Off" : "\(rawValue)s"
    }

    var menuLabel: String {
        self == .off ? "Desligado" : "\(rawValue) segundos"
    }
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

struct StudioShot: Identifiable, Hashable, Sendable {
    let id: UUID
    let createdAt: Date
    var customName: String?
    var filename: String
    var filePath: String
    var thumbnailPath: String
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

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        customName: String? = nil,
        filename: String,
        filePath: String,
        thumbnailPath: String,
        mime: String,
        presetId: String,
        theme: String,
        scale: UInt8,
        cssWidth: UInt32,
        cssHeight: UInt32,
        pixelWidth: UInt32,
        pixelHeight: UInt32,
        bytesLen: UInt64,
        elapsedMs: UInt64
    ) {
        self.id = id
        self.createdAt = createdAt
        self.customName = customName
        self.filename = filename
        self.filePath = filePath
        self.thumbnailPath = thumbnailPath
        self.mime = mime
        self.presetId = presetId
        self.theme = theme
        self.scale = scale
        self.cssWidth = cssWidth
        self.cssHeight = cssHeight
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.bytesLen = bytesLen
        self.elapsedMs = elapsedMs
    }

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

enum ExpandedLibraryPreview: Equatable, Sendable {
    case shot(sessionId: UUID, shotId: UUID)
    case media(sessionId: UUID, mediaId: UUID)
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
    private static let systemAudioEnabledDefaultsKey = "desktopSystemAudioEnabled"
    private static let selectedCameraDefaultsKey = "selectedCameraId"
    private static let webcamAutoFramingDefaultsKey = "webcamAutoFramingEnabled"
    private static let recordingQualityDefaultsKey = "recordingQuality"
    private static let projectsLibraryDefaultsKey = "projectsLibraryDirectory"
    private static let captureTimerDefaultsKey = "captureTimerDelay"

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
    var appAppearance: AppAppearance = .system
    private static let appAppearanceDefaultsKey = "appAppearance"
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
    var fullPage: Bool = false {
        didSet {
            if fullPage && isRegionSelectionMode {
                clearRegionSelection()
            }
        }
    }
    var isRegionSelectionMode: Bool = false
    var regionSelectionRect: CGRect? = nil
    var captureTimerDelay: CaptureTimerDelay = .off
    var captureCountdownRemaining: Int? = nil
    var captureCountdownTotal: Int = 0
    var captureCountdownIsRecording: Bool = false
    var isCountdownActive: Bool { captureCountdownRemaining != nil }
    private var captureCountdownTask: Task<Void, Never>?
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

    var captureChannel: CaptureSourceChannel = .browser
    var showDesktopPickerOverlay: Bool = false
    var desktopDisplays: [DesktopDisplaySource] = []
    var desktopWindows: [DesktopWindowSource] = []
    var isLoadingDesktopSources: Bool = false
    var desktopPermissionDenied: Bool = false
    var desktopTarget: DesktopCaptureTarget? = nil
    var desktopPreviewImage: CGImage? = nil
    var desktopPreviewLogicalSize: CGSize = CGSize(width: 1280, height: 800)
    var isDesktopStreamActive: Bool = false
    var isDesktopFloatingHUDVisible: Bool = false
    var desktopHudFeedback: String? = nil
    var desktopScale: Int = 2
    var desktopIncludeWindowShadow: Bool = true
    var desktopOpaqueWindowBackground: Bool = false
    var desktopShowSystemCursorInShot: Bool = false
    var desktopHideSystemCursorInRecording: Bool = true

    private let desktopStream = DesktopLiveStreamEngine()
    private let desktopEncodeQueue = DispatchQueue(label: "com.uishot.desktop.encode", qos: .userInitiated)
    private var desktopCursorTask: Task<Void, Never>?
    private var desktopLiveFrameImage: CGImage? = nil
    private var desktopHasExtractedPaletteForTarget: Bool = false
    private var desktopRecordingStartedFromHUD: Bool = false
    private let desktopHUDController = DesktopFloatingHUDController()
    private let desktopRegionOverlayController = DesktopRegionOverlayController()
    private var desktopHudFeedbackTask: Task<Void, Never>?
    private var desktopLastEncodeUptime: TimeInterval = -1

    var localhostServices: [FfiLocalhostService] = []
    var isScanningLocalhost: Bool = false
    private var periodicLocalhostTask: Task<Void, Never>?

    var pointerConfig = PointerConfig()
    var pagePrimaryColors: [String] = PointerColorUtils.curatedSwatches
    var hasExtractedPageColors: Bool = false
    var toolbarActionMode: ToolbarActionMode = .capture {
        didSet {
            if oldValue != toolbarActionMode {
                if toolbarActionMode == .record && isRegionSelectionMode {
                    clearRegionSelection()
                }
                syncCameraPreviewState()
            }
        }
    }
    var isRecordingFlow: Bool = false
    var recordingElapsed: TimeInterval = 0
    var recordedStepsCount: Int = 0
    var lastRecordedFlow: RecordedFlowSession?
    var showFlowReviewSheet: Bool = false

    var projectsLibraryDirectory: URL
    var showProjectsFolderOnboarding: Bool = false
    var sessions: [StudioSessionRecord] = []
    var activeSessionId: UUID?
    var showLibraryOverlay: Bool = false
    var openedLibrarySessionId: UUID?
    var expandedLibraryPreview: ExpandedLibraryPreview? = nil
    var showFloatingCaptureStack: Bool = false
    var isLoadingTake: Bool = false
    var isCopyingTakeMedia: Bool = false
    var clipboardFeedback: String?
    var activeFlowExportPreset: FlowExportPreset = .retina
    var activeAutoZoomSegments: [AutoZoomSegment] = []
    var activeAutoZoomConfig: AutoZoomConfig = AutoZoomConfig()
    var activeAudioMixConfig: AudioMixConfig = AudioMixConfig()
    var customPurposePresets: [PurposePreset] = []

    var purposePresets: [PurposePreset] {
        PurposePresetStore.allPresets(custom: customPurposePresets)
    }

    var currentPurposeConfig: PurposePresetConfig {
        PurposePresetConfig(
            presetIds: selectedPresetIds.sorted(),
            includeWindow: windowDeviceEnabled,
            customEnabled: customEnabled,
            customRatioRaw: customRatio.rawValue,
            customWidth: customWidth,
            customHeight: customHeight,
            themes: selectedThemes.sorted(),
            scale: scale,
            fullPage: fullPage,
            format: format,
            optimizePng: optimizePng,
            recordingQualityRaw: recordingQuality.rawValue,
            videoExportProfile: activeFlowExportPreset
        )
    }

    var activePurposePreset: PurposePreset? {
        PurposePresetStore.matchingPreset(for: currentPurposeConfig, in: purposePresets)
    }

    var activeSession: StudioSessionRecord? {
        guard let id = activeSessionId else { return nil }
        return sessions.first { $0.id == id }
    }

    var recordedTakes: [SavedFlowTake] {
        sessions.flatMap(\.takes).sorted { $0.startedAt > $1.startedAt }
    }

    var projectsLibraryDisplayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = projectsLibraryDirectory.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    var audioInputDevices: [AudioInputDevice] = []
    var selectedMicId: String = "default"
    var lastNonEmptyMicId: String = "default"
    var micInputLevel: Float = 0
    var isAudioRecordingActive: Bool = false
    var isRecordingMicMuted: Bool = false
    var micWarning: String?
    var isSystemAudioEnabled: Bool = false
    var systemAudioLevel: Float = 0
    var isSystemAudioRecordingActive: Bool = false
    var isRecordingSystemAudioMuted: Bool = false
    var systemAudioWarning: String?
    var transcriptLocale: TranscriptLocale = .ptBR
    private var audioRecorder: FlowAudioRecorder?

    var recordingQuality: RecordingQuality = .high
    var cameraInputDevices: [CameraInputDevice] = []
    var selectedCameraId: String = ""
    var lastNonEmptyCameraId: String = "default"
    var webcamConfig = WebcamConfig()
    var isWebcamAutoFramingEnabled: Bool = false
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

        if let savedLibrary = UserDefaults.standard.string(forKey: Self.projectsLibraryDefaultsKey), !savedLibrary.isEmpty {
            self.projectsLibraryDirectory = URL(fileURLWithPath: savedLibrary, isDirectory: true)
            self.showProjectsFolderOnboarding = false
        } else {
            self.projectsLibraryDirectory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Movies/uishot", isDirectory: true)
            self.showProjectsFolderOnboarding = true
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

        if let rawAppearance = UserDefaults.standard.string(forKey: Self.appAppearanceDefaultsKey),
           let parsed = AppAppearance(rawValue: rawAppearance) {
            self.appAppearance = parsed
        } else {
            self.appAppearance = .system
        }

        if UserDefaults.standard.object(forKey: Self.captureTimerDefaultsKey) != nil,
           let parsedDelay = CaptureTimerDelay(rawValue: UserDefaults.standard.integer(forKey: Self.captureTimerDefaultsKey)) {
            self.captureTimerDelay = parsedDelay
        } else {
            self.captureTimerDelay = .off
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
        self.isWebcamAutoFramingEnabled = UserDefaults.standard.bool(forKey: Self.webcamAutoFramingDefaultsKey)
        self.isSystemAudioEnabled = UserDefaults.standard.bool(forKey: Self.systemAudioEnabledDefaultsKey)
        self.customPurposePresets = PurposePresetStore.loadCustomPresets()

        if !self.showProjectsFolderOnboarding {
            self.refreshSavedTakes()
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
        let wantsCamera = (toolbarActionMode == .record && !selectedCameraId.isEmpty && !showFlowReviewSheet && !showLibraryOverlay && !showDesktopPickerOverlay)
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

    func setSystemAudioEnabled(_ enabled: Bool) {
        isSystemAudioEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.systemAudioEnabledDefaultsKey)
    }

    func toggleRecordingSystemAudioMute() {
        guard isRecordingFlow, isSystemAudioEnabled else { return }
        isRecordingSystemAudioMuted.toggle()
        desktopStream.setSystemAudioMuted(isRecordingSystemAudioMuted)
        isSystemAudioRecordingActive = !isRecordingSystemAudioMuted
        if isRecordingSystemAudioMuted {
            systemAudioLevel = 0
        }
    }

    func setWebcamAutoFramingEnabled(_ enabled: Bool) {
        isWebcamAutoFramingEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.webcamAutoFramingDefaultsKey)
        cameraRecorder?.setAutoFraming(enabled)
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
                if !self.isLiveActive && !self.isOpeningLive && !self.showLibraryOverlay {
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

    func setAppAppearance(_ appearance: AppAppearance) {
        appAppearance = appearance
        UserDefaults.standard.set(appearance.rawValue, forKey: Self.appAppearanceDefaultsKey)
        NSApp?.appearance = appearance.nsAppearance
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
        if captureChannel == .desktop {
            return desktopTarget != nil
        }
        return !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && jobCount > 0
    }

    var canRecord: Bool {
        captureChannel == .desktop ? desktopTarget != nil : isLiveActive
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

    func applyPurposePreset(_ preset: PurposePreset) {
        let availableIds = Set(presets.map(\.id))
        var state = PurposePresetApplicationState(
            selectedPresetIds: selectedPresetIds,
            windowDeviceEnabled: windowDeviceEnabled,
            customEnabled: customEnabled,
            customRatio: customRatio,
            customWidth: customWidth,
            customHeight: customHeight,
            selectedThemes: selectedThemes,
            scale: scale,
            fullPage: fullPage,
            format: format,
            optimizePng: optimizePng,
            recordingQuality: recordingQuality,
            videoExportProfile: activeFlowExportPreset
        )
        state.apply(preset, availablePresetIds: availableIds)

        selectedPresetIds = state.selectedPresetIds
        windowDeviceEnabled = state.windowDeviceEnabled
        customEnabled = state.customEnabled
        customRatio = state.customRatio
        customWidth = state.customWidth
        customHeight = state.customHeight
        selectedThemes = state.selectedThemes
        scale = state.scale
        fullPage = state.fullPage
        format = state.format
        optimizePng = state.optimizePng
        setRecordingQuality(state.recordingQuality)
        activeFlowExportPreset = state.videoExportProfile
        statusText = "Preset aplicado: \(preset.name)"
    }

    @discardableResult
    func saveCurrentConfigAsPurposePreset(name: String, description: String = "") throws -> PurposePreset {
        let result = try PurposePresetStore.createCustomPreset(
            name: name,
            description: description,
            config: currentPurposeConfig
        )
        customPurposePresets = result.customPresets
        statusText = "Preset salvo: \(result.preset.name)"
        return result.preset
    }

    func renameCustomPurposePreset(id: String, newName: String) throws {
        customPurposePresets = try PurposePresetStore.renameCustomPreset(id: id, newName: newName)
        statusText = "Preset renomeado"
    }

    func deleteCustomPurposePreset(id: String) throws {
        customPurposePresets = try PurposePresetStore.deleteCustomPreset(id: id)
        statusText = "Preset excluído"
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

    func setCaptureTimerDelay(_ delay: CaptureTimerDelay) {
        captureTimerDelay = delay
        UserDefaults.standard.set(delay.rawValue, forKey: Self.captureTimerDefaultsKey)
    }

    func cancelCaptureCountdown() {
        captureCountdownTask?.cancel()
        captureCountdownTask = nil
        captureCountdownRemaining = nil
        captureCountdownTotal = 0
        captureCountdownIsRecording = false
    }

    private func runWithOptionalTimer(isRecording: Bool, action: @escaping @MainActor () -> Void) {
        if captureTimerDelay == .off {
            action()
            return
        }
        cancelCaptureCountdown()
        let total = captureTimerDelay.rawValue
        captureCountdownTotal = total
        captureCountdownRemaining = total
        captureCountdownIsRecording = isRecording

        captureCountdownTask = Task { @MainActor [weak self] in
            var remaining = total
            while remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                remaining -= 1
                if remaining > 0 {
                    self.captureCountdownRemaining = remaining
                }
            }
            guard !Task.isCancelled, let self else { return }
            self.captureCountdownRemaining = nil
            self.captureCountdownTask = nil
            self.captureCountdownTotal = 0
            self.captureCountdownIsRecording = false
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            action()
        }
    }

    func closeLiveSession() {
        cancelCaptureCountdown()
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
        if isCountdownActive {
            cancelCaptureCountdown()
            return
        }
        guard canRecord, !isRecordingFlow else { return }
        runWithOptionalTimer(isRecording: true) { [weak self] in
            self?.executeFlowRecording()
        }
    }

    private func executeFlowRecording() {
        if captureChannel == .desktop {
            startDesktopFlowRecording()
            return
        }
        guard isLiveActive, !isRecordingFlow else { return }
        showLibraryOverlay = false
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
        systemAudioWarning = nil
        systemAudioLevel = 0
        isSystemAudioRecordingActive = false
        isRecordingSystemAudioMuted = false
        cameraWarning = nil
        refreshPagePrimaryColors()

        // Ajusta resolução real do screencast somente se diferir do padrão ao vivo (2x Retina, JPEG 90).
        if recordingQuality.scale != 2.0 || recordingQuality.jpegQuality != 90 {
            engine.liveSetScreencastQuality(
                scale: recordingQuality.scale,
                jpegQuality: recordingQuality.jpegQuality
            )
        }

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
        guard isRecordingFlow else { return }
        if captureChannel == .desktop {
            guard let cgImg = desktopLiveFrameImage else { return }
            let t = recordingTimestamp()
            let num = recSteps.count + 1
            let stepId = UUID()
            let targetUrl = desktopTarget.map { "desktop://\($0.displayLabelForSession)" } ?? "desktop://Tela"
            let size = desktopPreviewLogicalSize
            let quality = Int(recordingQuality.jpegQuality)
            desktopEncodeQueue.async { [weak self] in
                guard let jpeg = DesktopLiveStreamEngine.encodeJPEG(cgImg, quality: quality) else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.isRecordingFlow else { return }
                    self.recSteps.append(
                        RecordedFlowStep(
                            id: stepId,
                            title: "Tela \(num)",
                            url: targetUrl,
                            timestamp: t,
                            kind: .manual,
                            clickCssPoint: nil,
                            selector: nil,
                            jpegData: jpeg,
                            cssSize: size,
                            isIncluded: true
                        )
                    )
                    self.recordedStepsCount = self.recSteps.count
                    if self.isDesktopFloatingHUDVisible {
                        self.showDesktopHudFeedback("Passo \(num) marcado")
                    }
                }
            }
            return
        }
        guard let jpeg = lastLiveFrameJpeg else { return }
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
                    autoFraming: self.isWebcamAutoFramingEnabled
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
        if captureChannel == .desktop && isRecordingFlow {
            stopDesktopFlowRecording()
            return
        }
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

        // Restaura preview ao vivo padrão (2x Retina, JPEG 90) se a gravação usou outro perfil.
        if isLiveActive && (recordingQuality.scale != 2.0 || recordingQuality.jpegQuality != 90) {
            engine.liveSetScreencastQuality(scale: 2.0, jpegQuality: 90)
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

        let takeId = UUID()
        let takeName = defaultTakeName(for: baseUrl)

        if let recorder {
            Task { @MainActor [weak self] in
                let savedAudioURL = await recorder.stop()
                guard let self else { return }
                let session = RecordedFlowSession(
                    id: takeId,
                    name: takeName,
                    projectFolderURL: nil,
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
                self.activeAutoZoomSegments = []
                self.activeAutoZoomConfig = AutoZoomConfig()
                self.activeAudioMixConfig = AudioMixConfig()
                self.showFlowReviewSheet = true
                self.autoSaveNewRecording(session)
            }
        } else {
            let session = RecordedFlowSession(
                id: takeId,
                name: takeName,
                projectFolderURL: nil,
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
            activeAutoZoomSegments = []
            activeAutoZoomConfig = AutoZoomConfig()
            activeAudioMixConfig = AudioMixConfig()
            showFlowReviewSheet = true
            autoSaveNewRecording(session)
        }
    }

    func updateRecordedTranscript(_ segments: [TranscriptSegment]) {
        guard var flow = lastRecordedFlow else { return }
        flow.transcript = segments
        lastRecordedFlow = flow
    }

    func confirmProjectsLibraryDirectory(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        projectsLibraryDirectory = url
        UserDefaults.standard.set(url.path, forKey: Self.projectsLibraryDefaultsKey)
        showProjectsFolderOnboarding = false
        refreshSavedTakes()
    }

    func chooseProjectsLibraryDirectory(confirmOnboarding: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Selecionar"
        panel.message = "Escolha a pasta onde o uishot salvará automaticamente suas sessões de prints e vídeos."
        panel.directoryURL = projectsLibraryDirectory
        guard panel.runModal() == .OK, let selected = panel.url else { return }
        if confirmOnboarding {
            confirmProjectsLibraryDirectory(selected)
        } else {
            try? FileManager.default.createDirectory(at: selected, withIntermediateDirectories: true)
            projectsLibraryDirectory = selected
            UserDefaults.standard.set(selected.path, forKey: Self.projectsLibraryDefaultsKey)
            activeSessionId = nil
            shots = []
            refreshSavedTakes()
        }
    }

    func openProjectsLibraryInFinder() {
        try? FileManager.default.createDirectory(at: projectsLibraryDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(projectsLibraryDirectory)
    }

    func refreshSavedTakes() {
        let dir = projectsLibraryDirectory
        Task.detached { [weak self] in
            let loaded = StudioSessionStore.listSessions(in: dir)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.sessions = loaded
                if let activeId = self.activeSessionId,
                   let match = loaded.first(where: { $0.id == activeId }) {
                    self.shots = match.shots
                } else if self.activeSessionId == nil,
                          let latest = loaded.first(where: { !$0.isLegacyTakeFolder }) {
                    self.activeSessionId = latest.id
                    self.shots = latest.shots
                }
            }
        }
    }

    func openLibraryOverview() {
        cancelCaptureCountdown()
        clearRegionSelection()
        showDesktopPickerOverlay = false
        openedLibrarySessionId = nil
        expandedLibraryPreview = nil
        showFloatingCaptureStack = false
        refreshSavedTakes()
        showLibraryOverlay = true
    }

    func openActiveSessionInLibrary() {
        showDesktopPickerOverlay = false
        if let activeId = activeSessionId, sessions.contains(where: { $0.id == activeId }) {
            openedLibrarySessionId = activeId
        } else {
            openedLibrarySessionId = nil
        }
        expandedLibraryPreview = nil
        showFloatingCaptureStack = false
        refreshSavedTakes()
        showLibraryOverlay = true
    }

    @discardableResult
    func ensureActiveSession(forUrl rawUrl: String) -> StudioSessionRecord {
        if let idx = sessions.firstIndex(where: { $0.id == activeSessionId }),
           !sessions[idx].isLegacyTakeFolder {
            if sessions[idx].baseUrl.isEmpty && !rawUrl.isEmpty {
                sessions[idx].baseUrl = rawUrl
                if sessions[idx].name.hasPrefix("Nova sessão") {
                    let autoName = defaultSessionName(for: rawUrl, index: sessions.count)
                    sessions[idx].name = autoName
                    renameSession(id: sessions[idx].id, newName: autoName)
                } else {
                    persistSessionInBackground(sessions[idx])
                }
            }
            return sessions[idx]
        }

        let name = defaultSessionName(for: rawUrl, index: sessions.count + 1)
        if let created = try? StudioSessionStore.createSession(
            name: name,
            baseUrl: rawUrl,
            in: projectsLibraryDirectory
        ) {
            sessions.insert(created, at: 0)
            activeSessionId = created.id
            shots = []
            return created
        }

        let fallbackDir = sessionDirectory.appendingPathComponent("session-fallback-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: fallbackDir.appendingPathComponent("shots"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: fallbackDir.appendingPathComponent("takes"), withIntermediateDirectories: true)
        let fallback = StudioSessionRecord(
            id: UUID(),
            name: name,
            createdAt: Date(),
            updatedAt: Date(),
            baseUrl: rawUrl,
            folderURL: fallbackDir,
            isLegacyTakeFolder: false,
            shots: [],
            takes: [],
            exports: []
        )
        sessions.insert(fallback, at: 0)
        activeSessionId = fallback.id
        shots = []
        return fallback
    }

    func startNewSession() {
        let name = "Nova sessão \(sessions.count + 1)"
        if let created = try? StudioSessionStore.createSession(
            name: name,
            baseUrl: "",
            in: projectsLibraryDirectory
        ) {
            sessions.insert(created, at: 0)
            activeSessionId = created.id
        } else {
            activeSessionId = nil
        }
        shots = []
        capturedUrls = []
        lastCapturedUrl = ""
        hasUnsavedShots = false
        openedLibrarySessionId = nil
        expandedLibraryPreview = nil
        showFloatingCaptureStack = false
        showLibraryOverlay = false
    }

    func setActiveSession(_ sessionId: UUID) {
        guard let match = sessions.first(where: { $0.id == sessionId }), !match.isLegacyTakeFolder else { return }
        activeSessionId = match.id
        shots = match.shots
        showLibraryOverlay = false
        openedLibrarySessionId = nil
        expandedLibraryPreview = nil
        showFloatingCaptureStack = false
    }

    private func persistSessionInBackground(_ session: StudioSessionRecord) {
        guard !session.isLegacyTakeFolder else { return }
        let snapshot = session
        Task.detached {
            try? StudioSessionStore.saveSessionManifest(snapshot)
        }
    }

    private func defaultSessionName(for rawUrl: String, index: Int) -> String {
        if rawUrl.hasPrefix("desktop://") {
            let label = String(rawUrl.dropFirst("desktop://".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return label.isEmpty ? "Sessão \(index) · Tela" : "Sessão \(index) · \(label)"
        }
        if !rawUrl.isEmpty,
           let parsed = URL(string: rawUrl.contains("://") ? rawUrl : "https://\(rawUrl)"),
           let host = parsed.host,
           !host.isEmpty {
            let cleanHost = host.replacingOccurrences(of: "www.", with: "")
            return "Sessão \(index) · \(cleanHost)"
        }
        return "Sessão \(index)"
    }

    private func defaultTakeName(for rawUrl: String) -> String {
        let sessionTakesCount = activeSession?.takes.count ?? recordedTakes.count
        let nextIndex = sessionTakesCount + 1
        if rawUrl.hasPrefix("desktop://") {
            let label = String(rawUrl.dropFirst("desktop://".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return label.isEmpty ? "Vídeo \(nextIndex) · Tela" : "Vídeo \(nextIndex) · \(label)"
        }
        if !rawUrl.isEmpty,
           let parsed = URL(string: rawUrl.contains("://") ? rawUrl : "https://\(rawUrl)"),
           let host = parsed.host,
           !host.isEmpty {
            let cleanHost = host.replacingOccurrences(of: "www.", with: "")
            return "Vídeo \(nextIndex) · \(cleanHost)"
        }
        return "Vídeo \(nextIndex)"
    }

    private func autoSaveNewRecording(_ session: RecordedFlowSession) {
        let active = ensureActiveSession(forUrl: session.baseUrl)
        let takesDir = active.folderURL.appendingPathComponent("takes", isDirectory: true)
        let activeId = active.id
        let ptrConfig = pointerConfig
        let camConfig = webcamConfig
        let preset = recordingQuality.defaultExportPreset
        let mixConfig = activeAudioMixConfig
        activeFlowExportPreset = preset

        Task.detached { [weak self] in
            do {
                let result = try FlowProjectStore.saveNewTake(
                    session: session,
                    pointerConfig: ptrConfig,
                    webcamConfig: camConfig,
                    exportPreset: preset,
                    audioMixConfig: mixConfig,
                    in: takesDir
                )
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    if var current = self.lastRecordedFlow, current.id == session.id {
                        current.projectFolderURL = result.folderURL
                        if let persistedAudio = result.persistedAudioURL {
                            current.audioURL = persistedAudio
                        }
                        if let persistedSysAudio = result.persistedSystemAudioURL {
                            current.systemAudioURL = persistedSysAudio
                        }
                        self.lastRecordedFlow = current
                    }
                    if let idx = self.sessions.firstIndex(where: { $0.id == activeId }) {
                        self.sessions[idx].takes.removeAll { $0.id == result.summary.id }
                        self.sessions[idx].takes.insert(result.summary, at: 0)
                        self.sessions[idx].updatedAt = Date()
                        self.persistSessionInBackground(self.sessions[idx])
                        let updatedRecord = self.sessions.remove(at: idx)
                        self.sessions.insert(updatedRecord, at: 0)
                    }
                }
            } catch {
                await MainActor.run { [weak self] in
                    self?.errorMessage = "Não foi possível salvar o vídeo automaticamente: \(error.localizedDescription)"
                }
            }
        }
    }

    func saveCurrentFlowEdits(
        name: String,
        steps: [RecordedFlowStep],
        transcript: [TranscriptSegment],
        exportPreset: FlowExportPreset,
        autoZoomSegments: [AutoZoomSegment]? = nil,
        autoZoomConfig: AutoZoomConfig? = nil,
        audioMixConfig: AudioMixConfig? = nil
    ) {
        guard var current = lastRecordedFlow else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            current.name = trimmedName
        }
        current.steps = steps
        current.transcript = transcript
        lastRecordedFlow = current
        activeFlowExportPreset = exportPreset
        if let autoZoomSegments {
            activeAutoZoomSegments = autoZoomSegments
        }
        if let autoZoomConfig {
            activeAutoZoomConfig = autoZoomConfig
        }
        if let audioMixConfig {
            activeAudioMixConfig = audioMixConfig
        }

        guard let folderURL = current.projectFolderURL else { return }
        let finalName = current.name
        let ptrConfig = pointerConfig
        let camConfig = webcamConfig
        let savedZooms = activeAutoZoomSegments
        let savedZoomCfg = activeAutoZoomConfig
        let savedAudioMix = activeAudioMixConfig

        Task.detached { [weak self] in
            guard let result = try? FlowProjectStore.updateTakeMetadata(
                folderURL: folderURL,
                name: finalName,
                steps: steps,
                transcript: transcript,
                pointerConfig: ptrConfig,
                webcamConfig: camConfig,
                exportPreset: exportPreset,
                autoZoomSegments: savedZooms,
                autoZoomConfig: savedZoomCfg,
                audioMixConfig: savedAudioMix
            ) else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                if var current = self.lastRecordedFlow, current.id == result.summary.id {
                    current.projectFolderURL = result.newFolderURL
                    if let newAudio = result.newAudioURL {
                        current.audioURL = newAudio
                    }
                    if let newSysAudio = result.newSystemAudioURL {
                        current.systemAudioURL = newSysAudio
                    }
                    self.lastRecordedFlow = current
                }
                for sIdx in self.sessions.indices {
                    if let tIdx = self.sessions[sIdx].takes.firstIndex(where: { $0.id == result.summary.id }) {
                        self.sessions[sIdx].takes[tIdx] = result.summary
                        self.sessions[sIdx].updatedAt = Date()
                        if self.sessions[sIdx].isLegacyTakeFolder {
                            let old = self.sessions[sIdx]
                            self.sessions[sIdx] = StudioSessionRecord(
                                id: old.id,
                                name: result.summary.name,
                                createdAt: old.createdAt,
                                updatedAt: Date(),
                                baseUrl: old.baseUrl,
                                folderURL: result.newFolderURL,
                                isLegacyTakeFolder: true,
                                shots: old.shots,
                                takes: [result.summary],
                                exports: old.exports
                            )
                        } else {
                            self.persistSessionInBackground(self.sessions[sIdx])
                        }
                        break
                    }
                }
            }
        }
    }

    func renameSession(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        let target = sessions[idx]
        sessions[idx].name = trimmed
        sessions[idx].updatedAt = Date()
        if target.isLegacyTakeFolder, !sessions[idx].takes.isEmpty {
            sessions[idx].takes[0].name = trimmed
        }
        Task.detached { [weak self] in
            guard let updated = try? StudioSessionStore.renameSession(target, newName: trimmed) else { return }
            await MainActor.run { [weak self] in
                guard let self, let matchIdx = self.sessions.firstIndex(where: { $0.id == updated.id }) else { return }
                let oldFolderPath = self.sessions[matchIdx].folderURL.standardizedFileURL.path
                self.sessions[matchIdx] = updated
                if self.activeSessionId == updated.id {
                    self.shots = updated.shots
                }
                if var flow = self.lastRecordedFlow,
                   let flowFolder = flow.projectFolderURL?.standardizedFileURL.path,
                   flowFolder.hasPrefix(oldFolderPath) {
                    let newBase = updated.folderURL.standardizedFileURL.path
                    let suffix = String(flowFolder.dropFirst(oldFolderPath.count))
                    flow.projectFolderURL = URL(fileURLWithPath: newBase + suffix, isDirectory: true)
                    if let audioPath = flow.audioURL?.standardizedFileURL.path,
                       audioPath.hasPrefix(oldFolderPath) {
                        let audioSuffix = String(audioPath.dropFirst(oldFolderPath.count))
                        flow.audioURL = URL(fileURLWithPath: newBase + audioSuffix)
                    }
                    if let sysPath = flow.systemAudioURL?.standardizedFileURL.path,
                       sysPath.hasPrefix(oldFolderPath) {
                        let sysSuffix = String(sysPath.dropFirst(oldFolderPath.count))
                        flow.systemAudioURL = URL(fileURLWithPath: newBase + sysSuffix)
                    }
                    self.lastRecordedFlow = flow
                }
            }
        }
    }

    func renameShot(id shotId: UUID, inSessionId sessionId: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let sIdx = sessions.firstIndex(where: { $0.id == sessionId }),
              let shot = sessions[sIdx].shots.first(where: { $0.id == shotId }) else { return }
        let sessionSnapshot = sessions[sIdx]
        if let idx = sessions[sIdx].shots.firstIndex(where: { $0.id == shotId }) {
            sessions[sIdx].shots[idx].customName = trimmed
        }
        if activeSessionId == sessionId, let aIdx = shots.firstIndex(where: { $0.id == shotId }) {
            shots[aIdx].customName = trimmed
        }
        Task.detached { [weak self] in
            guard let updated = try? StudioSessionStore.renameShot(shot, in: sessionSnapshot, newName: trimmed) else { return }
            await MainActor.run { [weak self] in
                guard let self, let matchIdx = self.sessions.firstIndex(where: { $0.id == updated.id }) else { return }
                self.sessions[matchIdx] = updated
                if self.activeSessionId == updated.id {
                    self.shots = updated.shots
                }
            }
        }
    }

    func deleteSession(_ session: StudioSessionRecord) {
        let folderURL = session.folderURL
        let sessionId = session.id
        sessions.removeAll { $0.id == sessionId }
        if openedLibrarySessionId == sessionId {
            openedLibrarySessionId = nil
        }
        if let preview = expandedLibraryPreview {
            switch preview {
            case .shot(let sid, _), .media(let sid, _):
                if sid == sessionId { expandedLibraryPreview = nil }
            }
        }
        if activeSessionId == sessionId {
            activeSessionId = sessions.first(where: { !$0.isLegacyTakeFolder })?.id
            shots = activeSession?.shots ?? []
        }
        if let currentTakeId = lastRecordedFlow?.id,
           session.takes.contains(where: { $0.id == currentTakeId }) {
            lastRecordedFlow = nil
        }
        Task.detached {
            try? StudioSessionStore.deleteSession(at: folderURL)
        }
    }

    func renameTake(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var foundFolderURL: URL?
        for sIdx in sessions.indices {
            if let tIdx = sessions[sIdx].takes.firstIndex(where: { $0.id == id }) {
                foundFolderURL = sessions[sIdx].takes[tIdx].folderURL
                sessions[sIdx].takes[tIdx].name = trimmed
                if sessions[sIdx].isLegacyTakeFolder {
                    sessions[sIdx].name = trimmed
                }
                break
            }
        }
        guard let folderURL = foundFolderURL else { return }
        if var current = lastRecordedFlow, current.id == id {
            current.name = trimmed
            lastRecordedFlow = current
        }
        Task.detached { [weak self] in
            guard let result = try? FlowProjectStore.renameTake(folderURL: folderURL, newName: trimmed) else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                if var current = self.lastRecordedFlow, current.id == result.summary.id {
                    current.projectFolderURL = result.newFolderURL
                    if let newAudio = result.newAudioURL {
                        current.audioURL = newAudio
                    }
                    if let newSysAudio = result.newSystemAudioURL {
                        current.systemAudioURL = newSysAudio
                    }
                    self.lastRecordedFlow = current
                }
                for sIdx in self.sessions.indices {
                    if let tIdx = self.sessions[sIdx].takes.firstIndex(where: { $0.id == result.summary.id }) {
                        self.sessions[sIdx].takes[tIdx] = result.summary
                        if self.sessions[sIdx].isLegacyTakeFolder {
                            let old = self.sessions[sIdx]
                            self.sessions[sIdx] = StudioSessionRecord(
                                id: old.id,
                                name: result.summary.name,
                                createdAt: old.createdAt,
                                updatedAt: Date(),
                                baseUrl: old.baseUrl,
                                folderURL: result.newFolderURL,
                                isLegacyTakeFolder: true,
                                shots: old.shots,
                                takes: [result.summary],
                                exports: old.exports
                            )
                        } else {
                            self.persistSessionInBackground(self.sessions[sIdx])
                        }
                        break
                    }
                }
            }
        }
    }

    func openTake(_ take: SavedFlowTake) {
        guard !isLoadingTake else { return }
        isLoadingTake = true
        let folderURL = take.folderURL
        Task.detached { [weak self] in
            do {
                let loaded = try FlowProjectStore.loadTake(from: folderURL)
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isLoadingTake = false
                    self.pointerConfig = loaded.pointerConfig
                    self.webcamConfig = loaded.webcamConfig
                    self.activeFlowExportPreset = loaded.exportPreset
                    self.activeAutoZoomSegments = loaded.autoZoomSegments
                    self.activeAutoZoomConfig = loaded.autoZoomConfig
                    self.activeAudioMixConfig = loaded.audioMixConfig
                    self.lastRecordedFlow = loaded.session
                    self.showFlowReviewSheet = true
                    self.syncCameraPreviewState()
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isLoadingTake = false
                    self.errorMessage = "Não foi possível abrir o vídeo: \(error.localizedDescription)"
                }
            }
        }
    }

    func deleteTake(id takeId: UUID, folderURL: URL?) {
        var legacySessionIdToRemove: UUID?
        var resolvedFolderURL = folderURL
        for sIdx in sessions.indices {
            if let tIdx = sessions[sIdx].takes.firstIndex(where: { $0.id == takeId }) {
                if resolvedFolderURL == nil {
                    resolvedFolderURL = sessions[sIdx].takes[tIdx].folderURL
                }
                if sessions[sIdx].isLegacyTakeFolder {
                    legacySessionIdToRemove = sessions[sIdx].id
                } else {
                    sessions[sIdx].takes.remove(at: tIdx)
                    sessions[sIdx].updatedAt = Date()
                    persistSessionInBackground(sessions[sIdx])
                }
                break
            }
        }
        if let legacyId = legacySessionIdToRemove {
            sessions.removeAll { $0.id == legacyId }
            if openedLibrarySessionId == legacyId {
                openedLibrarySessionId = nil
            }
        }
        if lastRecordedFlow?.id == takeId {
            lastRecordedFlow = nil
        }
        if let url = resolvedFolderURL {
            Task.detached {
                try? FlowProjectStore.deleteTake(at: url)
            }
        }
    }

    func deleteTake(_ take: SavedFlowTake) {
        deleteTake(id: take.id, folderURL: take.folderURL)
    }

    func showClipboardFeedback(_ message: String) {
        clipboardFeedback = message
        statusText = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(2400))
            if self?.clipboardFeedback == message {
                self?.clipboardFeedback = nil
            }
        }
    }

    func copyGifFileToClipboard(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }
        let item = NSPasteboardItem()
        item.setData(url.dataRepresentation, forType: .fileURL)
        item.setData(data, forType: NSPasteboard.PasteboardType(UTType.gif.identifier))
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([item])
        showClipboardFeedback("GIF copiado para colar")
    }

    func copyVideoFileToClipboard(_ url: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
        showClipboardFeedback("Vídeo MP4 copiado para colar")
    }

    func copyTakeToClipboard(_ take: SavedFlowTake, asGif: Bool) {
        guard !isCopyingTakeMedia else { return }
        isCopyingTakeMedia = true
        let folderURL = take.folderURL

        Task.detached { [weak self] in
            do {
                let loaded = try FlowProjectStore.loadTake(from: folderURL)
                let fm = FileManager.default
                let clipDir = fm.temporaryDirectory.appendingPathComponent("uishot-clipboard", isDirectory: true)
                try? fm.createDirectory(at: clipDir, withIntermediateDirectories: true)

                if asGif {
                    let outURL = clipDir.appendingPathComponent("uishot-clip-\(UUID().uuidString).gif")
                    let saved = try FlowExporter.exportGif(
                        session: loaded.session,
                        pointerConfig: loaded.pointerConfig,
                        webcamConfig: loaded.webcamConfig,
                        subtitles: loaded.session.transcript,
                        includeSubtitles: !loaded.session.transcript.isEmpty,
                        maxWidth: FlowExportPreset.web.gifMaxWidth,
                        fps: FlowExportPreset.web.gifFps,
                        autoZoomSegments: loaded.autoZoomSegments,
                        destinationURL: outURL,
                        onProgress: { _ in }
                    )
                    await MainActor.run { [weak self] in
                        self?.isCopyingTakeMedia = false
                        self?.copyGifFileToClipboard(saved)
                    }
                } else {
                    let outURL = clipDir.appendingPathComponent("uishot-clip-\(UUID().uuidString).mp4")
                    let maxW = min(loaded.exportPreset.mp4MaxWidth, 1280)
                    let saved = try await FlowVideoExporter.exportMP4(
                        session: loaded.session,
                        pointerConfig: loaded.pointerConfig,
                        webcamConfig: loaded.webcamConfig,
                        subtitles: loaded.session.transcript,
                        includeSubtitles: !loaded.session.transcript.isEmpty,
                        includeAudio: loaded.session.hasAnyAudio,
                        audioMixConfig: loaded.audioMixConfig,
                        maxWidth: maxW,
                        fps: loaded.exportPreset.mp4Fps,
                        bitrate: min(loaded.exportPreset.mp4Bitrate, 3_200_000),
                        autoZoomSegments: loaded.autoZoomSegments,
                        destinationURL: outURL,
                        onProgress: { _ in }
                    )
                    await MainActor.run { [weak self] in
                        self?.isCopyingTakeMedia = false
                        self?.copyVideoFileToClipboard(saved)
                    }
                }
            } catch {
                await MainActor.run { [weak self] in
                    self?.isCopyingTakeMedia = false
                    self?.errorMessage = "Não foi possível copiar o vídeo: \(error.localizedDescription)"
                }
            }
        }
    }

    func targetSessionForFlow(_ flow: RecordedFlowSession) -> StudioSessionRecord {
        if let owner = sessions.first(where: { !$0.isLegacyTakeFolder && $0.takes.contains(where: { $0.id == flow.id }) }) {
            return owner
        }
        return ensureActiveSession(forUrl: flow.baseUrl)
    }

    func registerTimelineShot(_ shot: StudioShot, inSessionId sessionId: UUID) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        sessions[idx].shots.append(shot)
        sessions[idx].updatedAt = Date()
        if activeSessionId == sessionId {
            shots.append(shot)
        }
        let updated = sessions.remove(at: idx)
        sessions.insert(updated, at: 0)
        persistSessionInBackground(updated)
    }

    func registerExportedMedia(_ media: StudioExportedMedia, inSessionId sessionId: UUID) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        sessions[idx].exports.removeAll { $0.id == media.id }
        sessions[idx].exports.insert(media, at: 0)
        sessions[idx].updatedAt = Date()
        let updated = sessions.remove(at: idx)
        sessions.insert(updated, at: 0)
        persistSessionInBackground(updated)
    }

    func copyExportedMediaToClipboard(_ media: StudioExportedMedia) {
        switch media.kind {
        case .gif:
            copyGifFileToClipboard(media.fileURL)
        case .mp4:
            copyVideoFileToClipboard(media.fileURL)
        }
    }

    func saveExportedMediaAs(_ media: StudioExportedMedia) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = media.filename
        panel.allowedContentTypes = media.kind == .gif ? [.gif] : [.mpeg4Movie]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: media.fileURL, to: dest)
            NSWorkspace.shared.activateFileViewerSelecting([dest])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func renameExportedMedia(id mediaId: UUID, inSessionId sessionId: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let sIdx = sessions.firstIndex(where: { $0.id == sessionId }),
              let media = sessions[sIdx].exports.first(where: { $0.id == mediaId }) else { return }
        let sessionSnapshot = sessions[sIdx]
        if let idx = sessions[sIdx].exports.firstIndex(where: { $0.id == mediaId }) {
            sessions[sIdx].exports[idx].name = trimmed
        }
        Task.detached { [weak self] in
            guard let updated = try? StudioSessionStore.renameExportedMedia(media, in: sessionSnapshot, newName: trimmed) else { return }
            await MainActor.run { [weak self] in
                guard let self, let matchIdx = self.sessions.firstIndex(where: { $0.id == updated.id }) else { return }
                self.sessions[matchIdx] = updated
            }
        }
    }

    func deleteExportedMedia(_ media: StudioExportedMedia, fromSessionId sessionId: UUID) {
        guard let sIdx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        let sessionSnapshot = sessions[sIdx]
        sessions[sIdx].exports.removeAll { $0.id == media.id }
        sessions[sIdx].updatedAt = Date()
        if expandedLibraryPreview == .media(sessionId: sessionId, mediaId: media.id) {
            expandedLibraryPreview = nil
        }
        Task.detached {
            _ = try? StudioSessionStore.deleteExportedMedia(media, from: sessionSnapshot)
        }
    }

    func removeShot(_ shot: StudioShot, fromSessionId sessionId: UUID? = nil) {
        let targetSessionId = sessionId ?? activeSessionId
        shots.removeAll { $0.id == shot.id }
        if let targetSessionId, expandedLibraryPreview == .shot(sessionId: targetSessionId, shotId: shot.id) {
            expandedLibraryPreview = nil
        }
        guard let targetSessionId,
              let idx = sessions.firstIndex(where: { $0.id == targetSessionId }) else {
            try? FileManager.default.removeItem(at: shot.fileURL)
            try? FileManager.default.removeItem(at: shot.thumbURL)
            return
        }
        let sessionSnapshot = sessions[idx]
        sessions[idx].shots.removeAll { $0.id == shot.id }
        sessions[idx].updatedAt = Date()
        Task.detached {
            _ = try? StudioSessionStore.deleteShot(shot, from: sessionSnapshot)
        }
    }

    @discardableResult
    func saveSessionShotsToFolder(_ session: StudioSessionRecord) -> Bool {
        guard !session.shots.isEmpty else { return false }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Salvar"
        panel.message = "Escolha a pasta para salvar os \(session.shots.count) prints de \"\(session.name)\"."
        panel.directoryURL = outputBaseDirectory
        guard panel.runModal() == .OK, let destDir = panel.url else { return false }

        let fm = FileManager.default
        var used: [String: Int] = [:]
        var copied = 0
        do {
            try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
            for shot in session.shots {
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
                    if let idx = self.sessions.firstIndex(where: { $0.id == self.activeSessionId }) {
                        self.sessions[idx].shots.append(contentsOf: finalShots)
                        self.sessions[idx].updatedAt = Date()
                        self.persistSessionInBackground(self.sessions[idx])
                        let updated = self.sessions.remove(at: idx)
                        self.sessions.insert(updated, at: 0)
                    }
                    self.lastCapturedUrl = capturedUrl
                    if !capturedUrl.isEmpty && !self.capturedUrls.contains(capturedUrl) {
                        self.capturedUrls.append(capturedUrl)
                    }
                    self.hasUnsavedShots = false
                    self.showFlowReviewSheet = false
                    self.openedLibrarySessionId = self.activeSessionId
                    self.showLibraryOverlay = true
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

        let active = ensureActiveSession(forUrl: rawUrl)
        let shotsRoot = active.folderURL.appendingPathComponent("shots", isDirectory: true)
        let runName = String(format: "run-%03d_%@", runCounter, slug)
        let runDir = shotsRoot.appendingPathComponent(runName, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: runDir, withIntermediateDirectories: true)
            return runDir
        } catch {
            return nil
        }
    }

    var canSelectRegion: Bool {
        guard !isBusy && !isRecordingFlow && toolbarActionMode == .capture else { return false }
        if captureChannel == .desktop {
            return desktopTarget != nil
        }
        return previewImage != nil
    }

    var regionSelectionPixelSize: (width: Int, height: Int)? {
        guard let norm = regionSelectionRect else { return nil }
        let logical: CGSize
        let scaleValue: CGFloat
        if captureChannel == .desktop {
            logical = desktopTarget?.logicalSize ?? desktopPreviewLogicalSize
            scaleValue = CGFloat(max(1, desktopScale))
        } else {
            logical = previewCssSize
            scaleValue = CGFloat(max(1, Int(scale)))
        }
        let w = max(1, Int((norm.width * logical.width * scaleValue).rounded()))
        let h = max(1, Int((norm.height * logical.height * scaleValue).rounded()))
        return (w, h)
    }

    func toggleRegionSelectionMode() {
        if isRegionSelectionMode {
            clearRegionSelection()
        } else {
            guard canSelectRegion else { return }
            fullPage = false
            isRegionSelectionMode = true
            regionSelectionRect = CGRect(x: 0.25, y: 0.25, width: 0.50, height: 0.50)

            if captureChannel == .desktop && desktopTarget?.isDisplay == true {
                if !isDesktopFloatingHUDVisible {
                    enterDesktopFloatingHUD(hideMainWindow: true)
                }
                desktopRegionOverlayController.show(vm: self, displayID: desktopTarget?.displayIDForScreen)
                desktopHUDController.orderFrontIfVisible()
            }
        }
    }

    func clearRegionSelection() {
        isRegionSelectionMode = false
        regionSelectionRect = nil
        desktopRegionOverlayController.hide()
    }

    func captureSelectedRegion(copyToClipboard: Bool = false) {
        if isCountdownActive {
            cancelCaptureCountdown()
            return
        }
        guard let normRect = regionSelectionRect,
              !isBusy,
              normRect.width >= 0.005,
              normRect.height >= 0.005 else {
            return
        }
        runWithOptionalTimer(isRecording: false) { [weak self] in
            self?.executeSelectedRegionCapture(copyToClipboard: copyToClipboard)
        }
    }

    private func executeSelectedRegionCapture(copyToClipboard: Bool) {
        guard let normRect = regionSelectionRect,
              !isBusy,
              normRect.width >= 0.005,
              normRect.height >= 0.005 else {
            return
        }

        showLibraryOverlay = false
        errorMessage = nil
        savedAllFeedback = false
        isBusy = true

        if captureChannel == .desktop, let target = desktopTarget {
            let scaleValue = max(1, min(3, desktopScale))
            let includeShadow = target.isDisplay ? false : desktopIncludeWindowShadow
            let opaqueBg = target.isDisplay ? false : desktopOpaqueWindowBackground
            let includeCursor = desktopShowSystemCursorInShot
            let fromHUD = isDesktopFloatingHUDVisible
            let rawUrl = "desktop://\(target.displayLabelForSession)"
            let active = ensureActiveSession(forUrl: rawUrl)
            runCounter += 1
            let runDir = active.folderURL
                .appendingPathComponent("shots", isDirectory: true)
                .appendingPathComponent(String(format: "run-%03d_recorte", runCounter), isDirectory: true)
            let thumbsDir = runDir.appendingPathComponent(".thumbs", isDirectory: true)
            let activeId = active.id
            let logicalSize = target.logicalSize

            if target.isDisplay {
                desktopRegionOverlayController.hide()
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    if target.isDisplay {
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                    let sourceImage = try await DesktopStillCapture.captureImage(
                        target: target,
                        scale: scaleValue,
                        includeWindowShadow: includeShadow,
                        opaqueWindowBackground: opaqueBg,
                        includeCursor: includeCursor,
                        preserveExactFrameForCrop: true
                    )
                    guard let cropped = Self.cropCGImage(sourceImage, normalizedRect: normRect) else {
                        throw DesktopCaptureError.captureFailed("Não foi possível recortar a área selecionada.")
                    }
                    let shot = try await Self.persistRegionShot(
                        cropped: cropped,
                        theme: "desktop",
                        scale: UInt8(scaleValue),
                        cssWidth: max(1, Int((normRect.width * logicalSize.width).rounded())),
                        cssHeight: max(1, Int((normRect.height * logicalSize.height).rounded())),
                        runDir: runDir,
                        thumbsDir: thumbsDir
                    )
                    self.registerTimelineShot(shot, inSessionId: activeId)
                    self.clearRegionSelection()
                    self.isBusy = false
                    if copyToClipboard {
                        self.copyShotToClipboard(shot)
                        if fromHUD {
                            self.showDesktopHudFeedback("Área copiada para colar")
                        }
                    } else if fromHUD {
                        self.showDesktopHudFeedback("Área salva na sessão")
                        QuickAccessModel.shared.present(CaptureItem(shot: shot))
                    } else {
                        self.showFloatingCaptureStack = true
                    }
                } catch {
                    self.clearRegionSelection()
                    self.isBusy = false
                    self.errorMessage = error.localizedDescription
                    if fromHUD {
                        self.showDesktopHudFeedback("Falha ao capturar área")
                    }
                }
            }
            return
        }

        // Canal Navegador: captura PNG sem perda do viewport atual (fallback para previewImage)
        let rawUrl = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveUrl = rawUrl.isEmpty ? "about:blank" : rawUrl
        let active = ensureActiveSession(forUrl: effectiveUrl)
        runCounter += 1
        let runDir = active.folderURL
            .appendingPathComponent("shots", isDirectory: true)
            .appendingPathComponent(String(format: "run-%03d_recorte", runCounter), isDirectory: true)
        let thumbsDir = runDir.appendingPathComponent(".thumbs", isDirectory: true)
        let activeId = active.id
        let cssSize = previewCssSize
        let captureScale = scale
        let themeSnapshot = previewTheme
        let fallbackImage = previewImage
        let liveActive = isLiveActive
        let engineRef = engine

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let sourceImage: CGImage
                if liveActive {
                    let tempDir = FileManager.default.temporaryDirectory
                        .appendingPathComponent("uishot-region-\(UUID().uuidString)", isDirectory: true)
                    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                    defer { try? FileManager.default.removeItem(at: tempDir) }

                    let req = FfiCaptureRequest(
                        url: effectiveUrl,
                        presetIds: [],
                        customPresets: [
                            FfiCustomPreset(
                                id: "region",
                                label: "Recorte",
                                targetWidth: UInt32(max(240, Int(cssSize.width.rounded()))),
                                targetHeight: UInt32(max(180, Int(cssSize.height.rounded()))),
                                preserveCssViewport: true
                            )
                        ],
                        themes: [themeSnapshot],
                        scale: captureScale,
                        waitMs: 0,
                        fullPage: false,
                        openSelector: nil,
                        cookieHeader: nil,
                        format: "png",
                        optimizePng: false,
                        concurrency: 1,
                        outputDir: tempDir.path,
                        inheritLiveCookies: true
                    )

                    if let capturedPath = try? await Self.captureSingleLivePNG(engine: engineRef, request: req),
                       let loaded = Self.loadCGImage(from: URL(fileURLWithPath: capturedPath)) {
                        sourceImage = loaded
                    } else if let fallbackImage {
                        sourceImage = fallbackImage
                    } else {
                        throw DesktopCaptureError.captureFailed("Não foi possível obter a imagem da página.")
                    }
                } else if let fallbackImage {
                    sourceImage = fallbackImage
                } else {
                    throw DesktopCaptureError.captureFailed("Abra uma página antes de capturar uma área.")
                }

                guard let cropped = Self.cropCGImage(sourceImage, normalizedRect: normRect) else {
                    throw DesktopCaptureError.captureFailed("Não foi possível recortar a área selecionada.")
                }

                let shot = try await Self.persistRegionShot(
                    cropped: cropped,
                    theme: themeSnapshot,
                    scale: captureScale,
                    cssWidth: max(1, Int((normRect.width * cssSize.width).rounded())),
                    cssHeight: max(1, Int((normRect.height * cssSize.height).rounded())),
                    runDir: runDir,
                    thumbsDir: thumbsDir
                )
                self.registerTimelineShot(shot, inSessionId: activeId)
                self.clearRegionSelection()
                self.isBusy = false
                if copyToClipboard {
                    self.copyShotToClipboard(shot)
                } else {
                    self.showFloatingCaptureStack = true
                }
            } catch {
                self.isBusy = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    nonisolated private static func captureSingleLivePNG(
        engine: UishotEngine,
        request: FfiCaptureRequest
    ) async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            let lock = NSLock()
            var finished = false
            var capturedPath: String?

            let bridge = CaptureCallbackBridge { event in
                switch event {
                case .shot(_, _, _, _, _, _, let shot):
                    lock.withLock {
                        capturedPath = shot.filePath
                    }
                case .done:
                    let (shouldResume, path) = lock.withLock { () -> (Bool, String?) in
                        guard !finished else { return (false, nil) }
                        finished = true
                        return (true, capturedPath)
                    }
                    if shouldResume {
                        continuation.resume(returning: path)
                    }
                case .cancelled:
                    let shouldResume = lock.withLock { () -> Bool in
                        guard !finished else { return false }
                        finished = true
                        return true
                    }
                    if shouldResume {
                        continuation.resume(returning: nil)
                    }
                case .error(let msg):
                    let shouldResume = lock.withLock { () -> Bool in
                        guard !finished else { return false }
                        finished = true
                        return true
                    }
                    if shouldResume {
                        continuation.resume(throwing: DesktopCaptureError.captureFailed(msg))
                    }
                default:
                    break
                }
            }
            _ = engine.liveCaptureBatch(request: request, listener: bridge)
        }
    }

    nonisolated private static func loadCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    nonisolated private static func cropCGImage(_ image: CGImage, normalizedRect: CGRect) -> CGImage? {
        let imgW = CGFloat(image.width)
        let imgH = CGFloat(image.height)
        guard imgW >= 2, imgH >= 2 else { return nil }
        let x = min(max(0, (normalizedRect.minX * imgW).rounded()), imgW - 1)
        let y = min(max(0, (normalizedRect.minY * imgH).rounded()), imgH - 1)
        let w = min(max(1, (normalizedRect.width * imgW).rounded()), imgW - x)
        let h = min(max(1, (normalizedRect.height * imgH).rounded()), imgH - y)
        return image.cropping(to: CGRect(x: x, y: y, width: w, height: h))
    }

    nonisolated private static func persistRegionShot(
        cropped: CGImage,
        theme: String,
        scale: UInt8,
        cssWidth: Int,
        cssHeight: Int,
        runDir: URL,
        thumbsDir: URL
    ) async throws -> StudioShot {
        try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            try fm.createDirectory(at: runDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: thumbsDir, withIntermediateDirectories: true)

            guard let pngData = DesktopLiveStreamEngine.encodePNG(cropped) else {
                throw DesktopCaptureError.captureFailed("Não foi possível codificar o recorte PNG.")
            }
            let baseName = "recorte-\(cropped.width)x\(cropped.height)"
            let fileURL = FlowProjectStore.uniqueURL(baseName: baseName, extension: "png", in: runDir)
            try pngData.write(to: fileURL, options: .atomic)

            let thumbURL = thumbsDir.appendingPathComponent(fileURL.deletingPathExtension().lastPathComponent + ".jpg")
            if let thumbData = DesktopLiveStreamEngine.encodeThumbnailJPEG(cropped, maxWidth: 480) {
                try? thumbData.write(to: thumbURL, options: .atomic)
            }
            let finalThumbPath = fm.fileExists(atPath: thumbURL.path) ? thumbURL.path : fileURL.path

            var shot = StudioShot(
                filename: fileURL.lastPathComponent,
                filePath: fileURL.path,
                thumbnailPath: finalThumbPath,
                mime: "image/png",
                presetId: "custom",
                theme: theme,
                scale: scale,
                cssWidth: UInt32(max(1, cssWidth)),
                cssHeight: UInt32(max(1, cssHeight)),
                pixelWidth: UInt32(cropped.width),
                pixelHeight: UInt32(cropped.height),
                bytesLen: UInt64(pngData.count),
                elapsedMs: 0
            )
            shot.customName = "Recorte · \(cropped.width)×\(cropped.height)"
            return shot
        }.value
    }

    func startCapture() {
        if isCountdownActive {
            cancelCaptureCountdown()
            return
        }
        if isRegionSelectionMode && regionSelectionRect != nil {
            captureSelectedRegion()
            return
        }
        if captureChannel == .desktop {
            guard !isBusy, desktopTarget != nil else { return }
            runWithOptionalTimer(isRecording: false) { [weak self] in
                self?.executeDesktopStillCapture()
            }
            return
        }
        guard !isBusy, canCapture else { return }
        showLibraryOverlay = false
        if selectedBrowserPath.isEmpty && !hasManagedBrowser && !autoDownloadFailed {
            pendingCaptureAfterDownload = true
            if !isDownloadingBrowser {
                installManagedBrowser(silent: true)
            }
            return
        }
        runWithOptionalTimer(isRecording: false) { [weak self] in
            self?.executeBrowserBatchCapture()
        }
    }

    private func executeBrowserBatchCapture() {
        guard !isBusy, canCapture else { return }
        showLibraryOverlay = false
        let rawUrl = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        errorMessage = nil
        savedAllFeedback = false
        lastCapturedUrl = rawUrl
        if !capturedUrls.contains(rawUrl) {
            capturedUrls.append(rawUrl)
        }
        isBusy = true
        showFloatingCaptureStack = true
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
        if isCountdownActive {
            cancelCaptureCountdown()
        }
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
        showFloatingCaptureStack = true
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

    func clearShots() {
        shots = []
        capturedUrls = []
        lastCapturedUrl = ""
        lastRunDirectory = nil
        hasUnsavedShots = false
        savedAllFeedback = false
        showFloatingCaptureStack = false
        statusText = ""
        if let idx = sessions.firstIndex(where: { $0.id == activeSessionId }) {
            let oldShots = sessions[idx].shots
            sessions[idx].shots = []
            sessions[idx].updatedAt = Date()
            persistSessionInBackground(sessions[idx])
            Task.detached {
                for shot in oldShots {
                    try? FileManager.default.removeItem(at: shot.fileURL)
                    try? FileManager.default.removeItem(at: shot.thumbURL)
                }
            }
        }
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
            hasUnsavedShots = false
            savedAllFeedback = false
            showFloatingCaptureStack = true
            let newShot = StudioShot(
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
            shots.append(newShot)
            if let idx = sessions.firstIndex(where: { $0.id == activeSessionId }) {
                sessions[idx].shots.append(newShot)
                sessions[idx].updatedAt = Date()
                persistSessionInBackground(sessions[idx])
            }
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

    // MARK: - Canal Tela e Janela (ScreenCaptureKit)

    func selectCaptureChannel(_ channel: CaptureSourceChannel) {
        guard channel != captureChannel else { return }
        if isRecordingFlow { return }
        cancelCaptureCountdown()
        captureChannel = channel
        errorMessage = nil
        clearRegionSelection()
        if channel == .browser {
            showDesktopPickerOverlay = false
            exitDesktopFloatingHUD(restoreMainWindow: false)
            isDesktopStreamActive = false
            Task {
                await desktopStream.stop()
            }
        } else {
            openDesktopPicker()
        }
        syncCameraPreviewState()
    }

    func openDesktopPicker() {
        guard !isRecordingFlow else { return }
        cancelCaptureCountdown()
        clearRegionSelection()
        showLibraryOverlay = false
        showDesktopPickerOverlay = true
        refreshDesktopSources()
        syncCameraPreviewState()
    }

    func refreshDesktopSources() {
        guard !isLoadingDesktopSources else { return }
        isLoadingDesktopSources = true
        desktopPermissionDenied = false
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await DesktopSourceDiscovery.loadSources(generateThumbnails: true)
                self.desktopDisplays = result.displays
                self.desktopWindows = result.windows
                self.desktopPermissionDenied = false
            } catch DesktopCaptureError.permissionDenied {
                self.desktopDisplays = []
                self.desktopWindows = []
                self.desktopPermissionDenied = true
            } catch {
                self.errorMessage = error.localizedDescription
            }
            self.isLoadingDesktopSources = false
        }
    }

    func selectDesktopTarget(_ target: DesktopCaptureTarget) {
        captureChannel = .desktop
        desktopTarget = target
        desktopHasExtractedPaletteForTarget = false
        showDesktopPickerOverlay = false
        errorMessage = nil
        desktopPreviewLogicalSize = target.logicalSize

        if let thumb = target.thumbnail,
           let cgThumb = thumb.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            extractPaletteFromDesktopImage(cgThumb)
        }

        switch target {
        case .display:
            desktopPreviewImage = nil
            desktopLiveFrameImage = nil
            isDesktopStreamActive = false
            Task {
                await desktopStream.stop()
            }
            enterDesktopFloatingHUD(hideMainWindow: true)

        case .window:
            exitDesktopFloatingHUD(restoreMainWindow: false)
            startDesktopWindowPreview(for: target)
        }
        syncCameraPreviewState()
    }

    func enterDesktopFloatingHUD(hideMainWindow: Bool) {
        guard let target = desktopTarget else { return }
        isDesktopFloatingHUDVisible = true
        desktopHUDController.show(vm: self, displayID: target.displayIDForScreen, hideMainWindow: hideMainWindow)
    }

    func recenterDesktopFloatingHUD() {
        desktopHUDController.recenterIfNeeded(displayID: desktopTarget?.displayIDForScreen)
    }

    func updateDesktopFloatingHUDSize(_ size: CGSize) {
        desktopHUDController.updateContentSize(size, displayID: desktopTarget?.displayIDForScreen)
    }

    func exitDesktopFloatingHUD(restoreMainWindow: Bool, openPicker: Bool = false) {
        cancelCaptureCountdown()
        clearRegionSelection()
        isDesktopFloatingHUDVisible = false
        desktopHudFeedbackTask?.cancel()
        desktopHudFeedback = nil
        desktopHUDController.hide(restoreMainWindow: restoreMainWindow)
        if openPicker {
            openDesktopPicker()
        }
    }

    func restoreMainWindowFromDockIfNeeded() {
        if isDesktopFloatingHUDVisible && !isRecordingFlow {
            exitDesktopFloatingHUD(restoreMainWindow: true)
        } else {
            desktopHUDController.restoreMainWindowIfHidden()
        }
    }

    func showDesktopHudFeedback(_ message: String) {
        desktopHudFeedbackTask?.cancel()
        desktopHudFeedback = message
        desktopHudFeedbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(2200))
            guard let self, self.desktopHudFeedback == message else { return }
            self.desktopHudFeedback = nil
        }
    }

    private func desktopMaxWidth(for quality: RecordingQuality) -> Int {
        switch quality {
        case .web: return 1440
        case .high: return 2560
        case .ultra: return 3840
        }
    }

    private func extractPaletteFromDesktopImage(_ cgImage: CGImage) {
        guard !desktopHasExtractedPaletteForTarget else { return }
        desktopHasExtractedPaletteForTarget = true
        desktopEncodeQueue.async { [weak self] in
            let palette = DesktopColorExtractor.extractPalette(from: cgImage, maxColors: 6)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pagePrimaryColors = palette
                self.hasExtractedPageColors = true
            }
        }
    }

    func startDesktopWindowPreview(for target: DesktopCaptureTarget? = nil) {
        guard let target = target ?? desktopTarget, target.isWindow else { return }
        let includeShadow = desktopIncludeWindowShadow
        let streamRef = desktopStream

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await streamRef.start(
                    target: target,
                    maxWidth: 2880,
                    fps: 24,
                    showsCursor: true,
                    includeWindowShadow: includeShadow,
                    onFrame: { [weak self] cgImage, logicalSize in
                        Task { @MainActor [weak self] in
                            guard let self, self.captureChannel == .desktop else { return }
                            self.desktopLiveFrameImage = cgImage
                            self.desktopPreviewImage = cgImage
                            self.desktopPreviewLogicalSize = logicalSize
                            self.extractPaletteFromDesktopImage(cgImage)
                        }
                    },
                    onStopped: { [weak self] err in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.isDesktopStreamActive = false
                            if let err {
                                self.errorMessage = "Preview da janela interrompido: \(err.localizedDescription)"
                            }
                        }
                    }
                )
                self.isDesktopStreamActive = true
            } catch DesktopCaptureError.permissionDenied {
                self.desktopPermissionDenied = true
                self.showDesktopPickerOverlay = true
                self.isDesktopStreamActive = false
            } catch {
                self.errorMessage = error.localizedDescription
                self.isDesktopStreamActive = false
            }
        }
    }

    func updateDesktopWindowPreviewSettings() {
        guard isDesktopStreamActive, !isRecordingFlow, let target = desktopTarget, target.isWindow else { return }
        let includeShadow = desktopIncludeWindowShadow
        let streamRef = desktopStream
        Task {
            await streamRef.update(
                maxWidth: 2880,
                fps: 24,
                showsCursor: true,
                includeWindowShadow: includeShadow
            )
        }
    }

    private func executeDesktopStillCapture() {
        guard !isBusy, let target = desktopTarget else { return }
        isBusy = true
        errorMessage = nil
        savedAllFeedback = false

        let scaleValue = max(1, min(3, desktopScale))
        let includeShadow = desktopIncludeWindowShadow
        let opaqueBg = desktopOpaqueWindowBackground
        let includeCursor = desktopShowSystemCursorInShot
        let fromHUD = isDesktopFloatingHUDVisible
        let rawUrl = "desktop://\(target.displayLabelForSession)"
        let active = ensureActiveSession(forUrl: rawUrl)
        let slug = target.sessionSlug
        runCounter += 1
        let runDir = active.folderURL
            .appendingPathComponent("shots", isDirectory: true)
            .appendingPathComponent(String(format: "run-%03d_%@", runCounter, slug), isDirectory: true)
        let thumbsDir = runDir.appendingPathComponent(".thumbs", isDirectory: true)
        let activeId = active.id
        let presetId = target.isDisplay ? "display" : "window"
        let logicalSize = target.logicalSize

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let cgImage = try await DesktopStillCapture.captureImage(
                    target: target,
                    scale: scaleValue,
                    includeWindowShadow: includeShadow,
                    opaqueWindowBackground: opaqueBg,
                    includeCursor: includeCursor
                )
                self.extractPaletteFromDesktopImage(cgImage)

                let shot = try await Task.detached(priority: .userInitiated) { () -> StudioShot in
                    let fm = FileManager.default
                    try fm.createDirectory(at: runDir, withIntermediateDirectories: true)
                    try fm.createDirectory(at: thumbsDir, withIntermediateDirectories: true)

                    guard let pngData = DesktopLiveStreamEngine.encodePNG(cgImage) else {
                        throw DesktopCaptureError.captureFailed("Não foi possível codificar PNG.")
                    }
                    let baseName = FlowProjectStore.sanitizeFilename(target.displayLabelForSession, fallback: presetId)
                    let fileURL = FlowProjectStore.uniqueURL(baseName: baseName, extension: "png", in: runDir)
                    try pngData.write(to: fileURL, options: .atomic)

                    let thumbURL = thumbsDir.appendingPathComponent(fileURL.deletingPathExtension().lastPathComponent + ".jpg")
                    if let thumbData = DesktopLiveStreamEngine.encodeThumbnailJPEG(cgImage, maxWidth: 480) {
                        try? thumbData.write(to: thumbURL, options: .atomic)
                    }

                    let finalThumbPath = fm.fileExists(atPath: thumbURL.path) ? thumbURL.path : fileURL.path
                    return StudioShot(
                        filename: fileURL.lastPathComponent,
                        filePath: fileURL.path,
                        thumbnailPath: finalThumbPath,
                        mime: "image/png",
                        presetId: presetId,
                        theme: "desktop",
                        scale: UInt8(scaleValue),
                        cssWidth: UInt32(max(2, Int(logicalSize.width.rounded()))),
                        cssHeight: UInt32(max(2, Int(logicalSize.height.rounded()))),
                        pixelWidth: UInt32(cgImage.width),
                        pixelHeight: UInt32(cgImage.height),
                        bytesLen: UInt64(pngData.count),
                        elapsedMs: 0
                    )
                }.value

                self.registerTimelineShot(shot, inSessionId: activeId)
                self.isBusy = false
                if fromHUD {
                    self.showDesktopHudFeedback("Print salvo na sessão")
                    QuickAccessModel.shared.present(CaptureItem(shot: shot))
                } else {
                    self.showFloatingCaptureStack = true
                }
            } catch DesktopCaptureError.permissionDenied {
                self.isBusy = false
                self.desktopPermissionDenied = true
                if fromHUD {
                    self.exitDesktopFloatingHUD(restoreMainWindow: true, openPicker: true)
                } else {
                    self.showDesktopPickerOverlay = true
                }
            } catch {
                self.isBusy = false
                self.errorMessage = error.localizedDescription
                if fromHUD {
                    self.showDesktopHudFeedback("Falha ao capturar")
                }
            }
        }
    }

    private func startDesktopFlowRecording() {
        guard let target = desktopTarget, !isRecordingFlow else { return }
        clearRegionSelection()
        showLibraryOverlay = false
        showDesktopPickerOverlay = false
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
        desktopLastEncodeUptime = -1
        recordedStepsCount = 0
        toolbarActionMode = .record
        isRecordingFlow = true
        micWarning = nil
        micInputLevel = 0
        isAudioRecordingActive = false
        isRecordingMicMuted = false
        systemAudioWarning = nil
        systemAudioLevel = 0
        isSystemAudioRecordingActive = false
        isRecordingSystemAudioMuted = false
        cameraWarning = nil
        desktopRecordingStartedFromHUD = isDesktopFloatingHUDVisible

        // Mostra HUD flutuante (ocultando a janela principal apenas para tela inteira).
        isDesktopFloatingHUDVisible = true
        desktopHUDController.show(
            vm: self,
            displayID: target.displayIDForScreen,
            hideMainWindow: target.isDisplay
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

        let targetMaxW = desktopMaxWidth(for: recordingQuality)
        let targetFps = recordingQuality.targetFps
        let minInterval = recordingQuality.minFrameInterval
        let maxFrames = recordingQuality.maxBufferedFrames
        let jpegQuality = Int(recordingQuality.jpegQuality)
        let showsCursor = !desktopHideSystemCursorInRecording
        let includeShadow = desktopIncludeWindowShadow
        let targetUrl = "desktop://\(target.displayLabelForSession)"
        let streamRef = desktopStream
        let wantsSystemAudio = isSystemAudioEnabled
        let systemAudioURL = wantsSystemAudio
            ? sessionDirectory.appendingPathComponent("flow-system-audio-\(UUID().uuidString).m4a")
            : nil
        if wantsSystemAudio {
            isSystemAudioRecordingActive = true
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await streamRef.start(
                    target: target,
                    maxWidth: targetMaxW,
                    fps: targetFps,
                    showsCursor: showsCursor,
                    includeWindowShadow: includeShadow,
                    capturesAudio: wantsSystemAudio,
                    systemAudioOutputURL: systemAudioURL,
                    onSystemAudioLevel: { [weak self] level in
                        Task { @MainActor [weak self] in
                            self?.systemAudioLevel = level
                        }
                    },
                    onSystemAudioWarning: { [weak self] msg in
                        Task { @MainActor [weak self] in
                            self?.systemAudioWarning = msg
                            self?.isSystemAudioRecordingActive = false
                            self?.systemAudioLevel = 0
                        }
                    },
                    onFrame: { [weak self] cgImage, logicalSize in
                        guard let self else { return }
                        let now = ProcessInfo.processInfo.systemUptime
                        Task { @MainActor [weak self] in
                            guard let self, self.isRecordingFlow else { return }
                            self.desktopLiveFrameImage = cgImage
                            self.desktopPreviewLogicalSize = logicalSize
                            if target.isWindow {
                                self.desktopPreviewImage = cgImage
                            }
                            self.extractPaletteFromDesktopImage(cgImage)
                            guard now - self.desktopLastEncodeUptime >= minInterval,
                                  self.recPageFrames.count < maxFrames else {
                                return
                            }
                            self.desktopLastEncodeUptime = now
                            let t = max(0, now - self.recordingStartUptime)
                            self.desktopEncodeQueue.async { [weak self] in
                                guard let jpeg = DesktopLiveStreamEngine.encodeJPEG(cgImage, quality: jpegQuality) else { return }
                                Task { @MainActor [weak self] in
                                    guard let self, self.isRecordingFlow else { return }
                                    self.recPageFrames.append(
                                        RecordedPageFrame(timestamp: t, jpegData: jpeg, cssSize: logicalSize)
                                    )
                                    self.lastRecordedFrameTime = t
                                    if self.recSteps.isEmpty {
                                        self.recSteps.append(
                                            RecordedFlowStep(
                                                id: UUID(),
                                                title: "Início",
                                                url: targetUrl,
                                                timestamp: 0,
                                                kind: .initial,
                                                clickCssPoint: nil,
                                                selector: nil,
                                                jpegData: jpeg,
                                                cssSize: logicalSize,
                                                isIncluded: true
                                            )
                                        )
                                        self.recordedStepsCount = self.recSteps.count
                                    }
                                }
                            }
                        }
                    },
                    onStopped: { [weak self] _ in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.isDesktopStreamActive = false
                            if self.isRecordingFlow {
                                self.stopDesktopFlowRecording()
                            }
                        }
                    }
                )
                self.isDesktopStreamActive = true
            } catch DesktopCaptureError.permissionDenied {
                self.stopDesktopFlowRecording()
                self.desktopPermissionDenied = true
                self.showDesktopPickerOverlay = true
            } catch {
                self.stopDesktopFlowRecording()
                self.errorMessage = error.localizedDescription
            }
        }

        // Polling de cursor e clique a 30 Hz sem exigir permissão de Acessibilidade / Input Monitoring.
        desktopCursorTask?.cancel()
        desktopCursorTask = Task { @MainActor [weak self] in
            var tick = 0
            var cachedFrame = DesktopLiveStreamEngine.liveCGFrame(for: target)
            var prevPressed = false
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard let self, self.isRecordingFlow else { return }
                tick += 1
                if tick % 5 == 0 {
                    let refreshed = DesktopLiveStreamEngine.liveCGFrame(for: target)
                    if refreshed.width >= 2 && refreshed.height >= 2 {
                        cachedFrame = refreshed
                    }
                }
                let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
                let appKitMouse = NSEvent.mouseLocation
                let cgX = appKitMouse.x
                let cgY = mainHeight - appKitMouse.y
                let relX = cgX - cachedFrame.minX
                let relY = cgY - cachedFrame.minY
                let isInside = cachedFrame.width > 0 && cachedFrame.height > 0
                    && relX >= 0 && relX <= cachedFrame.width
                    && relY >= 0 && relY <= cachedFrame.height
                let pressed = CGEventSource.buttonState(.combinedSessionState, button: .left)
                let t = self.recordingTimestamp()
                let pt = CGPoint(x: max(0, min(cachedFrame.width, relX)), y: max(0, min(cachedFrame.height, relY)))

                self.recCursorSamples.append(
                    RecordedCursorSample(
                        timestamp: t,
                        cssPoint: pt,
                        isVisible: isInside,
                        isPressed: pressed
                    )
                )

                if !prevPressed && pressed && isInside {
                    self.recClickEvents.append(RecordedClickEvent(timestamp: t, cssPoint: pt))
                    if let cgImg = self.desktopLiveFrameImage {
                        let stepIndex = self.recSteps.count + 1
                        let size = self.desktopPreviewLogicalSize
                        let quality = Int(self.recordingQuality.jpegQuality)
                        self.desktopEncodeQueue.async { [weak self] in
                            guard let jpeg = DesktopLiveStreamEngine.encodeJPEG(cgImg, quality: quality) else { return }
                            Task { @MainActor [weak self] in
                                guard let self, self.isRecordingFlow else { return }
                                self.recSteps.append(
                                    RecordedFlowStep(
                                        id: UUID(),
                                        title: "Clique \(stepIndex)",
                                        url: targetUrl,
                                        timestamp: t,
                                        kind: .click,
                                        clickCssPoint: pt,
                                        selector: nil,
                                        jpegData: jpeg,
                                        cssSize: size,
                                        isIncluded: true
                                    )
                                )
                                self.recordedStepsCount = self.recSteps.count
                            }
                        }
                    }
                }
                prevPressed = pressed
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

    private func stopDesktopFlowRecording() {
        guard isRecordingFlow else { return }
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        desktopCursorTask?.cancel()
        desktopCursorTask = nil

        let duration = max(0.3, recordingTimestamp())
        isRecordingFlow = false
        isAudioRecordingActive = false
        isRecordingMicMuted = false
        isSystemAudioRecordingActive = false
        isRecordingSystemAudioMuted = false
        systemAudioLevel = 0
        isWebcamActive = false
        liveWebcamImage = nil
        micInputLevel = 0
        recordingElapsed = duration

        if let cam = cameraRecorder {
            cam.stop()
            cameraRecorder = nil
        }

        isDesktopFloatingHUDVisible = false
        desktopHudFeedbackTask?.cancel()
        desktopHudFeedback = nil
        desktopHUDController.hide(restoreMainWindow: true)

        let streamRef = desktopStream
        isDesktopStreamActive = false

        let startedAt = recordingStartedAtDate
        let logicalSize = desktopPreviewLogicalSize
        let label = desktopTarget?.displayLabelForSession ?? "Tela"
        let baseUrl = "desktop://\(label)"
        let presetId = (desktopTarget?.isDisplay ?? true) ? "display" : "window"
        let colors = pagePrimaryColors
        let frames = recPageFrames
        let camFrames = recCameraFrames
        let cursors = recCursorSamples
        let clicks = recClickEvents
        let steps = recSteps
        let recorder = audioRecorder
        audioRecorder = nil

        let takeId = UUID()
        let takeName = defaultTakeName(for: baseUrl)

        let finalize: @MainActor (URL?, URL?) -> Void = { [weak self] savedAudioURL, savedSystemAudioURL in
            guard let self else { return }
            let session = RecordedFlowSession(
                id: takeId,
                name: takeName,
                projectFolderURL: nil,
                startedAt: startedAt,
                duration: duration,
                cssSize: logicalSize,
                baseUrl: baseUrl,
                theme: "desktop",
                presetId: presetId,
                pageColors: colors,
                audioURL: savedAudioURL,
                systemAudioURL: savedSystemAudioURL,
                transcript: [],
                pageFrames: frames,
                cameraFrames: camFrames,
                cursorSamples: cursors,
                clickEvents: clicks,
                steps: steps
            )
            self.lastRecordedFlow = session
            self.activeAutoZoomSegments = []
            self.activeAutoZoomConfig = AutoZoomConfig()
            self.activeAudioMixConfig = AudioMixConfig()
            if !frames.isEmpty {
                self.showFlowReviewSheet = true
                self.autoSaveNewRecording(session)
            }
        }

        Task { @MainActor in
            let savedSystemAudioURL = await streamRef.stop()
            let savedMicURL: URL?
            if let recorder {
                savedMicURL = await recorder.stop()
            } else {
                savedMicURL = nil
            }
            finalize(savedMicURL, savedSystemAudioURL)
        }
    }

    func cleanupSessionFiles() {
        desktopCursorTask?.cancel()
        desktopCursorTask = nil
        desktopRegionOverlayController.hide()
        desktopHUDController.hide(restoreMainWindow: false)
        Task {
            await desktopStream.stop()
        }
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
        let pb = NSPasteboard.general
        let item = NSPasteboardItem()
        let fileURL = shot.fileURL
        item.setData(fileURL.dataRepresentation, forType: .fileURL)

        if shot.filePath.lowercased().hasSuffix(".png"),
           let rawPng = try? Data(contentsOf: fileURL) {
            item.setData(rawPng, forType: .png)
        } else if let image = NSImage(contentsOfFile: shot.filePath),
                  let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let pngData = rep.representation(using: .png, properties: [:]) {
            item.setData(pngData, forType: .png)
        }

        pb.clearContents()
        pb.writeObjects([item])
        showClipboardFeedback("Imagem copiada para colar")
    }

    func revealInFinder(_ shot: StudioShot) {
        NSWorkspace.shared.activateFileViewerSelecting([shot.fileURL])
    }

    deinit {
        engine.liveClose()
    }
}
