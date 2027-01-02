import AppKit
import AVFoundation
import AVKit
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

enum FlowReviewTab: String, CaseIterable, Identifiable {
    case edit = "Editar"
    case preview = "Visualizar"
    case export = "Exportar"
    var id: String { rawValue }
}

private enum CutInspectorCategory: String, CaseIterable, Identifiable {
    case pointer
    case webcam
    case audio
    case output

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pointer: return "Mouse"
        case .webcam: return "Webcam"
        case .audio: return "Áudio"
        case .output: return "Saída"
        }
    }

    var icon: String {
        switch self {
        case .pointer: return "cursorarrow.motionlines"
        case .webcam: return "video.fill"
        case .audio: return "waveform"
        case .output: return "slider.horizontal.3"
        }
    }
}

@Observable
@MainActor
final class FlowEditorHeaderState {
    var isHeaderVisible: Bool = false
    var selectedTab: FlowReviewTab = .edit
    var sessionNameDraft: String = ""
    var subtitleText: String = ""
    var isExportingBundle: Bool = false
    var bundleProgress: Double = 0
    var bundleStatusLabel: String = ""
    var exportedBundleURL: URL? = nil
    var exportedBundleSizeText: String = ""
    var isPreparingShare: Bool = false
    var shareProgress: Double = 0
    var shareItems: [URL] = []
    var canShareOrZip: Bool = false
    var canCopyMedia: Bool = false
    var projectFolderURL: URL? = nil
    var hasFlowSession: Bool = false
    var isTrimmed: Bool = false
    var isExportingMedia: Bool = false
    var exportProgress: Double = 0
    var exportStatusLabel: String = ""
    var isCopyingMedia: Bool = false
    var copyMediaProgress: Double = 0
    var savedSessionBadgeText: String? = nil
    var savedSessionTooltip: String = ""

    var onClose: (() -> Void)?
    var onCommitName: (() -> Void)?
    var onShare: (() -> Void)?
    var onExportZip: (() -> Void)?
    var onCopyGif: (() -> Void)?
    var onCopyMp4: (() -> Void)?
    var onSaveGifToSession: (() -> Void)?
    var onSaveMp4ToSession: (() -> Void)?
    var onExportMp4ToFolder: (() -> Void)?
    var onExportGifToFolder: (() -> Void)?
    var onOpenSavedSession: (() -> Void)?
    var onRequestDelete: (() -> Void)?

    func resetActions() {
        isHeaderVisible = false
        onClose = nil
        onCommitName = nil
        onShare = nil
        onExportZip = nil
        onCopyGif = nil
        onCopyMp4 = nil
        onSaveGifToSession = nil
        onSaveMp4ToSession = nil
        onExportMp4ToFolder = nil
        onExportGifToFolder = nil
        onOpenSavedSession = nil
        onRequestDelete = nil
    }
}

struct FlowEditorLeadingToolbarView: View {
    @Bindable var header: FlowEditorHeaderState

    var body: some View {
        HStack(spacing: 12) {
            Button {
                header.onClose?()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInk)
                    .frame(width: 36, height: 36)
                    .modifier(FlowGlassCircleModifier())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Fechar ilha de edição (Esc)")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    TextField("Nome da sessão", text: $header.sessionNameDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .frame(minWidth: 90, maxWidth: 190, alignment: .leading)
                        .onSubmit {
                            header.onCommitName?()
                        }
                    Image(systemName: "pencil")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.uishotInkMuted)
                }
                if !header.subtitleText.isEmpty {
                    Text(header.subtitleText)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Color.uishotInkSecondary)
                        .lineLimit(1)
                }
            }
        }
        .opacity(header.isHeaderVisible ? 1 : 0)
        .animation(.easeOut(duration: 0.26), value: header.isHeaderVisible)
    }
}

struct FlowEditorCenterToolbarView: View {
    @Bindable var header: FlowEditorHeaderState

    var body: some View {
        FlowIslandTabControl(selection: $header.selectedTab)
            .fixedSize()
            .opacity(header.isHeaderVisible ? 1 : 0)
            .animation(.easeOut(duration: 0.26), value: header.isHeaderVisible)
    }
}

struct FlowEditorTrailingToolbarView: View {
    @Bindable var header: FlowEditorHeaderState

    private var isBusy: Bool {
        header.isExportingBundle || header.isExportingMedia || header.isCopyingMedia || header.isPreparingShare
    }

    private var activeProgressLabel: String {
        if header.isExportingBundle {
            let pct = Int((header.bundleProgress * 100).rounded())
            return header.bundleStatusLabel.isEmpty ? "ZIP \(pct)%" : "\(header.bundleStatusLabel) \(pct)%"
        }
        if header.isExportingMedia {
            let pct = Int((header.exportProgress * 100).rounded())
            return header.exportStatusLabel.isEmpty ? "\(pct)%" : "\(header.exportStatusLabel) \(pct)%"
        }
        if header.isCopyingMedia {
            let pct = Int((header.copyMediaProgress * 100).rounded())
            return "Copiando \(pct)%"
        }
        if header.shareProgress > 0 {
            return "Preparando \(Int((header.shareProgress * 100).rounded()))%"
        }
        return "Preparando…"
    }

    var body: some View {
        HStack(spacing: 8) {
            if isBusy {
                HStack(spacing: 8) {
                    if header.isExportingBundle {
                        ProgressView(value: header.bundleProgress)
                            .frame(width: 72)
                    } else if header.isExportingMedia {
                        ProgressView(value: header.exportProgress)
                            .frame(width: 72)
                    } else if header.isCopyingMedia {
                        ProgressView(value: header.copyMediaProgress)
                            .frame(width: 72)
                    } else if header.shareProgress > 0 {
                        ProgressView(value: header.shareProgress)
                            .frame(width: 72)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(activeProgressLabel)
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.uishotInk)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .modifier(FlowGlassCapsuleModifier())
            } else {
                if let savedText = header.savedSessionBadgeText {
                    Button {
                        header.onOpenSavedSession?()
                    } label: {
                        Label(savedText, systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.green)
                            .padding(.horizontal, 11)
                            .frame(height: 36)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.green.opacity(0.16))
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.green.opacity(0.35), lineWidth: 0.75)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(header.savedSessionTooltip)
                } else if let bundleURL = header.exportedBundleURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([bundleURL])
                    } label: {
                        Label(
                            header.exportedBundleSizeText.isEmpty ? "ZIP" : "ZIP · \(header.exportedBundleSizeText)",
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.green)
                        .padding(.horizontal, 11)
                        .frame(height: 36)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.green.opacity(0.16))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.green.opacity(0.35), lineWidth: 0.75)
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Mostrar pacote .ZIP no Finder")
                }

                if let folderURL = header.projectFolderURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([folderURL])
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("Ver na pasta")
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Color.uishotInk)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .modifier(FlowGlassCapsuleModifier(isInteractive: true))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Mostrar pasta no Finder")
                }

                if header.selectedTab != .export {
                    Menu {
                        Section("Salvar na sessão") {
                            Button {
                                header.onSaveMp4ToSession?()
                            } label: {
                                Label(header.isTrimmed ? "Corte em MP4" : "Vídeo (MP4)", systemImage: "film")
                            }
                            Button {
                                header.onSaveGifToSession?()
                            } label: {
                                Label(header.isTrimmed ? "Corte em GIF" : "GIF", systemImage: "photo.on.rectangle")
                            }
                        }

                        Section("Exportar em pasta") {
                            Button {
                                header.onExportMp4ToFolder?()
                            } label: {
                                Label(header.isTrimmed ? "Corte em MP4…" : "Vídeo (MP4)…", systemImage: "folder")
                            }
                            Button {
                                header.onExportGifToFolder?()
                            } label: {
                                Label(header.isTrimmed ? "Corte em GIF…" : "GIF…", systemImage: "folder")
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("Exportação rápida")
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .opacity(0.82)
                        }
                        .foregroundStyle(header.canCopyMedia ? Color.white : Color.primary.opacity(0.42))
                        .padding(.horizontal, 13)
                        .frame(height: 36)
                        .background(
                            Capsule(style: .continuous)
                                .fill(header.canCopyMedia ? Color.uishotBrand : Color.primary.opacity(0.08))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    header.canCopyMedia ? Color.white.opacity(0.24) : Color.primary.opacity(0.10),
                                    lineWidth: 0.75
                                )
                        )
                        .shadow(color: header.canCopyMedia ? .black.opacity(0.22) : .clear, radius: 4, y: 1)
                        .contentShape(Capsule())
                    }
                    .tint(Color.uishotInk)
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(!header.canCopyMedia)
                    .help("Exportação rápida em MP4 ou GIF")
                }
            }
        }
        .background(MacSharePickerAnchor(items: $header.shareItems))
        .opacity(header.isHeaderVisible ? 1 : 0)
        .animation(.easeOut(duration: 0.26), value: header.isHeaderVisible)
    }
}

struct FlowReviewSheet: View {
    @Bindable var vm: StudioViewModel
    @Bindable var header: FlowEditorHeaderState

    @State private var stepsDraft: [RecordedFlowStep] = []
    @State private var selectedStepId: UUID?
    @State private var includePointerInPrints: Bool = false
    @State private var isPlayingSteps: Bool = false
    @State private var stepsPlayTask: Task<Void, Never>?

    @State private var exportPreset: FlowExportPreset = .retina
    @State private var exportedFileSizeText: String = ""
    @State private var savedSessionMedia: (sessionId: UUID, media: StudioExportedMedia)?
    @State private var isPlaying: Bool = true
    @State private var playhead: TimeInterval = 0
    @State private var exportedGifURL: URL?
    @State private var exportError: String?

    @State private var includeAudioInExport: Bool = true
    @State private var audioMixConfig = AudioMixConfig()
    @State private var includeSubtitlesInExport: Bool = true
    @State private var transcriptSegments: [TranscriptSegment] = []
    @State private var isTranscribing: Bool = false
    @State private var transcriptError: String?
    @State private var copyFeedbackText: String?
    @State private var audioPlayer: AVAudioPlayer?
    @State private var systemAudioPlayer: AVAudioPlayer?
    @State private var isAudioOnlyPlaying: Bool = false
    @State private var audioOnlyTime: TimeInterval = 0
    @State private var audioOnlyTimerTask: Task<Void, Never>?

    @State private var hexDraft: String = "#FF6543"
    @State private var didSaveOnClose: Bool = false
    @State private var contentRevealed: Bool = false
    @State private var appearChoreographyTask: Task<Void, Never>?

    @State private var showDeleteTakeAlert: Bool = false
    @State private var mediaCopyFeedback: String?
    @State private var previewSelection: PreviewSelection = .main
    @State private var exportTargetSegmentId: UUID? = nil

    @State private var trimStart: TimeInterval = 0
    @State private var trimEnd: TimeInterval = 0.3
    @State private var segments: [TimelineSegment] = []
    @State private var selectedSegmentId: UUID? = nil
    @State private var playbackSpeed: Double = 1.0
    @State private var loopPlayback: Bool = true
    @State private var undoStack: [TimelineEditSnapshot] = []
    @State private var redoStack: [TimelineEditSnapshot] = []
    @State private var showShortcutsPopover: Bool = false
    @State private var activeViewerTool: ViewerEditTool = .none
    @State private var timelineZoom: CGFloat = 1.0
    @State private var waveformPeaks: [Float] = []
    @State private var systemWaveformPeaks: [Float] = []
    @State private var filmstripThumbs: [NSImage] = []
    @State private var webcamThumbs: [NSImage] = []
    @State private var cutFeedbackText: String?
    @State private var lastVisiblePointerStyle: PointerStyle = .agent
    @State private var timelineAssetsTask: Task<Void, Never>?
    @State private var cutInspectorCategory: CutInspectorCategory = .pointer
    @State private var autoZoomSegments: [AutoZoomSegment] = []
    @State private var autoZoomConfig = AutoZoomConfig()
    @State private var selectedAutoZoomId: UUID? = nil
    @State private var editingAutoZoomId: UUID? = nil
    @Namespace private var cutCategoryNamespace

    private enum PreviewSelection: Hashable {
        case main
        case segment(UUID)
        case savedExport(UUID)
    }

    private enum ViewerEditTool: Equatable {
        case none
        case crop
        case zoom
        case caption
    }

    private struct TimelineEditSnapshot: Equatable {
        let trimStart: TimeInterval
        let trimEnd: TimeInterval
        let segments: [TimelineSegment]
        let playbackSpeed: Double
        let autoZoomSegments: [AutoZoomSegment]
    }

    private let playbackSpeedOptions: [Double] = [0.5, 1.0, 1.25, 1.5, 2.0]
    private let zoomSteps: [CGFloat] = [1.0, 2.0, 3.0, 4.0]

    private var flowSession: RecordedFlowSession? {
        vm.lastRecordedFlow
    }

    private var fullDuration: TimeInterval {
        max(0.3, flowSession?.duration ?? 0.3)
    }

    private var isTrimmed: Bool {
        trimStart > 0.05 || trimEnd < fullDuration - 0.05
    }

    private var activeTrimRange: ClosedRange<TimeInterval> {
        let s = max(0, min(fullDuration - 0.25, trimStart))
        let e = max(s + 0.25, min(fullDuration, trimEnd))
        return s...e
    }

    private var activeTrimDuration: TimeInterval {
        max(0.25, activeTrimRange.upperBound - activeTrimRange.lowerBound)
    }

    private var activeKeptSegments: [ClosedRange<TimeInterval>] {
        let trim = activeTrimRange
        if segments.isEmpty { return [trim] }
        let kept = segments.compactMap { seg -> ClosedRange<TimeInterval>? in
            guard !seg.isRemoved else { return nil }
            let lo = max(seg.start, trim.lowerBound)
            let hi = min(seg.end, trim.upperBound)
            guard hi - lo >= 0.1 else { return nil }
            return lo...hi
        }.sorted { $0.lowerBound < $1.lowerBound }
        return kept.isEmpty ? [trim] : kept
    }

    private var hasRemovedSegments: Bool {
        segments.contains(where: \.isRemoved)
    }

    private var removedSegmentsCount: Int {
        segments.filter(\.isRemoved).count
    }

    private var hasTimelineEdits: Bool {
        isTrimmed || hasRemovedSegments || abs(playbackSpeed - 1.0) > 0.01 || segments.contains(where: \.hasVisualEdits)
    }

    private var activeEditedDuration: TimeInterval {
        FlowTimelineMapper.totalOutputDuration(segments: activeKeptSegments, speed: playbackSpeed)
    }

    private var nonRemovedSegments: [TimelineSegment] {
        segments.filter { !$0.isRemoved }
    }

    private var savedExportsForCurrentTake: [(sessionId: UUID, media: StudioExportedMedia)] {
        guard let takeId = flowSession?.id else { return [] }
        var items: [(sessionId: UUID, media: StudioExportedMedia)] = []
        for sessionRecord in vm.sessions {
            for exp in sessionRecord.exports where exp.sourceTakeId == takeId {
                items.append((sessionRecord.id, exp))
            }
        }
        return items.sorted { $0.media.createdAt > $1.media.createdAt }
    }

    private var activePreviewSegment: TimelineSegment? {
        guard case .segment(let segId) = previewSelection else { return nil }
        return nonRemovedSegments.first(where: { $0.id == segId })
    }

    private var activeSavedExport: (sessionId: UUID, media: StudioExportedMedia)? {
        guard case .savedExport(let exportId) = previewSelection else { return nil }
        return savedExportsForCurrentTake.first(where: { $0.media.id == exportId })
    }

    private var resolvedPreviewRange: ClosedRange<TimeInterval> {
        if let seg = activePreviewSegment {
            let lo = max(0, seg.start)
            let hi = max(lo + 0.25, seg.end)
            return lo...hi
        }
        return activeTrimRange
    }

    private var resolvedPreviewKeptSegments: [ClosedRange<TimeInterval>] {
        if let seg = activePreviewSegment {
            let lo = max(0, seg.start)
            let hi = max(lo + 0.25, seg.end)
            return [lo...hi]
        }
        return activeKeptSegments
    }

    private var activeHeaderTrimRange: ClosedRange<TimeInterval>? {
        if header.selectedTab == .preview, let seg = activePreviewSegment {
            let lo = max(0, seg.start)
            let hi = max(lo + 0.25, seg.end)
            return lo...hi
        }
        return isTrimmed ? activeTrimRange : nil
    }

    private var activeHeaderKeptSegments: [ClosedRange<TimeInterval>]? {
        if header.selectedTab == .preview, let seg = activePreviewSegment {
            let lo = max(0, seg.start)
            let hi = max(lo + 0.25, seg.end)
            return [lo...hi]
        }
        return (isTrimmed || hasRemovedSegments) ? activeKeptSegments : nil
    }

    private var activeHeaderTimelineSegments: [TimelineSegment] {
        segments
    }

    private var activeHeaderSpeed: Double {
        playbackSpeed
    }

    private var activeSegmentIndex: Int? {
        guard !segments.isEmpty else { return nil }
        if let id = selectedSegmentId, let idx = segments.firstIndex(where: { $0.id == id }) {
            return idx
        }
        if let idx = segments.firstIndex(where: { playhead >= $0.start && playhead <= $0.end }) {
            return idx
        }
        return 0
    }

    private var activeSegmentNumber: Int {
        (activeSegmentIndex ?? 0) + 1
    }

    private var selectedOrPlayheadSegment: TimelineSegment? {
        if let id = selectedSegmentId, let match = segments.first(where: { $0.id == id }) {
            return match
        }
        return segments.first { playhead >= $0.start && playhead <= $0.end } ?? segments.first
    }

    private var includedCount: Int {
        stepsDraft.filter(\.isIncluded).count
    }

    private func syncHeaderMeta() {
        if let flow = flowSession {
            let savedHint = flow.projectFolderURL != nil ? " · Salvo" : ""
            header.subtitleText = "\(stepsDraft.count) \(stepsDraft.count == 1 ? "passo" : "passos") · \(String(format: "%.1fs", flow.duration))\(savedHint)"
            header.hasFlowSession = true
            header.projectFolderURL = flow.projectFolderURL
            let hasFrames = !flow.pageFrames.isEmpty
            let isPreviewSegment = (header.selectedTab == .preview && activePreviewSegment != nil)
            header.isTrimmed = isPreviewSegment || hasTimelineEdits
            header.canShareOrZip = !header.isExportingMedia && !header.isExportingBundle && (hasFrames || !stepsDraft.filter(\.isIncluded).isEmpty)
            header.canCopyMedia = !header.isCopyingMedia && !header.isExportingMedia && !header.isExportingBundle && hasFrames
        } else {
            header.subtitleText = ""
            header.hasFlowSession = false
            header.projectFolderURL = nil
            header.isTrimmed = false
            header.canShareOrZip = false
            header.canCopyMedia = false
        }
    }

    private func wireHeaderActions() {
        header.onClose = { closeEditor() }
        header.onCommitName = {
            vm.saveCurrentFlowEdits(
                name: header.sessionNameDraft,
                steps: stepsDraft,
                transcript: transcriptSegments,
                exportPreset: exportPreset,
                autoZoomSegments: autoZoomSegments,
                autoZoomConfig: autoZoomConfig,
                audioMixConfig: audioMixConfig
            )
            syncHeaderMeta()
        }
        header.onShare = { shareCurrentContent() }
        header.onExportZip = { exportProjectZip() }
        header.onCopyGif = {
            copyFlowToClipboard(
                asGif: true,
                trimRange: activeHeaderTrimRange,
                keptSegments: activeHeaderKeptSegments,
                timelineSegments: activeHeaderTimelineSegments,
                playbackSpeed: activeHeaderSpeed
            )
        }
        header.onCopyMp4 = {
            copyFlowToClipboard(
                asGif: false,
                trimRange: activeHeaderTrimRange,
                keptSegments: activeHeaderKeptSegments,
                timelineSegments: activeHeaderTimelineSegments,
                playbackSpeed: activeHeaderSpeed
            )
        }
        header.onSaveGifToSession = {
            saveToSession(
                kind: .gif,
                trimRange: activeHeaderTrimRange,
                keptSegments: activeHeaderKeptSegments,
                timelineSegments: activeHeaderTimelineSegments,
                playbackSpeed: activeHeaderSpeed
            )
        }
        header.onSaveMp4ToSession = {
            saveToSession(
                kind: .mp4,
                trimRange: activeHeaderTrimRange,
                keptSegments: activeHeaderKeptSegments,
                timelineSegments: activeHeaderTimelineSegments,
                playbackSpeed: activeHeaderSpeed
            )
        }
        header.onExportMp4ToFolder = {
            exportMp4(
                trimRange: activeHeaderTrimRange,
                keptSegments: activeHeaderKeptSegments,
                timelineSegments: activeHeaderTimelineSegments,
                playbackSpeed: activeHeaderSpeed
            )
        }
        header.onExportGifToFolder = {
            exportGif(
                trimRange: activeHeaderTrimRange,
                keptSegments: activeHeaderKeptSegments,
                timelineSegments: activeHeaderTimelineSegments,
                playbackSpeed: activeHeaderSpeed
            )
        }
        header.onOpenSavedSession = {
            guard let saved = savedSessionMedia else { return }
            persistAndCleanup()
            vm.showFlowReviewSheet = false
            vm.openedLibrarySessionId = saved.sessionId
            vm.showLibraryOverlay = true
        }
        header.onRequestDelete = { showDeleteTakeAlert = true }
    }

    private func persistAndCleanup() {
        appearChoreographyTask?.cancel()
        appearChoreographyTask = nil
        timelineAssetsTask?.cancel()
        timelineAssetsTask = nil
        if !didSaveOnClose {
            didSaveOnClose = true
            vm.saveCurrentFlowEdits(
                name: header.sessionNameDraft,
                steps: stepsDraft,
                transcript: transcriptSegments,
                exportPreset: exportPreset,
                autoZoomSegments: autoZoomSegments,
                autoZoomConfig: autoZoomConfig,
                audioMixConfig: audioMixConfig
            )
        }
        stopStepsPlayback()
        stopAllAudio()
        isPlaying = false
    }

    private func closeEditor() {
        persistAndCleanup()
        header.isHeaderVisible = false
        contentRevealed = false
        vm.showFlowReviewSheet = false
    }

    private func handleAppear() {
        didSaveOnClose = false
        header.isHeaderVisible = false
        contentRevealed = false
        header.selectedTab = .edit
        previewSelection = .main
        exportTargetSegmentId = nil
        header.sessionNameDraft = vm.lastRecordedFlow?.name ?? "Take"
        header.exportedBundleURL = nil
        header.exportedBundleSizeText = ""
        header.isExportingBundle = false
        header.bundleProgress = 0
        header.bundleStatusLabel = ""
        header.isPreparingShare = false
        header.shareProgress = 0
        header.shareItems = []
        header.isTrimmed = false
        header.isExportingMedia = false
        header.exportProgress = 0
        header.exportStatusLabel = ""
        header.isCopyingMedia = false
        header.copyMediaProgress = 0
        header.savedSessionBadgeText = nil
        header.savedSessionTooltip = ""
        savedSessionMedia = nil
        stepsDraft = vm.lastRecordedFlow?.steps ?? []
        selectedStepId = stepsDraft.first?.id
        transcriptSegments = vm.lastRecordedFlow?.transcript ?? []
        exportPreset = vm.activeFlowExportPreset
        exportedFileSizeText = ""
        hexDraft = vm.pointerConfig.hexColor
        if vm.pointerConfig.style != .hidden {
            lastVisiblePointerStyle = vm.pointerConfig.style
        }
        playhead = 0
        isPlaying = false
        let duration = max(0.3, vm.lastRecordedFlow?.duration ?? 0.3)
        trimStart = 0
        trimEnd = duration
        segments = [TimelineSegment(id: UUID(), start: 0, end: duration, isRemoved: false)]
        selectedSegmentId = nil
        playbackSpeed = 1.0
        loopPlayback = true
        undoStack = []
        redoStack = []
        showShortcutsPopover = false
        activeViewerTool = .none
        timelineZoom = 1.0
        waveformPeaks = []
        systemWaveformPeaks = []
        filmstripThumbs = []
        webcamThumbs = []
        cutFeedbackText = nil
        cutInspectorCategory = .pointer
        audioMixConfig = vm.activeAudioMixConfig
        includeAudioInExport = audioMixConfig.includeMic || audioMixConfig.includeSystemAudio
        autoZoomConfig = vm.activeAutoZoomConfig
        selectedAutoZoomId = nil
        editingAutoZoomId = nil
        if !vm.activeAutoZoomSegments.isEmpty {
            autoZoomSegments = vm.activeAutoZoomSegments
        } else if let session = vm.lastRecordedFlow, !session.clickEvents.isEmpty {
            autoZoomSegments = AutoZoomGenerator.generate(
                clicks: session.clickEvents,
                cssSize: session.cssSize,
                duration: max(0.3, session.duration),
                config: autoZoomConfig,
                acceptedByDefault: false
            )
        } else {
            autoZoomSegments = []
        }
        wireHeaderActions()
        syncHeaderMeta()

        timelineAssetsTask?.cancel()
        if let sessionSnapshot = vm.lastRecordedFlow {
            timelineAssetsTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(110))
                guard !Task.isCancelled else { return }
                let loaded = await Task.detached(priority: .utility) {
                    let screenThumbs = Self.sampleThumbnails(
                        from: sessionSnapshot.pageFrames.map(\.jpegData),
                        targetCount: 24,
                        maxPixelSize: 180
                    )
                    let camThumbs = Self.sampleThumbnails(
                        from: sessionSnapshot.cameraFrames.map(\.jpegData),
                        targetCount: 20,
                        maxPixelSize: 80
                    )
                    var peaks: [Float] = []
                    if let audioURL = sessionSnapshot.audioURL {
                        peaks = await FlowAudioWaveform.extractPeaks(from: audioURL, barCount: 200)
                    }
                    var sysPeaks: [Float] = []
                    if let sysURL = sessionSnapshot.systemAudioURL {
                        sysPeaks = await FlowAudioWaveform.extractPeaks(from: sysURL, barCount: 200)
                    }
                    return (screenThumbs, camThumbs, peaks, sysPeaks)
                }.value
                guard !Task.isCancelled else { return }
                self.filmstripThumbs = loaded.0.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
                self.webcamThumbs = loaded.1.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
                self.waveformPeaks = loaded.2
                self.systemWaveformPeaks = loaded.3
            }
        }

        appearChoreographyTask?.cancel()
        appearChoreographyTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.32)) {
                contentRevealed = true
            }
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.26)) {
                header.isHeaderVisible = true
            }
            try? await Task.sleep(for: .milliseconds(130))
            guard !Task.isCancelled else { return }
            prepareAudioPlayer()
        }
    }

    private func handleRecordedStepsCountChange() {
        guard let latest = vm.lastRecordedFlow?.steps else { return }
        for idx in stepsDraft.indices {
            if let updated = latest.first(where: { $0.id == stepsDraft[idx].id }) {
                if stepsDraft[idx].title.hasPrefix("Clique ") && !updated.title.hasPrefix("Clique ") {
                    stepsDraft[idx].title = updated.title
                }
                stepsDraft[idx].jpegData = updated.jpegData
                stepsDraft[idx].selector = updated.selector
            }
        }
        syncHeaderMeta()
    }

    private func handleTabChange(_ newTab: FlowReviewTab) {
        stopStepsPlayback()
        stopAudioOnlyPlayback()
        isPlaying = false
        pauseAllVideoAudio()

        switch newTab {
        case .edit:
            break
        case .preview:
            if case .segment(let id) = previewSelection,
               !nonRemovedSegments.contains(where: { $0.id == id }) {
                previewSelection = .main
            } else if case .savedExport(let id) = previewSelection,
                      !savedExportsForCurrentTake.contains(where: { $0.media.id == id }) {
                previewSelection = .main
            }
            if activeSavedExport == nil {
                let range = resolvedPreviewRange
                if playhead < range.lowerBound || playhead > range.upperBound {
                    playhead = range.lowerBound
                }
                isPlaying = true
                syncVideoAudio(playing: true, at: playhead)
            }
        case .export:
            if let targetId = exportTargetSegmentId,
               !nonRemovedSegments.contains(where: { $0.id == targetId }) {
                exportTargetSegmentId = nil
            }
        }
        syncHeaderMeta()
    }

    private func handleDeleteConfirmed() {
        guard let session = flowSession else { return }
        didSaveOnClose = true
        appearChoreographyTask?.cancel()
        appearChoreographyTask = nil
        header.isHeaderVisible = false
        contentRevealed = false
        stopStepsPlayback()
        stopAllAudio()
        isPlaying = false
        vm.deleteTake(id: session.id, folderURL: session.projectFolderURL)
        vm.showFlowReviewSheet = false
    }

    private var editorLayout: some View {
        VStack(spacing: 0) {
            // Atalho Esc global para fechar a ilha de edição
            Button("") {
                closeEditor()
            }
            .keyboardShortcut(.escape, modifiers: [])
            .opacity(0)
            .frame(width: 0, height: 0)

            // Corpo principal logo abaixo da barra de título unificada do macOS
            Group {
                switch header.selectedTab {
                case .edit:
                    cutEditorPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .preview:
                    previewPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .export:
                    exportTabPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.top, 60)
            .opacity(contentRevealed ? 1 : 0)
            .offset(y: contentRevealed ? 0 : 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // Fundo ambiente desfocado preenchendo toda a janela, inclusive atrás dos semáforos
            FlowAmbientBackdrop(
                jpegData: flowSession?.pageFrames.first?.jpegData ?? flowSession?.steps.first?.jpegData,
                accentHex: flowSession?.pageColors.first
            )
        }
        .clipped()
        .overlay(alignment: .bottom) {
            if let toast = cutFeedbackText ?? mediaCopyFeedback {
                Label(toast, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.black.opacity(0.68))
                            .overlay(
                                Capsule(style: .continuous)
                                    .fill(Color.green.opacity(0.24))
                            )
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.green.opacity(0.45), lineWidth: 0.75)
                    )
                    .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
                    .padding(.bottom, 22)
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: cutFeedbackText ?? mediaCopyFeedback)
        .tint(.uishotBrand)
    }

    private var editorWithMetaObservers: some View {
        editorLayout
            .onAppear(perform: handleAppear)
            .onChange(of: vm.lastRecordedFlow?.name) { _, newName in
                if let newName, newName != header.sessionNameDraft {
                    header.sessionNameDraft = newName
                }
            }
            .onChange(of: vm.lastRecordedFlow?.projectFolderURL) { _, _ in
                syncHeaderMeta()
            }
            .onChange(of: stepsDraft.count) { _, _ in
                syncHeaderMeta()
            }
            .onChange(of: header.isExportingMedia) { _, _ in
                syncHeaderMeta()
            }
            .onChange(of: header.isCopyingMedia) { _, _ in
                syncHeaderMeta()
            }
    }

    private var editorWithStateObservers: some View {
        editorWithMetaObservers
            .onChange(of: header.isExportingBundle) { _, _ in
                syncHeaderMeta()
            }
            .onChange(of: trimStart) { _, _ in
                syncHeaderMeta()
            }
            .onChange(of: trimEnd) { _, _ in
                syncHeaderMeta()
            }
            .onChange(of: playbackSpeed) { _, _ in
                applyAudioSpeed()
                syncHeaderMeta()
            }
            .onChange(of: transcriptSegments) { _, newVal in
                vm.updateRecordedTranscript(newVal)
            }
            .onChange(of: vm.lastRecordedFlow?.steps.count) { _, _ in
                handleRecordedStepsCountChange()
            }
    }

    var body: some View {
        editorWithStateObservers
            .onChange(of: vm.pointerConfig.hexColor) { _, newVal in
                if PointerColorUtils.normalizeHex(hexDraft) != newVal {
                    hexDraft = newVal
                }
            }
            .onChange(of: header.selectedTab) { _, newTab in
                handleTabChange(newTab)
            }
            .onChange(of: cutInspectorCategory) { _, newCat in
                if newCat != .audio {
                    stopAudioOnlyPlayback()
                }
            }
            .onChange(of: previewSelection) { _, newSelection in
                switch newSelection {
                case .savedExport:
                    isPlaying = false
                    pauseAllVideoAudio()
                case .main:
                    playhead = activeTrimRange.lowerBound
                    isPlaying = true
                    syncVideoAudio(playing: true, at: playhead)
                case .segment(let segId):
                    if let seg = nonRemovedSegments.first(where: { $0.id == segId }) {
                        playhead = seg.start
                        isPlaying = true
                        syncVideoAudio(playing: true, at: playhead)
                    }
                }
                syncHeaderMeta()
            }
            .onChange(of: isPlaying) { _, playing in
                if playing && activeViewerTool == .crop {
                    activeViewerTool = .none
                }
            }
            .onDisappear {
                persistAndCleanup()
                header.resetActions()
            }
            .alert("Mover vídeo para o Lixo?", isPresented: $showDeleteTakeAlert) {
                Button("Mover para o Lixo", role: .destructive, action: handleDeleteConfirmed)
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Os arquivos deste vídeo serão movidos para o Lixo do macOS.")
            }
    }

    // MARK: - Aba: Telas do Fluxo

    private var selectedStepIndex: Int? {
        if let id = selectedStepId, let idx = stepsDraft.firstIndex(where: { $0.id == id }) {
            return idx
        }
        return stepsDraft.isEmpty ? nil : 0
    }

    private func deleteStep(id: UUID) {
        stopStepsPlayback()
        guard let idx = stepsDraft.firstIndex(where: { $0.id == id }) else { return }
        stepsDraft.remove(at: idx)
        if selectedStepId == id {
            if stepsDraft.isEmpty {
                selectedStepId = nil
            } else {
                let nextIdx = min(idx, stepsDraft.count - 1)
                selectedStepId = stepsDraft[nextIdx].id
            }
        }
    }

    private func selectAdjacentStep(offset: Int) {
        stopStepsPlayback()
        guard let idx = selectedStepIndex else { return }
        let target = idx + offset
        guard stepsDraft.indices.contains(target) else { return }
        selectedStepId = stepsDraft[target].id
    }

    private func toggleStepsPlayback() {
        if isPlayingSteps {
            stopStepsPlayback()
        } else {
            startStepsPlayback()
        }
    }

    private func startStepsPlayback() {
        guard stepsDraft.count > 1 else { return }
        if selectedStepId == nil {
            selectedStepId = stepsDraft.first?.id
        }
        isPlayingSteps = true
        stepsPlayTask?.cancel()
        stepsPlayTask = Task { @MainActor in
            while !Task.isCancelled && isPlayingSteps {
                guard let currentIdx = selectedStepIndex, !stepsDraft.isEmpty else {
                    stopStepsPlayback()
                    return
                }
                let nextIdx = (currentIdx + 1) % stepsDraft.count
                let delaySec: Double
                if nextIdx > currentIdx {
                    let delta = stepsDraft[nextIdx].timestamp - stepsDraft[currentIdx].timestamp
                    delaySec = max(0.7, min(2.0, delta))
                } else {
                    delaySec = 1.1
                }
                try? await Task.sleep(for: .milliseconds(Int((delaySec * 1000.0).rounded())))
                guard !Task.isCancelled && isPlayingSteps else { return }
                guard !stepsDraft.isEmpty else {
                    stopStepsPlayback()
                    return
                }
                let targetIdx = (selectedStepIndex.map { ($0 + 1) % stepsDraft.count }) ?? 0
                selectedStepId = stepsDraft[targetIdx].id
            }
        }
    }

    private func stopStepsPlayback() {
        isPlayingSteps = false
        stepsPlayTask?.cancel()
        stepsPlayTask = nil
    }

    // MARK: - Aba: Timeline (Layout NLE 50/50 + Timeline Largura Total)

    private var cutEditorPane: some View {
        VStack(spacing: 0) {
            // Metade superior: 50% Ajustes (esquerda) | 50% Viewer fixo (direita)
            GeometryReader { topGeo in
                let gap: CGFloat = 16
                let sidePad: CGFloat = 20
                let usableW = max(320, topGeo.size.width - sidePad * 2 - gap)
                let halfW = usableW / 2

                HStack(spacing: gap) {
                    cutAdjustmentsCard
                        .frame(width: halfW, height: topGeo.size.height)

                    cutViewerSlot
                        .frame(width: halfW, height: topGeo.size.height)
                }
                .padding(.horizontal, sidePad)
            }
            .padding(.top, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let session = flowSession, !session.pageFrames.isEmpty {
                cutTransportBar
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)

                // Timeline real multi-faixa ocupando toda a largura
                CutTimelineView(
                    duration: fullDuration,
                    playhead: $playhead,
                    trimStart: $trimStart,
                    trimEnd: $trimEnd,
                    zoom: $timelineZoom,
                    segments: segments,
                    selectedSegmentId: $selectedSegmentId,
                    screenThumbs: filmstripThumbs,
                    webcamThumbs: webcamThumbs,
                    waveformPeaks: waveformPeaks,
                    systemWaveformPeaks: systemWaveformPeaks,
                    hasWebcam: !session.cameraFrames.isEmpty,
                    hasAudio: session.audioURL != nil,
                    hasSystemAudio: session.systemAudioURL != nil,
                    isPointerVisible: vm.pointerConfig.style != .hidden,
                    isWebcamVisible: vm.webcamConfig.isVisible,
                    isAudioEnabled: audioMixConfig.includeMic,
                    isSystemAudioEnabled: audioMixConfig.includeSystemAudio,
                    steps: stepsDraft,
                    autoZoomSegments: autoZoomSegments,
                    selectedAutoZoomId: selectedAutoZoomId,
                    onTogglePointer: togglePointerTrack,
                    onToggleWebcam: toggleWebcamTrack,
                    onToggleAudio: toggleAudioTrack,
                    onToggleSystemAudio: toggleSystemAudioTrack,
                    onSelectSegment: { segId in
                        selectedSegmentId = segId
                    },
                    onToggleSegmentRemoved: { segId in
                        toggleSegmentRemoved(id: segId)
                    },
                    onSelectAutoZoom: { zoomId in
                        selectedAutoZoomId = zoomId
                        if let z = autoZoomSegments.first(where: { $0.id == zoomId }) {
                            playhead = (z.start + z.end) * 0.5
                            seekAllVideoAudio(to: playhead)
                        }
                    },
                    onToggleAcceptAutoZoom: { zoomId in
                        toggleAutoZoomAccepted(id: zoomId)
                    },
                    onEditAutoZoom: { zoomId in
                        beginEditingAutoZoom(id: zoomId)
                    },
                    onDeleteAutoZoom: { zoomId in
                        removeAutoZoomSegment(id: zoomId)
                    },
                    onScrubStart: {
                        isPlaying = false
                        pauseAllVideoAudio()
                    },
                    onScrubEnd: { finalTime in
                        seekAllVideoAudio(to: finalTime)
                    }
                )
                .padding(.horizontal, 20)
                .padding(.bottom, exportError == nil ? 16 : 4)
            }

            if let exportError {
                Text(exportError)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
            }
        }
        .background(
            TimelineKeyboardMonitor { event in
                handleTimelineKeyEvent(event)
            }
            .frame(width: 0, height: 0)
        )
    }

    private var cutTransportBar: some View {
        HStack(spacing: 10) {
            // Timecode, badge de edição e Undo/Redo
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text(FlowExporter.formatTimecode(playhead))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.uishotInk)
                    Text("/")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.uishotInkMuted)
                    Text(FlowExporter.formatTimecode(fullDuration))
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(Color.uishotInkSecondary)
                }

                if hasTimelineEdits {
                    HStack(spacing: 5) {
                        Text("\(String(format: "%.1fs", activeEditedDuration))")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.uishotInk)
                        if abs(playbackSpeed - 1.0) > 0.01 {
                            Text(formatSpeedLabel(playbackSpeed))
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Color.uishotInk)
                        }
                        Button {
                            resetAllTimelineEdits()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .buttonStyle(.plain)
                        .help("Limpar cortes e restaurar vídeo original")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule(style: .continuous).fill(Color.uishotBrand.opacity(0.32)))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.uishotBrand.opacity(0.65), lineWidth: 0.75))
                }

                HStack(spacing: 3) {
                    Button(action: undoTimelineEdit) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(undoStack.isEmpty ? Color.uishotInkMuted : Color.uishotInk)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(undoStack.isEmpty ? Color.uishotCardFill : Color.uishotSubtleFill))
                    }
                    .buttonStyle(.plain)
                    .disabled(undoStack.isEmpty)
                    .help("Desfazer (⌘Z)")

                    Button(action: redoTimelineEdit) {
                        Image(systemName: "arrow.uturn.forward")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(redoStack.isEmpty ? Color.uishotInkMuted : Color.uishotInk)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(redoStack.isEmpty ? Color.uishotCardFill : Color.uishotSubtleFill))
                    }
                    .buttonStyle(.plain)
                    .disabled(redoStack.isEmpty)
                    .help("Refazer (⇧⌘Z)")
                }
            }
            .frame(minWidth: 160, alignment: .leading)

            Spacer(minLength: 6)

            // Controles de transporte estilo DaVinci Cut
            HStack(spacing: 8) {
                Button {
                    let target = activeKeptSegments.first?.lowerBound ?? 0
                    playhead = target
                    seekAllVideoAudio(to: target)
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Ir para início (Home)")

                Button {
                    stepPlayhead(by: -0.1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Voltar 0,1s (←)")

                Button(action: togglePlayPause) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .frame(width: 34, height: 34)
                        .modifier(FlowGlassCircleModifier())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(isPlaying ? "Pausar (Espaço)" : "Reproduzir (Espaço)")

                Button {
                    stepPlayhead(by: 0.1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Avançar 0,1s (→)")

                Button {
                    let target = activeKeptSegments.last?.upperBound ?? fullDuration
                    playhead = target
                    seekAllVideoAudio(to: target)
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Ir para fim (End)")

                Button {
                    loopPlayback.toggle()
                } label: {
                    Image(systemName: "repeat")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(loopPlayback ? Color.uishotAccent : Color.uishotInkSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(loopPlayback ? Color.uishotBrand.opacity(0.18) : Color.clear))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(loopPlayback ? "Repetir intervalo ativado (L)" : "Repetir intervalo desativado (L)")
            }

            Spacer(minLength: 6)

            cutEditingToolsCluster
        }
    }

    private var cutEditingToolsCluster: some View {
        HStack(spacing: 5) {
            Button(action: splitAtPlayhead) {
                Label("Dividir", systemImage: "scissors")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.uishotInk)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(Capsule(style: .continuous).fill(Color.uishotSubtleFill))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("Dividir trecho no ponto atual (B)")

            if segments.count > 1, let targetSeg = selectedOrPlayheadSegment {
                Button(action: toggleRemoveSelectedSegment) {
                    Label(
                        targetSeg.isRemoved ? "Restaurar" : "Remover",
                        systemImage: targetSeg.isRemoved ? "arrow.uturn.left" : "trash"
                    )
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(targetSeg.isRemoved ? .green : Color(red: 1.0, green: 0.45, blue: 0.42))
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(
                        Capsule(style: .continuous)
                            .fill(targetSeg.isRemoved ? Color.green.opacity(0.16) : Color.red.opacity(0.16))
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(targetSeg.isRemoved ? Color.green.opacity(0.4) : Color.red.opacity(0.4), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
                .help(targetSeg.isRemoved ? "Restaurar trecho selecionado (⌫)" : "Remover trecho selecionado (⌫)")
            }

            Button(action: markTrimIn) {
                Image(systemName: "arrow.right.to.line")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.uishotInk)
                    .frame(width: 28, height: 26)
                    .background(Capsule(style: .continuous).fill(Color.uishotSubtleFill))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("Marcar início do corte (I)")

            Button(action: markTrimOut) {
                Image(systemName: "arrow.left.to.line")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.uishotInk)
                    .frame(width: 28, height: 26)
                    .background(Capsule(style: .continuous).fill(Color.uishotSubtleFill))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("Marcar fim do corte (O)")

            Menu {
                ForEach(playbackSpeedOptions, id: \.self) { option in
                    Button {
                        pushUndoSnapshot()
                        playbackSpeed = option
                    } label: {
                        if abs(playbackSpeed - option) < 0.01 {
                            Label(formatSpeedLabel(option), systemImage: "checkmark")
                        } else {
                            Text(formatSpeedLabel(option))
                        }
                    }
                }
            } label: {
                Text(formatSpeedLabel(playbackSpeed))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(abs(playbackSpeed - 1.0) > 0.01 ? Color.white : Color.uishotInk)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(
                        Capsule(style: .continuous)
                            .fill(abs(playbackSpeed - 1.0) > 0.01 ? Color.uishotBrand.opacity(0.75) : Color.uishotSubtleFill)
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(abs(playbackSpeed - 1.0) > 0.01 ? Color.uishotBrand : Color.uishotBorder, lineWidth: 0.75)
                    )
            }
            .tint(Color.uishotInk)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Velocidade de reprodução e exportação")

            Button(action: addMarkerAtPlayhead) {
                Image(systemName: "bookmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.uishotInk)
                    .frame(width: 28, height: 26)
                    .background(Capsule(style: .continuous).fill(Color.uishotSubtleFill))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("Adicionar marcador no ponto atual (M)")

            Button(action: captureCurrentFramePrint) {
                Image(systemName: "camera")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.uishotInk)
                    .frame(width: 28, height: 26)
                    .background(Capsule(style: .continuous).fill(Color.uishotSubtleFill))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.uishotBorderStrong, lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("Salvar print PNG deste frame na sessão (P)")

            Button {
                showShortcutsPopover.toggle()
            } label: {
                Image(systemName: "keyboard")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.uishotInk)
                    .frame(width: 28, height: 26)
                    .background(Capsule(style: .continuous).fill(Color.uishotSubtleFill))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("Ver atalhos de teclado (?)")
            .popover(isPresented: $showShortcutsPopover, arrowEdge: .top) {
                shortcutsPopoverContent
            }
        }
        .frame(minWidth: 160, alignment: .trailing)
    }

    private var shortcutsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Atalhos da timeline")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.uishotInk)

            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    shortcutRow("Espaço / K", "Play ou Pause")
                    shortcutRow("← / →", "Avançar/voltar 0,1s")
                    shortcutRow("⇧ ← / ⇧ →", "Avançar/voltar 1s")
                    shortcutRow("Home / End", "Início / fim")
                    shortcutRow("I / O", "Entrada / saída")
                    shortcutRow("B / ⌘B", "Dividir no playhead")
                    shortcutRow("⌫", "Remover / restaurar trecho")
                }
                VStack(alignment: .leading, spacing: 6) {
                    shortcutRow("M", "Adicionar marcador")
                    shortcutRow("P", "Print do frame")
                    shortcutRow("L", "Alternar repetição")
                    shortcutRow("⌘Z / ⇧⌘Z", "Desfazer / refazer")
                    shortcutRow("+ / - / 0", "Zoom da timeline")
                    shortcutRow("C / V / A", "Ponteiro / cam / áudio")
                    shortcutRow("?", "Abrir/fechar atalhos")
                }
            }
        }
        .padding(14)
        .background(Color.black.opacity(0.92))
    }

    private func shortcutRow(_ key: String, _ desc: String) -> some View {
        HStack(spacing: 8) {
            Text(key)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.uishotInk)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.uishotSubtleFill))
                .frame(minWidth: 74, alignment: .center)
            Text(desc)
                .font(.system(size: 11))
                .foregroundStyle(Color.uishotInkSecondary)
        }
    }

    // MARK: - Ações Não-Destrutivas da Timeline

    private func formatSpeedLabel(_ speed: Double) -> String {
        if abs(speed - 1.0) < 0.01 { return "1x" }
        if abs(speed - 2.0) < 0.01 { return "2x" }
        if abs(speed - 0.5) < 0.01 { return "0.5x" }
        return String(format: "%.2gx", speed)
    }

    private func pushUndoSnapshot() {
        let snap = TimelineEditSnapshot(
            trimStart: trimStart,
            trimEnd: trimEnd,
            segments: segments,
            playbackSpeed: playbackSpeed,
            autoZoomSegments: autoZoomSegments
        )
        undoStack.append(snap)
        if undoStack.count > 40 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    private func undoTimelineEdit() {
        guard let prev = undoStack.popLast() else { return }
        let current = TimelineEditSnapshot(
            trimStart: trimStart,
            trimEnd: trimEnd,
            segments: segments,
            playbackSpeed: playbackSpeed,
            autoZoomSegments: autoZoomSegments
        )
        redoStack.append(current)
        trimStart = prev.trimStart
        trimEnd = prev.trimEnd
        segments = prev.segments
        playbackSpeed = prev.playbackSpeed
        autoZoomSegments = prev.autoZoomSegments
        if let editId = editingAutoZoomId, !autoZoomSegments.contains(where: { $0.id == editId }) {
            editingAutoZoomId = nil
            activeViewerTool = .none
        }
        applyAudioSpeed()
        syncHeaderMeta()
        showCutFeedback("Desfeito")
    }

    private func redoTimelineEdit() {
        guard let next = redoStack.popLast() else { return }
        let current = TimelineEditSnapshot(
            trimStart: trimStart,
            trimEnd: trimEnd,
            segments: segments,
            playbackSpeed: playbackSpeed,
            autoZoomSegments: autoZoomSegments
        )
        undoStack.append(current)
        trimStart = next.trimStart
        trimEnd = next.trimEnd
        segments = next.segments
        playbackSpeed = next.playbackSpeed
        autoZoomSegments = next.autoZoomSegments
        applyAudioSpeed()
        syncHeaderMeta()
        showCutFeedback("Refeito")
    }

    private func regenerateAutoZoomSuggestions() {
        guard let session = flowSession, !session.clickEvents.isEmpty else {
            showCutFeedback("Nenhum clique registrado neste vídeo")
            return
        }
        pushUndoSnapshot()
        autoZoomSegments = AutoZoomGenerator.generate(
            clicks: session.clickEvents,
            cssSize: session.cssSize,
            duration: fullDuration,
            config: autoZoomConfig,
            acceptedByDefault: false
        )
        selectedAutoZoomId = autoZoomSegments.first?.id
        editingAutoZoomId = nil
        showCutFeedback("\(autoZoomSegments.count) \(autoZoomSegments.count == 1 ? "sugestão gerada" : "sugestões geradas")")
    }

    private func acceptAllAutoZoomSuggestions() {
        guard autoZoomSegments.contains(where: { !$0.isAccepted }) else { return }
        pushUndoSnapshot()
        for idx in autoZoomSegments.indices {
            autoZoomSegments[idx].isAccepted = true
        }
        showCutFeedback("Zooms automáticos ativados")
    }

    private func toggleAutoZoomAccepted(id: UUID) {
        guard let idx = autoZoomSegments.firstIndex(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        autoZoomSegments[idx].isAccepted.toggle()
        selectedAutoZoomId = id
        showCutFeedback(autoZoomSegments[idx].isAccepted ? "Zoom ativado" : "Zoom desativado")
    }

    private func beginEditingAutoZoom(id: UUID) {
        guard let idx = autoZoomSegments.firstIndex(where: { $0.id == id }) else { return }
        selectedAutoZoomId = id
        editingAutoZoomId = id
        autoZoomSegments[idx].isAccepted = true
        isPlaying = false
        pauseAllVideoAudio()
        let mid = (autoZoomSegments[idx].start + autoZoomSegments[idx].end) * 0.5
        playhead = mid
        seekAllVideoAudio(to: mid)
        activeViewerTool = .zoom
    }

    private func removeAutoZoomSegment(id: UUID) {
        guard autoZoomSegments.contains(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        autoZoomSegments.removeAll { $0.id == id }
        if selectedAutoZoomId == id { selectedAutoZoomId = nil }
        if editingAutoZoomId == id {
            editingAutoZoomId = nil
            if activeViewerTool == .zoom { activeViewerTool = .none }
        }
        showCutFeedback("Zoom removido")
    }

    private func clearAllAutoZoomSegments() {
        guard !autoZoomSegments.isEmpty else { return }
        pushUndoSnapshot()
        autoZoomSegments.removeAll()
        selectedAutoZoomId = nil
        editingAutoZoomId = nil
        if activeViewerTool == .zoom { activeViewerTool = .none }
        showCutFeedback("Zooms automáticos removidos")
    }

    private func applyAudioSpeed() {
        let rate = Float(max(0.25, min(4.0, playbackSpeed)))
        if let player = audioPlayer {
            player.enableRate = true
            player.rate = rate
        }
        if let sysPlayer = systemAudioPlayer {
            sysPlayer.enableRate = true
            sysPlayer.rate = rate
        }
    }

    private func pauseAllVideoAudio() {
        audioPlayer?.pause()
        systemAudioPlayer?.pause()
    }

    private func seekAllVideoAudio(to time: TimeInterval) {
        if let player = audioPlayer {
            player.currentTime = min(max(0, time), max(0, player.duration - 0.02))
        }
        if let sysPlayer = systemAudioPlayer {
            sysPlayer.currentTime = min(max(0, time), max(0, sysPlayer.duration - 0.02))
        }
    }

    private func applyAudioMixVolumes() {
        audioPlayer?.volume = audioMixConfig.clampedMicVolume
        systemAudioPlayer?.volume = audioMixConfig.clampedSystemVolume
        includeAudioInExport = audioMixConfig.includeMic || audioMixConfig.includeSystemAudio
        if !audioMixConfig.includeMic {
            audioPlayer?.pause()
        }
        if !audioMixConfig.includeSystemAudio {
            systemAudioPlayer?.pause()
        }
    }

    private func splitAtPlayhead() {
        guard !segments.isEmpty else { return }
        guard let idx = segments.firstIndex(where: { playhead >= $0.start && playhead <= $0.end }) else {
            return
        }
        let seg = segments[idx]
        guard playhead - seg.start >= 0.25 && seg.end - playhead >= 0.25 else {
            showCutFeedback("Mova o cursor 0,25s para dentro do trecho")
            return
        }
        pushUndoSnapshot()
        let left = TimelineSegment(id: seg.id, start: seg.start, end: playhead, isRemoved: seg.isRemoved).copyVisualProperties(from: seg)
        let right = TimelineSegment(id: UUID(), start: playhead, end: seg.end, isRemoved: seg.isRemoved).copyVisualProperties(from: seg)
        segments.replaceSubrange(idx...idx, with: [left, right])
        selectedSegmentId = right.id
        syncHeaderMeta()
        showCutFeedback("Trecho dividido")
    }

    private func toggleRemoveSelectedSegment() {
        guard segments.count > 1, let target = selectedOrPlayheadSegment else { return }
        toggleSegmentRemoved(id: target.id)
    }

    private func toggleSegmentRemoved(id: UUID) {
        guard segments.count > 1, let idx = segments.firstIndex(where: { $0.id == id }) else { return }
        let currentlyRemoved = segments[idx].isRemoved
        if !currentlyRemoved {
            let remainingKept = segments.enumerated().contains { offset, seg in
                offset != idx && !seg.isRemoved && (min(seg.end, activeTrimRange.upperBound) - max(seg.start, activeTrimRange.lowerBound)) >= 0.1
            }
            if !remainingKept {
                showCutFeedback("Mantenha pelo menos um trecho ativo")
                return
            }
        }
        pushUndoSnapshot()
        segments[idx].isRemoved.toggle()
        selectedSegmentId = id
        if segments[idx].isRemoved {
            if playhead >= segments[idx].start && playhead <= segments[idx].end {
                let nextKept = activeKeptSegments.first { $0.lowerBound >= segments[idx].end } ?? activeKeptSegments.first
                if let nextKept {
                    playhead = nextKept.lowerBound
                    seekAllVideoAudio(to: nextKept.lowerBound)
                }
            }
            showCutFeedback("Trecho removido")
        } else {
            showCutFeedback("Trecho restaurado")
        }
        syncHeaderMeta()
    }

    private func markTrimIn() {
        pushUndoSnapshot()
        trimStart = max(0, min(playhead, trimEnd - 0.3))
        syncHeaderMeta()
    }

    private func markTrimOut() {
        pushUndoSnapshot()
        trimEnd = min(fullDuration, max(playhead, trimStart + 0.3))
        syncHeaderMeta()
    }

    private func resetAllTimelineEdits() {
        pushUndoSnapshot()
        trimStart = 0
        trimEnd = fullDuration
        segments = [TimelineSegment(id: UUID(), start: 0, end: fullDuration, isRemoved: false)]
        selectedSegmentId = nil
        playbackSpeed = 1.0
        applyAudioSpeed()
        syncHeaderMeta()
        showCutFeedback("Timeline restaurada")
    }

    private func addMarkerAtPlayhead() {
        guard let session = flowSession, !session.pageFrames.isEmpty else { return }
        let frame = session.pageFrame(at: playhead) ?? session.pageFrames[0]
        let t = playhead
        let title = "Marca \(FlowExporter.formatTimecode(t))"
        let newStep = RecordedFlowStep(
            id: UUID(),
            title: title,
            url: session.baseUrl,
            timestamp: t,
            kind: .manual,
            clickCssPoint: nil,
            selector: nil,
            jpegData: frame.jpegData,
            cssSize: frame.cssSize,
            isIncluded: true
        )
        stepsDraft.append(newStep)
        stepsDraft.sort { $0.timestamp < $1.timestamp }
        syncHeaderMeta()
        showCutFeedback("Marcador adicionado")
    }

    private func stepPlayhead(by delta: TimeInterval) {
        isPlaying = false
        let target = max(0, min(fullDuration, playhead + delta))
        playhead = target
        seekAllVideoAudio(to: target)
    }

    private func togglePlayPause() {
        if !isPlaying {
            let kept = activeKeptSegments
            let insideKept = kept.contains { playhead >= $0.lowerBound && playhead <= $0.upperBound - 0.05 }
            if !insideKept, let first = kept.first {
                playhead = first.lowerBound
            }
        }
        isPlaying.toggle()
    }

    private func zoomTimelineIn() {
        if let next = zoomSteps.first(where: { $0 > timelineZoom + 0.05 }) {
            timelineZoom = next
        }
    }

    private func zoomTimelineOut() {
        if let prev = zoomSteps.last(where: { $0 < timelineZoom - 0.05 }) {
            timelineZoom = prev
        }
    }

    private func resetTimelineZoom() {
        timelineZoom = 1.0
    }

    private func togglePointerTrack() {
        if vm.pointerConfig.style == .hidden {
            vm.pointerConfig.style = lastVisiblePointerStyle
        } else {
            lastVisiblePointerStyle = vm.pointerConfig.style
            vm.pointerConfig.style = .hidden
        }
    }

    private func toggleWebcamTrack() {
        vm.webcamConfig.isVisible.toggle()
    }

    private func toggleAudioTrack() {
        audioMixConfig.includeMic.toggle()
        applyAudioMixVolumes()
        if isPlaying && audioMixConfig.includeMic {
            syncVideoAudio(playing: true, at: playhead)
        }
    }

    private func toggleSystemAudioTrack() {
        audioMixConfig.includeSystemAudio.toggle()
        applyAudioMixVolumes()
        if isPlaying && audioMixConfig.includeSystemAudio {
            syncVideoAudio(playing: true, at: playhead)
        }
    }

    private func handleTimelineKeyEvent(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])

        if flags == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "b":
                splitAtPlayhead()
                return true
            case "z":
                undoTimelineEdit()
                return true
            default:
                return false
            }
        }
        if flags == [.command, .shift] {
            if event.charactersIgnoringModifiers?.lowercased() == "z" {
                redoTimelineEdit()
                return true
            }
            return false
        }
        if flags.contains(.command) || flags.contains(.option) || flags.contains(.control) {
            return false
        }

        switch event.keyCode {
        case 49: // Space
            togglePlayPause()
            return true
        case 123: // Left arrow
            stepPlayhead(by: flags.contains(.shift) ? -1.0 : -0.1)
            return true
        case 124: // Right arrow
            stepPlayhead(by: flags.contains(.shift) ? 1.0 : 0.1)
            return true
        case 115, 126: // Home / Up
            let target = activeKeptSegments.first?.lowerBound ?? 0
            playhead = target
            seekAllVideoAudio(to: target)
            return true
        case 119, 125: // End / Down
            let target = activeKeptSegments.last?.upperBound ?? fullDuration
            playhead = target
            seekAllVideoAudio(to: target)
            return true
        case 51, 117: // Delete / Forward Delete
            if segments.count > 1 {
                toggleRemoveSelectedSegment()
                return true
            }
            return false
        default:
            break
        }

        guard let chars = event.charactersIgnoringModifiers?.lowercased() else { return false }
        switch chars {
        case "k":
            togglePlayPause()
            return true
        case "i":
            markTrimIn()
            return true
        case "o":
            markTrimOut()
            return true
        case "b":
            splitAtPlayhead()
            return true
        case "m":
            addMarkerAtPlayhead()
            return true
        case "p":
            captureCurrentFramePrint()
            return true
        case "l":
            loopPlayback.toggle()
            return true
        case "+", "=":
            zoomTimelineIn()
            return true
        case "-":
            zoomTimelineOut()
            return true
        case "0":
            resetTimelineZoom()
            return true
        case "v":
            toggleWebcamTrack()
            return true
        case "a":
            toggleAudioTrack()
            return true
        case "c":
            togglePointerTrack()
            return true
        case "?":
            showShortcutsPopover.toggle()
            return true
        default:
            return false
        }
    }

    private func viewerVideoDrawRect(in containerSize: CGSize, cssSize: CGSize) -> CGRect {
        let inset: CGFloat = 22
        let availW = max(1, containerSize.width - inset * 2)
        let availH = max(1, containerSize.height - inset * 2)
        let cw = max(1, cssSize.width)
        let ch = max(1, cssSize.height)
        let scale = min(availW / cw, availH / ch)
        let w = cw * scale
        let h = ch * scale
        return CGRect(
            x: (containerSize.width - w) / 2,
            y: (containerSize.height - h) / 2,
            width: w,
            height: h
        )
    }

    private func applyCropPreset(_ preset: CropAspectPreset, at idx: Int, cssSize: CGSize) {
        guard segments.indices.contains(idx) else { return }
        pushUndoSnapshot()
        guard let targetRatio = preset.ratio else {
            segments[idx].crop = .full
            return
        }
        let imgRatio = Double(max(1, cssSize.width) / max(1, cssSize.height))
        var w = 1.0
        var h = 1.0
        if targetRatio > imgRatio {
            h = max(0.2, min(1.0, imgRatio / targetRatio))
        } else {
            w = max(0.2, min(1.0, targetRatio / imgRatio))
        }
        segments[idx].crop = NormalizedCropRect(x: (1.0 - w) / 2, y: (1.0 - h) / 2, width: w, height: h)
        syncHeaderMeta()
    }

    private func resetSegmentVisualEdits(at idx: Int) {
        guard segments.indices.contains(idx) else { return }
        pushUndoSnapshot()
        segments[idx].crop = .full
        segments[idx].zoomScale = 1.0
        segments[idx].zoomFocusX = 0.5
        segments[idx].zoomFocusY = 0.5
        segments[idx].captionText = ""
        segments[idx].captionPosition = .bottom
        activeViewerTool = .none
        syncHeaderMeta()
        showCutFeedback("Ajustes do trecho restaurados")
    }

    @ViewBuilder
    private func viewerToolTopBar(seg: TimelineSegment, segIdx: Int) -> some View {
        HStack(spacing: 5) {
            Text(segments.count > 1 ? "Trecho \(segIdx + 1)" : "Vídeo")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color.uishotInkSecondary)
                .padding(.horizontal, 8)

            viewerToolButton(
                title: "Recortar",
                icon: "crop",
                isActive: activeViewerTool == .crop,
                hasEdit: seg.crop.isCropped
            ) {
                if activeViewerTool == .crop {
                    activeViewerTool = .none
                } else {
                    isPlaying = false
                    pauseAllVideoAudio()
                    activeViewerTool = .crop
                }
            }

            viewerToolButton(
                title: seg.zoomScale > 1.01 ? String(format: "%.2gx", seg.zoomScale) : "Zoom",
                icon: "plus.magnifyingglass",
                isActive: activeViewerTool == .zoom,
                hasEdit: seg.zoomScale > 1.01
            ) {
                activeViewerTool = (activeViewerTool == .zoom) ? .none : .zoom
            }

            viewerToolButton(
                title: "Legenda",
                icon: "text.bubble",
                isActive: activeViewerTool == .caption,
                hasEdit: !seg.captionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ) {
                if activeViewerTool == .caption {
                    activeViewerTool = .none
                } else {
                    isPlaying = false
                    pauseAllVideoAudio()
                    activeViewerTool = .caption
                }
            }

            if seg.hasVisualEdits {
                Button {
                    resetSegmentVisualEdits(at: segIdx)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInkSecondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.uishotSubtleFill))
                }
                .buttonStyle(.plain)
                .help("Restaurar recorte, zoom e legenda deste trecho")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.72))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.uishotBorderStrong, lineWidth: 0.75))
        )
        .shadow(color: .black.opacity(0.32), radius: 10, y: 4)
    }

    private func viewerToolButton(
        title: String,
        icon: String,
        isActive: Bool,
        hasEdit: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: isActive || hasEdit ? .semibold : .medium).monospacedDigit())
                    .lineLimit(1)
            }
            .foregroundStyle(isActive ? Color.white : (hasEdit ? Color.uishotAccent : Color.uishotInk))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(
                Capsule(style: .continuous)
                    .fill(isActive ? Color.uishotBrand : (hasEdit ? Color.uishotBrand.opacity(0.28) : Color.uishotSubtleFill))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(hasEdit && !isActive ? Color.uishotBrand.opacity(0.65) : Color.clear, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    private var cutViewerSlot: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.uishotSubtleFill)

            if let session = flowSession, !session.pageFrames.isEmpty {
                GeometryReader { geo in
                    let videoRect = viewerVideoDrawRect(in: geo.size, cssSize: session.cssSize)

                    ZStack {
                        FlowGifPlayerView(
                            session: session,
                            pointerConfig: vm.pointerConfig,
                            webcamConfig: vm.webcamConfig,
                            subtitles: transcriptSegments,
                            showSubtitles: includeSubtitlesInExport && !transcriptSegments.isEmpty,
                            loopRange: activeTrimRange,
                            activeSegments: activeKeptSegments,
                            timelineSegments: segments,
                            autoZoomSegments: autoZoomSegments,
                            suppressCropPreview: activeViewerTool == .crop,
                            playbackSpeed: playbackSpeed,
                            loopPlayback: loopPlayback,
                            playhead: $playhead,
                            isPlaying: $isPlaying,
                            onPlayStateChange: { playing in
                                syncVideoAudio(playing: playing, at: playhead)
                            },
                            onScrub: { newTime in
                                seekAllVideoAudio(to: newTime)
                            }
                        )
                        .padding(8)
                        .frame(width: geo.size.width, height: geo.size.height)

                        if let segIdx = activeSegmentIndex, segments.indices.contains(segIdx) {
                            let activeAutoZoomIdx = editingAutoZoomId.flatMap { editId in
                                autoZoomSegments.firstIndex(where: { $0.id == editId })
                            }

                            if activeViewerTool == .crop {
                                ViewerCropOverlay(
                                    frameRect: videoRect,
                                    cssSize: session.cssSize,
                                    crop: $segments[segIdx].crop,
                                    onDragBegin: { pushUndoSnapshot() }
                                )
                            } else if activeViewerTool == .zoom {
                                if let zIdx = activeAutoZoomIdx {
                                    ViewerZoomOverlay(
                                        frameRect: videoRect,
                                        zoomScale: $autoZoomSegments[zIdx].zoomScale,
                                        focusX: Binding(
                                            get: { autoZoomSegments[zIdx].focusX },
                                            set: {
                                                autoZoomSegments[zIdx].focusX = $0
                                                autoZoomSegments[zIdx].waypoints = []
                                            }
                                        ),
                                        focusY: Binding(
                                            get: { autoZoomSegments[zIdx].focusY },
                                            set: {
                                                autoZoomSegments[zIdx].focusY = $0
                                                autoZoomSegments[zIdx].waypoints = []
                                            }
                                        ),
                                        onDragBegin: { pushUndoSnapshot() }
                                    )
                                } else {
                                    ViewerZoomOverlay(
                                        frameRect: videoRect,
                                        zoomScale: $segments[segIdx].zoomScale,
                                        focusX: $segments[segIdx].zoomFocusX,
                                        focusY: $segments[segIdx].zoomFocusY,
                                        onDragBegin: { pushUndoSnapshot() }
                                    )
                                }
                            }

                            VStack {
                                viewerToolTopBar(seg: segments[segIdx], segIdx: segIdx)
                                    .padding(.top, 10)
                                Spacer()
                                if activeViewerTool == .crop {
                                    ViewerCropToolbar(
                                        cssSize: session.cssSize,
                                        crop: $segments[segIdx].crop,
                                        onApplyPreset: { preset in
                                            applyCropPreset(preset, at: segIdx, cssSize: session.cssSize)
                                        },
                                        onReset: {
                                            pushUndoSnapshot()
                                            segments[segIdx].crop = .full
                                            syncHeaderMeta()
                                        },
                                        onDone: {
                                            activeViewerTool = .none
                                            syncHeaderMeta()
                                        }
                                    )
                                    .padding(.bottom, 10)
                                } else if activeViewerTool == .zoom {
                                    if let zIdx = activeAutoZoomIdx {
                                        ViewerZoomToolbar(
                                            zoomScale: $autoZoomSegments[zIdx].zoomScale,
                                            onSelectPreset: { val in
                                                pushUndoSnapshot()
                                                autoZoomSegments[zIdx].zoomScale = val
                                                autoZoomSegments[zIdx].isAccepted = val > 1.01
                                            },
                                            onCenter: {
                                                pushUndoSnapshot()
                                                autoZoomSegments[zIdx].focusX = 0.5
                                                autoZoomSegments[zIdx].focusY = 0.5
                                                autoZoomSegments[zIdx].waypoints = []
                                            },
                                            onDone: {
                                                activeViewerTool = .none
                                                editingAutoZoomId = nil
                                            }
                                        )
                                        .padding(.bottom, 10)
                                    } else {
                                        ViewerZoomToolbar(
                                            zoomScale: $segments[segIdx].zoomScale,
                                            onSelectPreset: { val in
                                                pushUndoSnapshot()
                                                segments[segIdx].zoomScale = val
                                                syncHeaderMeta()
                                            },
                                            onCenter: {
                                                pushUndoSnapshot()
                                                segments[segIdx].zoomFocusX = 0.5
                                                segments[segIdx].zoomFocusY = 0.5
                                            },
                                            onDone: {
                                                activeViewerTool = .none
                                                syncHeaderMeta()
                                            }
                                        )
                                        .padding(.bottom, 10)
                                    }
                                } else if activeViewerTool == .caption {
                                    ViewerCaptionToolbar(
                                        captionText: $segments[segIdx].captionText,
                                        captionPosition: $segments[segIdx].captionPosition,
                                        segmentTitle: segments.count > 1 ? "Trecho \(segIdx + 1)" : "Vídeo",
                                        onClear: {
                                            pushUndoSnapshot()
                                            segments[segIdx].captionText = ""
                                            syncHeaderMeta()
                                        },
                                        onDone: {
                                            activeViewerTool = .none
                                            syncHeaderMeta()
                                        }
                                    )
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 10)
                                }
                            }
                            .frame(width: geo.size.width, height: geo.size.height)
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "film")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(Color.uishotInkMuted)
                    Text("Sem quadros suficientes")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                    Text("Grave um fluxo para editar cortes, áudio e webcam.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.uishotInkSecondary)
                }
                .padding(20)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
        )
    }

    private var cutAdjustmentsCard: some View {
        HStack(spacing: 0) {
            cutCategoryRail
                .frame(width: 72)

            Rectangle()
                .fill(Color.uishotSubtleFill)
                .frame(width: 0.75)

            ScrollView {
                Group {
                    switch cutInspectorCategory {
                    case .pointer:
                        cutPointerCategoryView
                    case .webcam:
                        cutWebcamCategoryView
                    case .audio:
                        cutAudioCategoryView
                    case .output:
                        cutOutputCategoryView
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.uishotPanelFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .opacity(0.35)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.26), radius: 18, y: 6)
    }

    private var cutCategoryRail: some View {
        VStack(spacing: 6) {
            ForEach(CutInspectorCategory.allCases) { category in
                let isSelected = cutInspectorCategory == category
                let statusColor: Color? = {
                    switch category {
                    case .webcam:
                        guard !(flowSession?.cameraFrames.isEmpty ?? true) else { return nil }
                        return vm.webcamConfig.isVisible ? .purple : .white.opacity(0.30)
                    case .audio:
                        guard flowSession?.hasAnyAudio == true else { return nil }
                        return audioMixConfig.hasActiveTrack(
                            hasMicAudio: flowSession?.audioURL != nil,
                            hasSystemAudio: flowSession?.systemAudioURL != nil
                        ) ? .green : .red.opacity(0.85)
                    default:
                        return nil
                    }
                }()

                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                        cutInspectorCategory = category
                    }
                } label: {
                    ZStack(alignment: .topTrailing) {
                        VStack(spacing: 5) {
                            Image(systemName: category.icon)
                                .font(.system(size: 15, weight: isSelected ? .semibold : .medium))
                            Text(category.label)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? .white : Color.uishotInkSecondary)
                        .frame(width: 56, height: 52)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.uishotBrand)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                                    )
                                    .matchedGeometryEffect(id: "cutCategoryActive", in: cutCategoryNamespace)
                            } else {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.uishotCardFill)
                            }
                        }

                        if let statusColor {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 6, height: 6)
                                .overlay(Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: 0.75))
                                .padding(6)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(category == .audio ? "Áudio e legendas" : category.label)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity)
    }

    private var cutPointerCategoryView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Apontador do mouse")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.uishotInk)

            PointerStylePreviewBox(config: vm.pointerConfig)
                .frame(height: 84)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(PointerStyle.allCases) { style in
                    let isSelected = vm.pointerConfig.style == style
                    Button {
                        if style != .hidden {
                            lastVisiblePointerStyle = style
                        }
                        vm.pointerConfig.style = style
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: style.iconName)
                                .font(.system(size: 13, weight: .medium))
                            Text(style.shortLabel)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        }
                        .foregroundStyle(isSelected ? .white : Color.uishotInkSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? Color.uishotBrand : Color.uishotSubtleFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    Color.white.opacity(isSelected ? 0.24 : 0.12),
                                    lineWidth: 0.75
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            if vm.pointerConfig.style == .agent || vm.pointerConfig.style == .circle {
                inspectorHairline

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(vm.hasExtractedPageColors ? "Cores da página (HEX)" : "Cor (HEX)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.uishotInkSecondary)
                        Spacer()
                        if vm.isLiveActive {
                            Button {
                                vm.refreshPagePrimaryColors()
                            } label: {
                                Image(systemName: "eyedropper")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color.uishotInkSecondary)
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(Color.uishotSubtleFill))
                            }
                            .buttonStyle(.plain)
                            .help("Recapturar cores primárias da página")
                        }
                    }

                    let swatches = vm.hasExtractedPageColors
                        ? vm.pagePrimaryColors
                        : ((flowSession?.pageColors.isEmpty == false)
                            ? (flowSession?.pageColors ?? vm.pagePrimaryColors)
                            : vm.pagePrimaryColors)

                    HStack(spacing: 8) {
                        ForEach(swatches, id: \.self) { swatch in
                            let isActive = vm.pointerConfig.hexColor.uppercased() == swatch
                            Button {
                                vm.pointerConfig.hexColor = swatch
                                hexDraft = swatch
                            } label: {
                                Circle()
                                    .fill(PointerColorUtils.swiftUIColor(from: swatch))
                                    .frame(width: 24, height: 24)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white, lineWidth: isActive ? 2 : 0)
                                    )
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white.opacity(isActive ? 0.5 : 0.16), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(swatch)
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("#FF6543", text: $hexDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.uishotInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.uishotSubtleFill))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
                            .onChange(of: hexDraft) { _, newValue in
                                if let normalized = PointerColorUtils.normalizeHex(newValue) {
                                    vm.pointerConfig.hexColor = normalized
                                }
                            }
                            .onSubmit {
                                if let normalized = PointerColorUtils.normalizeHex(hexDraft) {
                                    vm.pointerConfig.hexColor = normalized
                                    hexDraft = normalized
                                } else {
                                    hexDraft = vm.pointerConfig.hexColor
                                }
                            }

                        ColorPicker(
                            "",
                            selection: Binding(
                                get: { PointerColorUtils.swiftUIColor(from: vm.pointerConfig.hexColor) },
                                set: { color in
                                    let hex = PointerColorUtils.hex(from: color)
                                    vm.pointerConfig.hexColor = hex
                                    hexDraft = hex
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                    }
                }
            }

            if vm.pointerConfig.style == .agent {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Texto da etiqueta")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInkSecondary)

                    TextField("uishot, Bot, Demo ou vazio", text: $vm.pointerConfig.badgeText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.uishotInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.uishotSubtleFill))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))

                    Text("Deixe vazio para exibir apenas a seta.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.uishotInkSecondary)
                }
            }

            if vm.pointerConfig.style != .hidden {
                inspectorHairline

                VStack(alignment: .leading, spacing: 8) {
                    Text("Tamanho")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInkSecondary)

                    SidebarSegmentedControl(
                        options: PointerSize.allCases,
                        selection: $vm.pointerConfig.size,
                        label: { $0.label },
                        fontSize: 12
                    )
                }

                Toggle("Efeito de onda no clique", isOn: $vm.pointerConfig.showClickRipple)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.uishotInk)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Suavização do cursor")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInkSecondary)

                    SidebarSegmentedControl(
                        options: CursorSmoothingStrength.allCases,
                        selection: $vm.pointerConfig.cursorSmoothing,
                        label: { $0.shortLabel },
                        fontSize: 11.5
                    )

                    Text("Remove tremores usando mola criticamente amortecida sem rebote.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.uishotInkSecondary)
                }
            }

            inspectorHairline

            autoZoomInspectorSection
        }
    }

    private var autoZoomInspectorSection: some View {
        let clickCount = flowSession?.clickEvents.count ?? 0
        let hasPending = autoZoomSegments.contains(where: { !$0.isAccepted })
        let zoomLevelOptions: [Double] = [1.4, 1.6, 1.8, 2.0, 2.5]
        let mergeWindowOptions: [Double] = [0.8, 1.6, 2.5]

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Zoom automático (cliques)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInkSecondary)
                Spacer()
                Text("\(clickCount) \(clickCount == 1 ? "clique" : "cliques")")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.uishotInkMuted)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Nível padrão")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.uishotInkMuted)
                HStack(spacing: 4) {
                    ForEach(zoomLevelOptions, id: \.self) { level in
                        let isSelected = abs(autoZoomConfig.zoomScale - level) < 0.05
                        Button(String(format: "%.1fx", level)) {
                            autoZoomConfig.zoomScale = level
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium).monospacedDigit())
                        .foregroundStyle(isSelected ? .white : Color.uishotInkSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color.uishotBrand : Color.uishotSubtleFill)
                        )
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Agrupar cliques próximos")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.uishotInkMuted)
                HStack(spacing: 4) {
                    ForEach(mergeWindowOptions, id: \.self) { window in
                        let isSelected = abs(autoZoomConfig.mergeWindow - window) < 0.05
                        Button(String(format: "%.1fs", window)) {
                            autoZoomConfig.mergeWindow = window
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium).monospacedDigit())
                        .foregroundStyle(isSelected ? .white : Color.uishotInkSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color.uishotBrand : Color.uishotSubtleFill)
                        )
                    }
                }
            }

            HStack(spacing: 6) {
                FlowDockCapsuleButton(
                    title: autoZoomSegments.isEmpty ? "Gerar dos cliques" : "Regerar",
                    systemImage: "sparkles",
                    isProminent: autoZoomSegments.isEmpty,
                    isDisabled: clickCount == 0
                ) {
                    regenerateAutoZoomSuggestions()
                }

                if hasPending {
                    FlowDockCapsuleButton(
                        title: "Aceitar todos",
                        systemImage: "checkmark",
                        isProminent: true
                    ) {
                        acceptAllAutoZoomSuggestions()
                    }
                }

                if !autoZoomSegments.isEmpty {
                    Button {
                        clearAllAutoZoomSegments()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.uishotInkSecondary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.uishotSubtleFill))
                    }
                    .buttonStyle(.plain)
                    .help("Limpar todos os zooms automáticos")
                }
            }

            if !autoZoomSegments.isEmpty {
                VStack(spacing: 5) {
                    ForEach(autoZoomSegments) { seg in
                        let isSelected = selectedAutoZoomId == seg.id
                        HStack(spacing: 7) {
                            Button {
                                toggleAutoZoomAccepted(id: seg.id)
                            } label: {
                                Image(systemName: seg.isAccepted ? "checkmark.circle.fill" : "circle.dashed")
                                    .font(.system(size: 13))
                                    .foregroundStyle(seg.isAccepted ? Color.blue : Color.uishotInkMuted)
                            }
                            .buttonStyle(.plain)
                            .help(seg.isAccepted ? "Desativar zoom" : "Aceitar sugestão de zoom")

                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(FlowExporter.formatTimecode(seg.start)) → \(FlowExporter.formatTimecode(seg.end))")
                                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(Color.uishotInk)
                                Text("\(String(format: "%.1fx", seg.zoomScale)) · \(seg.clickCount) \(seg.clickCount == 1 ? "clique" : "cliques") · \(seg.isAccepted ? "Ativo" : "Sugestão")")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(seg.isAccepted ? Color.blue : Color.uishotInkSecondary)
                            }

                            Spacer(minLength: 4)

                            Button {
                                beginEditingAutoZoom(id: seg.id)
                            } label: {
                                Image(systemName: "scope")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.uishotInk)
                                    .frame(width: 22, height: 22)
                                    .background(Circle().fill(Color.uishotSubtleFill))
                            }
                            .buttonStyle(.plain)
                            .help("Editar nível e ponto focal no viewer")

                            Button {
                                removeAutoZoomSegment(id: seg.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(Color.uishotInkSecondary)
                                    .frame(width: 22, height: 22)
                                    .background(Circle().fill(Color.uishotSubtleFill))
                            }
                            .buttonStyle(.plain)
                            .help("Remover este zoom")
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isSelected ? Color.blue.opacity(0.18) : Color.uishotCardFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(
                                    seg.isAccepted ? Color.blue.opacity(0.45) : Color.uishotBorder,
                                    style: StrokeStyle(lineWidth: 0.75, dash: seg.isAccepted ? [] : [4, 3])
                                )
                        )
                    }
                }
            } else if clickCount == 0 {
                Text("Nenhum clique gravado neste vídeo. Você ainda pode usar o zoom manual direto no viewer.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.uishotInkSecondary)
            }
        }
    }

    private var cutWebcamCategoryView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Webcam (PiP)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.uishotInk)

            if !(flowSession?.cameraFrames.isEmpty ?? true) {
                Toggle("Exibir webcam", isOn: $vm.webcamConfig.isVisible)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.uishotInk)

                if vm.webcamConfig.isVisible {
                    inspectorHairline

                    VStack(alignment: .leading, spacing: 6) {
                        Text(vm.webcamConfig.shape == .cutout ? "Lado inferior" : "Posição")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.uishotInkSecondary)

                        if vm.webcamConfig.shape == .cutout {
                            let sideBinding = Binding<WebcamCorner>(
                                get: {
                                    (vm.webcamConfig.corner == .bottomLeft || vm.webcamConfig.corner == .topLeft)
                                        ? .bottomLeft
                                        : .bottomRight
                                },
                                set: { vm.webcamConfig.corner = $0 }
                            )
                            SidebarSegmentedControl(
                                options: [WebcamCorner.bottomLeft, .bottomRight],
                                selection: sideBinding,
                                label: { $0 == .bottomLeft ? "Esquerda" : "Direita" },
                                fontSize: 11.5
                            )
                        } else {
                            SidebarSegmentedControl(
                                options: WebcamCorner.allCases,
                                selection: $vm.webcamConfig.corner,
                                label: { $0.symbol },
                                fontSize: 12,
                                tooltip: { $0.label }
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Formato")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.uishotInkSecondary)
                        SidebarSegmentedControl(
                            options: WebcamShape.allCases,
                            selection: $vm.webcamConfig.shape,
                            label: { $0.label },
                            fontSize: 11.5
                        )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Tamanho")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.uishotInkSecondary)
                        SidebarSegmentedControl(
                            options: WebcamSize.allCases,
                            selection: $vm.webcamConfig.size,
                            label: { $0.label },
                            fontSize: 12
                        )
                    }

                    if vm.webcamConfig.shape != .cutout {
                        Toggle("Borda na cor da marca", isOn: $vm.webcamConfig.showColoredBorder)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.uishotInk)
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(Color.uishotInkMuted)
                    Text("Nenhuma webcam gravada neste take")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                    Text("Ative a câmera na barra lateral antes de iniciar uma nova gravação.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.uishotInkSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            }
        }
    }

    private var cutAudioCategoryView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Áudio e legendas")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.uishotInk)

            if let audioURL = flowSession?.audioURL {
                Toggle("Microfone (narração)", isOn: Binding(
                    get: { audioMixConfig.includeMic },
                    set: { enabled in
                        audioMixConfig.includeMic = enabled
                        applyAudioMixVolumes()
                        if isPlaying && enabled {
                            syncVideoAudio(playing: true, at: playhead)
                        }
                    }
                ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.uishotInk)

                if audioMixConfig.includeMic {
                    HStack(spacing: 8) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.uishotInkSecondary)
                        Slider(
                            value: Binding(
                                get: { Double(audioMixConfig.micVolume) },
                                set: {
                                    audioMixConfig.micVolume = Float($0)
                                    applyAudioMixVolumes()
                                }
                            ),
                            in: 0...1
                        )
                        .controlSize(.small)
                        Text("\(Int((audioMixConfig.clampedMicVolume * 100).rounded()))%")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(Color.uishotInkSecondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                }

                if !transcriptSegments.isEmpty {
                    Toggle("Exibir legendas no vídeo", isOn: $includeSubtitlesInExport)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.uishotInk)
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            toggleAudioOnlyPlayback()
                        } label: {
                            Image(systemName: isAudioOnlyPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Color.uishotBrand))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)
                        .help(isAudioOnlyPlaying ? "Pausar narração" : "Ouvir narração")

                        VStack(alignment: .leading, spacing: 1) {
                            Text("Narração gravada")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.uishotInk)
                            Text("\(FlowExporter.formatDuration(audioOnlyTime)) / \(FlowExporter.formatDuration(audioPlayer?.duration ?? flowSession?.duration ?? 0))")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(Color.uishotInkSecondary)
                        }

                        Spacer(minLength: 4)
                    }

                    Text(audioURL.lastPathComponent)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.uishotInkMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    HStack(spacing: 8) {
                        Menu {
                            ForEach(TranscriptLocale.allCases) { loc in
                                Button {
                                    vm.transcriptLocale = loc
                                } label: {
                                    if vm.transcriptLocale == loc {
                                        Label(loc.label, systemImage: "checkmark")
                                    } else {
                                        Text(loc.label)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(vm.transcriptLocale.label)
                                    .font(.system(size: 11.5, weight: .medium))
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(Color.uishotInkSecondary)
                            }
                            .foregroundStyle(Color.uishotInk)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .modifier(FlowGlassCapsuleModifier(isInteractive: true))
                        }
                        .tint(Color.uishotInk)
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()

                        Spacer(minLength: 4)

                        if isTranscribing {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Transcrevendo…")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.uishotInkSecondary)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .modifier(FlowGlassCapsuleModifier())
                        } else {
                            FlowDockCapsuleButton(
                                title: "Transcrever",
                                systemImage: "waveform",
                                isProminent: true
                            ) {
                                runTranscription(audioURL: audioURL)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.uishotSubtleFill))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
            }

            if let sysAudioURL = flowSession?.systemAudioURL {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Áudio do sistema", isOn: Binding(
                        get: { audioMixConfig.includeSystemAudio },
                        set: { enabled in
                            audioMixConfig.includeSystemAudio = enabled
                            applyAudioMixVolumes()
                            if isPlaying && enabled {
                                syncVideoAudio(playing: true, at: playhead)
                            }
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.uishotInk)

                    if audioMixConfig.includeSystemAudio {
                        HStack(spacing: 8) {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.cyan)
                            Slider(
                                value: Binding(
                                    get: { Double(audioMixConfig.systemVolume) },
                                    set: {
                                        audioMixConfig.systemVolume = Float($0)
                                        applyAudioMixVolumes()
                                    }
                                ),
                                in: 0...1
                            )
                            .controlSize(.small)
                            Text("\(Int((audioMixConfig.clampedSystemVolume * 100).rounded()))%")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(Color.uishotInkSecondary)
                                .frame(width: 34, alignment: .trailing)
                        }
                    }

                    Text(sysAudioURL.lastPathComponent)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.uishotInkMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.uishotSubtleFill))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
            }

            if let sysWarn = vm.systemAudioWarning {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                    Text(sysWarn)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.uishotInkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.75))
            }

            if flowSession?.audioURL == nil && flowSession?.systemAudioURL == nil {
                HStack(spacing: 10) {
                    Image(systemName: "mic.slash")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.uishotInkSecondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Este fluxo foi gravado sem áudio")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.uishotInk)
                        Text(vm.micWarning ?? "Ative o microfone ou o áudio do sistema na barra lateral antes de gravar.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.uishotInkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.uishotSubtleFill))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
            }

            if let transcriptError {
                Text(transcriptError)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            inspectorHairline

            // Legendas (disponível mesmo sem áudio gravado)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("Legendas")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)

                    if !transcriptSegments.isEmpty {
                        Text("\(transcriptSegments.count)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.uishotInkSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule(style: .continuous).fill(Color.uishotSubtleFill))
                    }

                    Spacer()

                    Button {
                        addManualTranscriptSegment()
                    } label: {
                        Label("Adicionar", systemImage: "plus")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.uishotAccent)
                    }
                    .buttonStyle(.plain)
                }

                if transcriptSegments.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "captions.bubble")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(Color.uishotInkMuted)
                        Text("Nenhuma legenda ainda")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.uishotInk)
                        Text("Use \"Transcrever\" (Apple Speech local) ou adicione legendas manualmente.")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.uishotInkSecondary)
                            .multilineTextAlignment(.center)
                        FlowDockCapsuleButton(
                            title: "Adicionar legenda manual",
                            systemImage: "plus",
                            isProminent: false
                        ) {
                            addManualTranscriptSegment()
                        }
                        .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .padding(.horizontal, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.uishotCardFill))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
                } else {
                    VStack(spacing: 7) {
                        ForEach(Array(transcriptSegments.enumerated()), id: \.element.id) { idx, seg in
                            HStack(alignment: .top, spacing: 8) {
                                Button {
                                    playhead = seg.startTime
                                    seekAllVideoAudio(to: seg.startTime)
                                } label: {
                                    Text("\(FlowExporter.formatDuration(seg.startTime)) - \(FlowExporter.formatDuration(seg.endTime))")
                                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                                        .foregroundStyle(Color.uishotInkSecondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3.5)
                                        .background(Capsule(style: .continuous).fill(Color.uishotSubtleFill))
                                }
                                .buttonStyle(.plain)
                                .help("Ir para \(FlowExporter.formatDuration(seg.startTime))")

                                TextField("Texto da legenda", text: $transcriptSegments[idx].text, axis: .vertical)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color.uishotInk)
                                    .lineLimit(1...4)

                                Button {
                                    transcriptSegments.removeAll { $0.id == seg.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Color.uishotInkSecondary)
                                        .frame(width: 22, height: 22)
                                        .background(Circle().fill(Color.uishotSubtleFill))
                                }
                                .buttonStyle(.plain)
                                .help("Remover legenda")
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.uishotSubtleFill))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
                        }
                    }
                }
            }

            inspectorHairline

            // Roteiro e legenda
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Roteiro e legenda")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInkSecondary)
                    Spacer()
                    if let copyFeedbackText {
                        Label(copyFeedbackText, systemImage: "checkmark.circle.fill")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.green)
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                    FlowDockCapsuleButton(
                        title: "Exportar .SRT…",
                        systemImage: "arrow.down.to.line",
                        isProminent: false,
                        isDisabled: transcriptSegments.isEmpty
                    ) {
                        exportSRT()
                    }

                    FlowDockCapsuleButton(
                        title: "Copiar texto (TTS)",
                        systemImage: "doc.on.doc",
                        isProminent: false,
                        isDisabled: transcriptSegments.isEmpty
                    ) {
                        let text = TranscriptExporter.formatPlainScript(transcriptSegments)
                        copyToPasteboard(text, feedback: "Texto TTS copiado")
                    }
                }

                FlowDockCapsuleButton(
                    title: "Copiar para IA",
                    systemImage: "sparkles",
                    isProminent: true,
                    isDisabled: transcriptSegments.isEmpty && stepsDraft.isEmpty
                ) {
                    guard let session = flowSession else { return }
                    var updated = session
                    updated.steps = stepsDraft
                    let script = TranscriptExporter.formatAIAgentScript(session: updated, segments: transcriptSegments)
                    copyToPasteboard(script, feedback: "Roteiro para IA copiado")
                }
            }
        }
    }

    private var cutOutputCategoryView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Saída e corte")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.uishotInk)

            VStack(alignment: .leading, spacing: 8) {
                Text("Otimização / uso")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInkSecondary)

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)],
                    spacing: 7
                ) {
                    ForEach(FlowExportPreset.allCases) { preset in
                        ExportUsageProfileCard(
                            preset: preset,
                            isSelected: exportPreset == preset
                        ) {
                            exportPreset = preset
                        }
                    }
                }

                Text(exportPreset.tooltip)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.uishotInkSecondary)
            }

            inspectorHairline

            VStack(alignment: .leading, spacing: 8) {
                Text("Intervalo ativo")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInkSecondary)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasTimelineEdits ? "Edição ativa" : "Vídeo completo")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.uishotInk)
                        Text("\(FlowExporter.formatTimecode(activeTrimRange.lowerBound)) → \(FlowExporter.formatTimecode(activeTrimRange.upperBound)) · \(String(format: "%.1fs", activeEditedDuration))")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(Color.uishotInkSecondary)
                        if removedSegmentsCount > 0 || abs(playbackSpeed - 1.0) > 0.01 {
                            Text("\(removedSegmentsCount) \(removedSegmentsCount == 1 ? "trecho removido" : "trechos removidos") · \(formatSpeedLabel(playbackSpeed))")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.uishotInkSecondary)
                        }
                    }
                    Spacer()
                    if hasTimelineEdits {
                        Button("Limpar tudo") {
                            resetAllTimelineEdits()
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.uishotAccent)
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.uishotSubtleFill))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
            }

            inspectorHairline

            VStack(alignment: .leading, spacing: 8) {
                Text("Ações rápidas")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInkSecondary)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    FlowDockCapsuleButton(
                        title: hasTimelineEdits ? "Copiar corte MP4" : "Copiar MP4",
                        systemImage: "doc.on.doc",
                        isProminent: false,
                        isDisabled: header.isCopyingMedia || header.isExportingMedia || header.isExportingBundle || (flowSession?.pageFrames.isEmpty ?? true)
                    ) {
                        copyFlowToClipboard(
                            asGif: false,
                            trimRange: activeHeaderTrimRange,
                            keptSegments: activeHeaderKeptSegments,
                            timelineSegments: activeHeaderTimelineSegments,
                            playbackSpeed: activeHeaderSpeed
                        )
                    }

                    FlowDockCapsuleButton(
                        title: hasTimelineEdits ? "Copiar corte GIF" : "Copiar GIF",
                        systemImage: "doc.on.doc",
                        isProminent: false,
                        isDisabled: header.isCopyingMedia || header.isExportingMedia || header.isExportingBundle || (flowSession?.pageFrames.isEmpty ?? true)
                    ) {
                        copyFlowToClipboard(
                            asGif: true,
                            trimRange: activeHeaderTrimRange,
                            keptSegments: activeHeaderKeptSegments,
                            timelineSegments: activeHeaderTimelineSegments,
                            playbackSpeed: activeHeaderSpeed
                        )
                    }
                }

                FlowDockCapsuleButton(
                    title: "Abrir aba Exportar",
                    systemImage: "square.and.arrow.down",
                    isProminent: true,
                    isDisabled: flowSession?.pageFrames.isEmpty ?? true
                ) {
                    exportTargetSegmentId = nil
                    header.selectedTab = .export
                }
            }
        }
    }

    private func showCutFeedback(_ message: String) {
        cutFeedbackText = message
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2400))
            if cutFeedbackText == message {
                cutFeedbackText = nil
            }
        }
    }

    private func captureCurrentFramePrint() {
        guard let session = flowSession, !session.pageFrames.isEmpty else { return }
        let targetSession = vm.targetSessionForFlow(session)
        let shotsDir = targetSession.folderURL
            .appendingPathComponent("shots", isDirectory: true)
            .appendingPathComponent("timeline", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: shotsDir, withIntermediateDirectories: true)
        } catch {
            exportError = error.localizedDescription
            return
        }

        let tsLabel = FlowExporter.formatTimecode(playhead).replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: ".", with: "-")
        let baseName = FlowProjectStore.sanitizeFilename("\(header.sessionNameDraft) \(tsLabel)", fallback: "frame-\(tsLabel)")
        let outURL = FlowProjectStore.uniqueURL(baseName: baseName, extension: "png", in: shotsDir)
        let thumbURL = shotsDir.appendingPathComponent("\(outURL.deletingPathExtension().lastPathComponent).thumb.jpg")
        let t = playhead
        let ptrConfig = vm.pointerConfig
        let camConfig = vm.webcamConfig
        let subs = transcriptSegments
        let burnSubs = includeSubtitlesInExport && !subs.isEmpty
        let activeSeg = activeSegmentIndex.flatMap { segments.indices.contains($0) ? segments[$0] : nil }
        let targetSessionId = targetSession.id
        let presetId = session.presetId
        let theme = session.theme
        let scaleVal = vm.scale
        let autoZoomSnapshot = autoZoomSegments

        Task.detached {
            do {
                let result = try FlowExporter.writeTimelineFramePNG(
                    session: session,
                    timestamp: t,
                    pointerConfig: ptrConfig,
                    webcamConfig: camConfig,
                    subtitles: subs,
                    includeSubtitles: burnSubs,
                    segment: activeSeg,
                    autoZoomSegments: autoZoomSnapshot,
                    outputURL: outURL,
                    thumbURL: thumbURL
                )
                let shot = StudioShot(
                    customName: outURL.deletingPathExtension().lastPathComponent,
                    filename: outURL.lastPathComponent,
                    filePath: outURL.path,
                    thumbnailPath: FileManager.default.fileExists(atPath: thumbURL.path) ? thumbURL.path : outURL.path,
                    mime: "image/png",
                    presetId: presetId,
                    theme: theme,
                    scale: scaleVal,
                    cssWidth: UInt32(max(1, Int(session.cssSize.width.rounded()))),
                    cssHeight: UInt32(max(1, Int(session.cssSize.height.rounded()))),
                    pixelWidth: UInt32(max(1, result.pixelWidth)),
                    pixelHeight: UInt32(max(1, result.pixelHeight)),
                    bytesLen: result.bytesLen,
                    elapsedMs: 0
                )
                await MainActor.run {
                    vm.registerTimelineShot(shot, inSessionId: targetSessionId)
                    showCutFeedback("Print do frame salvo")
                }
            } catch {
                await MainActor.run {
                    exportError = error.localizedDescription
                }
            }
        }
    }

    nonisolated private static func sampleThumbnails(
        from dataList: [Data],
        targetCount: Int,
        maxPixelSize: Int
    ) -> [CGImage] {
        guard !dataList.isEmpty, targetCount > 0 else { return [] }
        let count = min(targetCount, dataList.count)
        var result: [CGImage] = []
        result.reserveCapacity(count)
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        for i in 0..<count {
            let idx = count == 1 ? 0 : Int((Double(i) / Double(count - 1)) * Double(dataList.count - 1))
            if let source = CGImageSourceCreateWithData(dataList[idx] as CFData, nil),
               let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) {
                result.append(thumb)
            }
        }
        return result
    }

    private var stepsPane: some View {
        VStack(spacing: 0) {
            if stepsDraft.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(Color.uishotInkMuted)
                    Text("Nenhuma tela marcada neste fluxo")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                    Text("Clique em elementos durante a gravação ou use ⌘K para marcar telas.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.uishotInkSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                VStack(spacing: 12) {
                    // Palco principal flutuante
                    if let activeIdx = selectedStepIndex {
                        let activeStep = stepsDraft[activeIdx]

                        FlowStepThumbnailView(
                            step: activeStep,
                            includePointer: includePointerInPrints,
                            pointerConfig: vm.pointerConfig,
                            aspectFill: false,
                            cornerRadius: 14,
                            drawShadow: true
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 24)
                        .padding(.top, 8)

                        // Barra compacta flutuante do passo selecionado
                        HStack(spacing: 10) {
                            HStack(spacing: 4) {
                                Button {
                                    toggleStepsPlayback()
                                } label: {
                                    Image(systemName: isPlayingSteps ? "pause.fill" : "play.fill")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(Color.uishotInk)
                                        .frame(width: 26, height: 26)
                                        .background(
                                            Circle()
                                                .fill(isPlayingSteps ? Color.uishotBrand : Color.uishotSubtleFill)
                                        )
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(stepsDraft.count <= 1)
                                .opacity(stepsDraft.count <= 1 ? 0.35 : 1)
                                .help(isPlayingSteps ? "Pausar sequência" : "Reproduzir sequência")

                                Button {
                                    selectAdjacentStep(offset: -1)
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Color.uishotInk)
                                        .frame(width: 24, height: 24)
                                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(activeIdx == 0)
                                .opacity(activeIdx == 0 ? 0.35 : 1)

                                Button {
                                    selectAdjacentStep(offset: 1)
                                } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Color.uishotInk)
                                        .frame(width: 24, height: 24)
                                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(activeIdx >= stepsDraft.count - 1)
                                .opacity(activeIdx >= stepsDraft.count - 1 ? 0.35 : 1)
                            }

                            Text(String(format: "%02d", activeIdx + 1))
                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                                .foregroundStyle(Color.uishotInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(activeStep.isIncluded ? Color.uishotBrand : Color.white.opacity(0.22))
                                )

                            TextField("Título do passo", text: $stepsDraft[activeIdx].title)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.uishotInk)
                                .frame(minWidth: 110, maxWidth: 260)

                            Text("\(activeStep.kind.label) · \(FlowExporter.formatDuration(activeStep.timestamp))")
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(Color.uishotInkSecondary)
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            FlowGlassTogglePill(
                                title: "Incluir",
                                systemImage: activeStep.isIncluded ? "checkmark.circle.fill" : "circle",
                                isOn: $stepsDraft[activeIdx].isIncluded
                            )

                            Button {
                                deleteStep(id: activeStep.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color.uishotInkSecondary)
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(Color.uishotSubtleFill))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Remover passo")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.uishotSubtleFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
                        )
                        .padding(.horizontal, 22)
                    }

                    // Ilha flutuante da timeline
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(Array(stepsDraft.enumerated()), id: \.element.id) { index, step in
                                    let isSelected = index == selectedStepIndex
                                    FlowFilmstripTile(
                                        index: index + 1,
                                        step: step,
                                        isSelected: isSelected,
                                        includePointer: includePointerInPrints,
                                        pointerConfig: vm.pointerConfig,
                                        onSelect: {
                                            stopStepsPlayback()
                                            selectedStepId = step.id
                                        },
                                        onToggleInclude: {
                                            stepsDraft[index].isIncluded.toggle()
                                        }
                                    )
                                    .id(step.id)
                                }
                            }
                            .padding(6)
                        }
                        .background(HorizontalDragScrollHelper())
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.black.opacity(0.28))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
                        )
                        .padding(.horizontal, 22)
                        .onChange(of: selectedStepId) { _, newId in
                            guard let newId else { return }
                            withAnimation(.easeOut(duration: 0.18)) {
                                proxy.scrollTo(newId, anchor: .center)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Dock inferior flutuante sem divisória
            HStack(spacing: 10) {
                FlowGlassTogglePill(
                    title: "Ponteiro nos prints",
                    systemImage: "cursorarrow.click",
                    isOn: $includePointerInPrints
                )

                if let feedback = mediaCopyFeedback {
                    Label(feedback, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Capsule(style: .continuous).fill(Color.green.opacity(0.14)))
                }

                Spacer()

                FlowDockCapsuleButton(
                    title: "Copiar tela",
                    systemImage: "doc.on.doc",
                    isProminent: false,
                    isDisabled: selectedStepIndex == nil
                ) {
                    copySelectedStepToClipboard()
                }

                FlowDockCapsuleButton(
                    title: "Salvar em pasta…",
                    systemImage: "folder",
                    isProminent: false,
                    isDisabled: includedCount == 0
                ) {
                    vm.saveFlowStepsToFolder(
                        steps: stepsDraft,
                        includePointer: includePointerInPrints,
                        pointerConfig: vm.pointerConfig
                    )
                }

                FlowDockCapsuleButton(
                    title: "Adicionar \(includedCount) à galeria",
                    systemImage: "photo.stack",
                    isProminent: true,
                    isDisabled: includedCount == 0
                ) {
                    vm.addFlowStepsToGallery(
                        steps: stepsDraft,
                        includePointer: includePointerInPrints,
                        pointerConfig: vm.pointerConfig
                    )
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
    }

    // MARK: - Aba: Visualizar (Versão principal + Trechos + Recortes salvos)

    private var previewPane: some View {
        HStack(spacing: 16) {
            previewVersionsSidebar
                .frame(width: 280)
                .frame(maxHeight: .infinity)

            previewMainStage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
    }

    private var previewVersionsSidebar: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                // 1. Versão principal
                VStack(alignment: .leading, spacing: 7) {
                    Text("Versão principal")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.uishotInkSecondary)

                    let mainThumb = flowSession?.pageFrame(at: activeTrimRange.lowerBound)?.jpegData ?? flowSession?.pageFrames.first?.jpegData
                    let speedSuffix = abs(playbackSpeed - 1.0) > 0.01 ? " · \(formatSpeedLabel(playbackSpeed))" : ""
                    previewVersionCard(
                        title: "Versão principal",
                        subtitle: "\(hasTimelineEdits ? "Editado" : "Completo") · \(String(format: "%.1fs", activeEditedDuration))\(speedSuffix)",
                        badge: hasTimelineEdits ? "Editado" : nil,
                        jpegData: mainThumb,
                        imageURL: nil,
                        isSelected: previewSelection == .main,
                        icons: []
                    ) {
                        previewSelection = .main
                    }
                }

                // 2. Trechos da timeline
                if segments.count > 1 || segments.contains(where: \.hasVisualEdits) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Trechos da timeline (\(nonRemovedSegments.count))")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.uishotInkSecondary)

                        VStack(spacing: 6) {
                            ForEach(Array(nonRemovedSegments.enumerated()), id: \.element.id) { idx, seg in
                                previewSegmentCard(index: idx, segment: seg)
                            }
                        }
                    }
                }

                // 3. Recortes salvos
                VStack(alignment: .leading, spacing: 7) {
                    Text("Recortes salvos (\(savedExportsForCurrentTake.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.uishotInkSecondary)

                    if savedExportsForCurrentTake.isEmpty {
                        Text("Salve um GIF ou vídeo na sessão para visualizar recortes aqui.")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.uishotInkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.uishotCardFill))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.uishotSubtleFill, lineWidth: 0.75))
                    } else {
                        VStack(spacing: 6) {
                            ForEach(savedExportsForCurrentTake, id: \.media.id) { item in
                                previewVersionCard(
                                    title: item.media.name,
                                    subtitle: "\(String(format: "%.1fs", item.media.duration)) · \(item.media.formattedSize)",
                                    badge: item.media.kind.badgeLabel,
                                    jpegData: nil,
                                    imageURL: item.media.thumbURL,
                                    isSelected: previewSelection == .savedExport(item.media.id),
                                    icons: []
                                ) {
                                    previewSelection = .savedExport(item.media.id)
                                }
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.uishotPanelFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .opacity(0.35)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.24), radius: 18, y: 6)
    }

    private func previewSegmentCard(index: Int, segment seg: TimelineSegment) -> some View {
        let trimmedCaption = seg.captionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let segTitle = trimmedCaption.isEmpty ? "Trecho \(index + 1)" : trimmedCaption
        let segDur = seg.duration / max(0.25, playbackSpeed)
        let segThumb = flowSession?.pageFrame(at: seg.start)?.jpegData
        var segIcons: [String] = []
        if seg.crop.isCropped { segIcons.append("crop") }
        if seg.zoomScale > 1.01 { segIcons.append("plus.magnifyingglass") }
        if !trimmedCaption.isEmpty { segIcons.append("captions.bubble") }

        return previewVersionCard(
            title: segTitle,
            subtitle: "\(FlowExporter.formatTimecode(seg.start)) → \(FlowExporter.formatTimecode(seg.end)) · \(String(format: "%.1fs", segDur))",
            badge: nil,
            jpegData: segThumb,
            imageURL: nil,
            isSelected: previewSelection == .segment(seg.id),
            icons: segIcons
        ) {
            previewSelection = .segment(seg.id)
        }
    }

    private func previewVersionCard(
        title: String,
        subtitle: String,
        badge: String?,
        jpegData: Data?,
        imageURL: URL?,
        isSelected: Bool,
        icons: [String],
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                PreviewFrameThumb(jpegData: jpegData, imageURL: imageURL)
                    .frame(width: 58, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.white.opacity(isSelected ? 0.35 : 0.12), lineWidth: 0.75)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .white : Color.uishotInk)
                            .lineLimit(1)

                        if let badge {
                            Text(badge)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(isSelected ? .white : Color.uishotInkSecondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isSelected ? Color.white.opacity(0.22) : Color.uishotSubtleFill)
                                )
                        }
                    }

                    HStack(spacing: 5) {
                        Text(subtitle)
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.uishotInkSecondary)
                            .lineLimit(1)

                        if !icons.isEmpty {
                            HStack(spacing: 3) {
                                ForEach(icons, id: \.self) { iconName in
                                    Image(systemName: iconName)
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(isSelected ? .white.opacity(0.90) : Color.uishotAccent)
                                }
                            }
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.uishotBrand : Color.uishotCardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.white.opacity(0.24) : Color.uishotBorder,
                        lineWidth: 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var previewMainStage: some View {
        Group {
            if let saved = activeSavedExport {
                savedExportPreviewStage(saved)
            } else if let session = flowSession, !session.pageFrames.isEmpty {
                liveTimelinePreviewStage(session)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "film")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(Color.uishotInkMuted)
                    Text("Sem quadros suficientes para visualizar")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.uishotInkSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.uishotPanelFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .opacity(0.35)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.24), radius: 18, y: 6)
    }

    private func savedExportPreviewStage(_ saved: (sessionId: UUID, media: StudioExportedMedia)) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(saved.media.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.uishotInk)
                            .lineLimit(1)
                        Text(saved.media.kind.badgeLabel)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule(style: .continuous).fill(Color.uishotBrand.opacity(0.85)))
                    }
                    Text("\(String(format: "%.1fs", saved.media.duration)) · \(saved.media.formattedSize) · \(saved.media.filename)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Color.uishotInkSecondary)
                        .lineLimit(1)
                }

                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.uishotMediaWell)

                if saved.media.kind == .mp4 {
                    SavedExportVideoPlayerView(url: saved.media.fileURL)
                } else {
                    SavedExportGifPlayerView(url: saved.media.fileURL)
                        .padding(10)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
            )
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 8) {
                FlowDockCapsuleButton(title: "Copiar", systemImage: "doc.on.doc", isProminent: false) {
                    vm.copyExportedMediaToClipboard(saved.media)
                    showLocalCopyFeedback("\(saved.media.kind.badgeLabel) copiado")
                }

                FlowDockCapsuleButton(title: "Compartilhar", systemImage: "square.and.arrow.up", isProminent: false) {
                    header.shareItems = [saved.media.fileURL]
                }

                FlowDockCapsuleButton(title: "Finder", systemImage: "folder", isProminent: false) {
                    NSWorkspace.shared.activateFileViewerSelecting([saved.media.fileURL])
                }

                FlowDockCapsuleButton(title: "Salvar como…", systemImage: "arrow.down.to.line", isProminent: false) {
                    vm.saveExportedMediaAs(saved.media)
                }

                Spacer()

                Button {
                    vm.deleteExportedMedia(saved.media, fromSessionId: saved.sessionId)
                    previewSelection = .main
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "trash")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("Remover")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.red.opacity(0.92))
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Capsule(style: .continuous).fill(Color.red.opacity(0.14)))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.red.opacity(0.28), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
    }

    private func liveTimelinePreviewStage(_ session: RecordedFlowSession) -> some View {
        let range = resolvedPreviewRange
        let kept = resolvedPreviewKeptSegments
        let segIdx = activePreviewSegment.flatMap { seg in nonRemovedSegments.firstIndex(where: { $0.id == seg.id }) }
        let stageTitle: String = {
            if let seg = activePreviewSegment, let segIdx {
                let caption = seg.captionText.trimmingCharacters(in: .whitespacesAndNewlines)
                return caption.isEmpty ? "Trecho \(segIdx + 1)" : caption
            }
            return "Versão principal"
        }()
        let stageDuration = FlowTimelineMapper.totalOutputDuration(segments: kept, speed: playbackSpeed)

        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(stageTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .lineLimit(1)
                    Text("\(FlowExporter.formatTimecode(range.lowerBound)) → \(FlowExporter.formatTimecode(range.upperBound)) · \(String(format: "%.1fs", stageDuration))")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Color.uishotInkSecondary)
                }

                Spacer()

                if let seg = activePreviewSegment {
                    FlowDockCapsuleButton(title: "Editar", systemImage: "slider.horizontal.3", isProminent: false) {
                        selectedSegmentId = seg.id
                        playhead = seg.start
                        header.selectedTab = .edit
                    }
                }

                FlowDockCapsuleButton(title: "Exportar", systemImage: "square.and.arrow.down", isProminent: false) {
                    exportTargetSegmentId = activePreviewSegment?.id
                    header.selectedTab = .export
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            FlowGifPlayerView(
                session: session,
                pointerConfig: vm.pointerConfig,
                webcamConfig: vm.webcamConfig,
                subtitles: transcriptSegments,
                showSubtitles: includeSubtitlesInExport && !transcriptSegments.isEmpty,
                loopRange: range,
                activeSegments: kept,
                timelineSegments: segments,
                autoZoomSegments: autoZoomSegments,
                playbackSpeed: playbackSpeed,
                loopPlayback: true,
                playhead: $playhead,
                isPlaying: $isPlaying,
                onPlayStateChange: { playing in
                    syncVideoAudio(playing: playing, at: playhead)
                },
                onScrub: { newTime in
                    seekAllVideoAudio(to: newTime)
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 18)

            VStack(spacing: 10) {
                FlowScrubBar(
                    value: $playhead,
                    range: range
                ) { editing in
                    if editing {
                        isPlaying = false
                        pauseAllVideoAudio()
                    } else {
                        seekAllVideoAudio(to: playhead)
                    }
                }

                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        if session.hasAnyAudio {
                            FlowGlassTogglePill(
                                title: "Áudio",
                                systemImage: "speaker.wave.2.fill",
                                isOn: Binding(
                                    get: { audioMixConfig.includeMic || audioMixConfig.includeSystemAudio },
                                    set: { enabled in
                                        audioMixConfig.includeMic = enabled
                                        audioMixConfig.includeSystemAudio = enabled
                                        applyAudioMixVolumes()
                                        if isPlaying && enabled {
                                            syncVideoAudio(playing: true, at: playhead)
                                        }
                                    }
                                )
                            )
                        }
                        if !transcriptSegments.isEmpty {
                            FlowGlassTogglePill(
                                title: "Legendas",
                                systemImage: "captions.bubble.fill",
                                isOn: $includeSubtitlesInExport
                            )
                        }
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 18) {
                        Button {
                            playhead = range.lowerBound
                            if let player = audioPlayer {
                                player.currentTime = min(max(0, range.lowerBound), player.duration)
                            }
                        } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(Color.uishotInk)
                                .frame(width: 28, height: 28)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Voltar ao início")

                        Button {
                            if !isPlaying && playhead >= range.upperBound - 0.05 {
                                playhead = range.lowerBound
                            }
                            isPlaying.toggle()
                        } label: {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.uishotInk)
                                .frame(width: 36, height: 36)
                                .modifier(FlowGlassCircleModifier())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(isPlaying ? "Pausar" : "Reproduzir")

                        Button {
                            let target = min(range.upperBound, playhead + 3.0)
                            playhead = target
                            if let player = audioPlayer {
                                player.currentTime = min(target, player.duration)
                            }
                        } label: {
                            Image(systemName: "goforward.5")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(Color.uishotInk)
                                .frame(width: 28, height: 28)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Avançar")
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 7) {
                        FlowDockCapsuleButton(
                            title: "Copiar GIF",
                            systemImage: "doc.on.doc",
                            isProminent: false,
                            isDisabled: header.isCopyingMedia || header.isExportingMedia || header.isExportingBundle
                        ) {
                            copyFlowToClipboard(
                                asGif: true,
                                trimRange: range,
                                keptSegments: kept,
                                timelineSegments: segments,
                                playbackSpeed: playbackSpeed
                            )
                        }

                        FlowDockCapsuleButton(
                            title: "Copiar MP4",
                            systemImage: "doc.on.doc",
                            isProminent: false,
                            isDisabled: header.isCopyingMedia || header.isExportingMedia || header.isExportingBundle
                        ) {
                            copyFlowToClipboard(
                                asGif: false,
                                trimRange: range,
                                keptSegments: kept,
                                timelineSegments: segments,
                                playbackSpeed: playbackSpeed
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)

            if let exportError {
                Text(exportError)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
            }
        }
    }

    // MARK: - Aba: Exportar

    private var exportTabPane: some View {
        Group {
            if let session = flowSession, !session.pageFrames.isEmpty {
                FlowExportTabView(
                    header: header,
                    session: session,
                    pointerConfig: vm.pointerConfig,
                    webcamConfig: vm.webcamConfig,
                    subtitles: transcriptSegments,
                    nonRemovedSegments: nonRemovedSegments,
                    keptSegments: activeKeptSegments,
                    timelineSegments: segments,
                    autoZoomSegments: autoZoomSegments,
                    trimRange: activeTrimRange,
                    removedSegmentsCount: removedSegmentsCount,
                    playbackSpeed: playbackSpeed,
                    isPointerVisible: vm.pointerConfig.style != .hidden,
                    exportedFileURL: exportedGifURL,
                    targetSegmentId: $exportTargetSegmentId,
                    exportPreset: $exportPreset,
                    includeAudio: Binding(
                        get: { audioMixConfig.includeMic },
                        set: {
                            audioMixConfig.includeMic = $0
                            applyAudioMixVolumes()
                        }
                    ),
                    includeSystemAudio: Binding(
                        get: { audioMixConfig.includeSystemAudio },
                        set: {
                            audioMixConfig.includeSystemAudio = $0
                            applyAudioMixVolumes()
                        }
                    ),
                    includeSubtitles: $includeSubtitlesInExport,
                    webcamVisible: $vm.webcamConfig.isVisible,
                    onTogglePointer: togglePointerTrack,
                    onShare: { shareCurrentContent() },
                    onCopyMedia: { fmt, options, range, kept in
                        copyFlowToClipboard(
                            asGif: fmt == .gif,
                            trimRange: range,
                            keptSegments: kept,
                            timelineSegments: segments,
                            playbackSpeed: playbackSpeed,
                            options: options
                        )
                    },
                    onSaveToSession: { kind, filename, options, range, kept in
                        saveToSession(
                            kind: kind,
                            trimRange: range,
                            keptSegments: kept,
                            timelineSegments: segments,
                            playbackSpeed: playbackSpeed,
                            customFilename: filename,
                            options: options
                        )
                    },
                    onExportToFolder: { fmt, filename, options, range, kept in
                        switch fmt {
                        case .mp4:
                            exportMp4(
                                trimRange: range,
                                keptSegments: kept,
                                timelineSegments: segments,
                                playbackSpeed: playbackSpeed,
                                customFilename: filename,
                                options: options
                            )
                        case .gif:
                            exportGif(
                                trimRange: range,
                                keptSegments: kept,
                                timelineSegments: segments,
                                playbackSpeed: playbackSpeed,
                                customFilename: filename,
                                options: options
                            )
                        case .zip:
                            exportProjectZip(customFilename: filename)
                        }
                    }
                )
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(Color.uishotInkMuted)
                    Text("Sem quadros suficientes para exportar")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.uishotInkSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var inspectorHairline: some View {
        Rectangle()
            .fill(Color.uishotBorder)
            .frame(height: 0.75)
    }

    private func prepareAudioPlayer() {
        let rate = Float(max(0.25, min(4.0, playbackSpeed)))
        if let url = flowSession?.audioURL, FileManager.default.fileExists(atPath: url.path) {
            let player = try? AVAudioPlayer(contentsOf: url)
            player?.enableRate = true
            player?.rate = rate
            player?.volume = audioMixConfig.clampedMicVolume
            player?.prepareToPlay()
            audioPlayer = player
        } else {
            audioPlayer = nil
        }

        if let sysURL = flowSession?.systemAudioURL, FileManager.default.fileExists(atPath: sysURL.path) {
            let sysPlayer = try? AVAudioPlayer(contentsOf: sysURL)
            sysPlayer?.enableRate = true
            sysPlayer?.rate = rate
            sysPlayer?.volume = audioMixConfig.clampedSystemVolume
            sysPlayer?.prepareToPlay()
            systemAudioPlayer = sysPlayer
        } else {
            systemAudioPlayer = nil
        }
    }

    private func syncVideoAudio(playing: Bool, at time: TimeInterval) {
        let rate = Float(max(0.25, min(4.0, playbackSpeed)))
        if playing {
            if audioMixConfig.includeMic, let player = audioPlayer {
                player.enableRate = true
                player.rate = rate
                player.volume = audioMixConfig.clampedMicVolume
                player.currentTime = min(max(0, time), max(0, player.duration - 0.02))
                player.play()
            } else {
                audioPlayer?.pause()
            }

            if audioMixConfig.includeSystemAudio, let sysPlayer = systemAudioPlayer {
                sysPlayer.enableRate = true
                sysPlayer.rate = rate
                sysPlayer.volume = audioMixConfig.clampedSystemVolume
                sysPlayer.currentTime = min(max(0, time), max(0, sysPlayer.duration - 0.02))
                sysPlayer.play()
            } else {
                systemAudioPlayer?.pause()
            }
        } else {
            audioPlayer?.pause()
            systemAudioPlayer?.pause()
        }
    }

    private func toggleAudioOnlyPlayback() {
        guard let player = audioPlayer else { return }
        if isAudioOnlyPlaying {
            stopAudioOnlyPlayback()
        } else {
            if player.currentTime >= player.duration - 0.05 {
                player.currentTime = 0
                audioOnlyTime = 0
            }
            player.play()
            isAudioOnlyPlaying = true
            audioOnlyTimerTask?.cancel()
            audioOnlyTimerTask = Task { @MainActor in
                while !Task.isCancelled && isAudioOnlyPlaying {
                    guard let current = audioPlayer else {
                        stopAudioOnlyPlayback()
                        return
                    }
                    audioOnlyTime = current.currentTime
                    if !current.isPlaying {
                        isAudioOnlyPlaying = false
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(80))
                }
            }
        }
    }

    private func stopAudioOnlyPlayback() {
        isAudioOnlyPlaying = false
        audioOnlyTimerTask?.cancel()
        audioOnlyTimerTask = nil
        audioPlayer?.pause()
    }

    private func stopAllAudio() {
        stopAudioOnlyPlayback()
        audioPlayer?.stop()
        systemAudioPlayer?.stop()
    }

    private func runTranscription(audioURL: URL) {
        guard !isTranscribing else { return }
        transcriptError = nil
        isTranscribing = true
        let locale = vm.transcriptLocale

        Task { @MainActor in
            do {
                let segments = try await FlowTranscriber.transcribe(audioURL: audioURL, locale: locale)
                transcriptSegments = segments
                includeSubtitlesInExport = true
                isTranscribing = false
            } catch {
                transcriptError = error.localizedDescription
                isTranscribing = false
            }
        }
    }

    private func addManualTranscriptSegment() {
        let start = transcriptSegments.last?.endTime ?? 0
        transcriptSegments.append(
            TranscriptSegment(startTime: start, endTime: start + 2.5, text: "")
        )
    }

    private func copyToPasteboard(_ text: String, feedback: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        copyFeedbackText = feedback
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            if copyFeedbackText == feedback {
                copyFeedbackText = nil
            }
        }
    }

    private func exportSRT() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "srt") ?? .plainText]
        panel.canCreateDirectories = true
        let base = FlowProjectStore.sanitizeFilename(header.sessionNameDraft, fallback: "uishot-fluxo")
        panel.nameFieldStringValue = "\(base).srt"
        guard panel.runModal() == .OK, let destURL = panel.url else { return }
        let srt = TranscriptExporter.formatSRT(transcriptSegments)
        try? srt.write(to: destURL, atomically: true, encoding: .utf8)
        NSWorkspace.shared.activateFileViewerSelecting([destURL])
    }

    private func exportGif(
        trimRange: ClosedRange<TimeInterval>? = nil,
        keptSegments: [ClosedRange<TimeInterval>]? = nil,
        timelineSegments: [TimelineSegment] = [],
        playbackSpeed: Double = 1.0,
        customFilename: String? = nil,
        options: FlowExportOptions? = nil
    ) {
        guard let session = flowSession else { return }
        exportError = nil

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.canCreateDirectories = true
        let base = FlowProjectStore.sanitizeFilename(customFilename ?? header.sessionNameDraft, fallback: "uishot-fluxo")
        panel.nameFieldStringValue = "\(base).gif"
        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        let config = vm.pointerConfig
        let camConfig = vm.webcamConfig
        let subs = transcriptSegments
        let burnSubs = includeSubtitlesInExport && !subs.isEmpty
        let maxW = options?.customMaxWidth.map { min($0, 1440) } ?? exportPreset.gifMaxWidth
        let fps = options?.customFps.map { min($0, 24) } ?? exportPreset.gifFps
        let autoZoomSnapshot = autoZoomSegments
        header.isExportingMedia = true
        header.exportStatusLabel = "GIF"
        header.exportProgress = 0
        exportedGifURL = nil
        exportedFileSizeText = ""

        Task.detached {
            do {
                let saved = try FlowExporter.exportGif(
                    session: session,
                    pointerConfig: config,
                    webcamConfig: camConfig,
                    subtitles: subs,
                    includeSubtitles: burnSubs,
                    maxWidth: maxW,
                    fps: fps,
                    trimRange: trimRange,
                    keptSegments: keptSegments,
                    timelineSegments: timelineSegments,
                    autoZoomSegments: autoZoomSnapshot,
                    playbackSpeed: playbackSpeed,
                    destinationURL: destURL
                ) { frac in
                    Task { @MainActor in
                        header.exportProgress = frac
                    }
                }
                let sizeLabel = Self.formattedFileSize(at: saved)
                await MainActor.run {
                    header.isExportingMedia = false
                    header.exportStatusLabel = ""
                    header.exportProgress = 1
                    exportedGifURL = saved
                    exportedFileSizeText = sizeLabel
                }
            } catch {
                await MainActor.run {
                    header.isExportingMedia = false
                    header.exportStatusLabel = ""
                    exportError = error.localizedDescription
                }
            }
        }
    }

    nonisolated private static func formattedFileSize(at url: URL) -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let bytes = (attrs[.size] as? NSNumber)?.doubleValue else { return "" }
        let mb = bytes / (1024.0 * 1024.0)
        if mb >= 1.0 {
            return String(format: "%.1f MB", mb)
        }
        return String(format: "%.0f KB", bytes / 1024.0)
    }

    private func exportMp4(
        trimRange: ClosedRange<TimeInterval>? = nil,
        keptSegments: [ClosedRange<TimeInterval>]? = nil,
        timelineSegments: [TimelineSegment] = [],
        playbackSpeed: Double = 1.0,
        customFilename: String? = nil,
        options: FlowExportOptions? = nil
    ) {
        guard let session = flowSession else { return }
        exportError = nil

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.canCreateDirectories = true
        let base = FlowProjectStore.sanitizeFilename(customFilename ?? header.sessionNameDraft, fallback: "uishot-fluxo")
        panel.nameFieldStringValue = "\(base).mp4"
        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        let config = vm.pointerConfig
        let camConfig = vm.webcamConfig
        let subs = transcriptSegments
        let burnSubs = includeSubtitlesInExport && !subs.isEmpty
        let mixSnapshot = audioMixConfig
        let withAudio = mixSnapshot.hasActiveTrack(
            hasMicAudio: session.audioURL != nil,
            hasSystemAudio: session.systemAudioURL != nil
        )
        let autoZoomSnapshot = autoZoomSegments
        let maxW = options?.customMaxWidth ?? exportPreset.mp4MaxWidth
        let fps = options?.customFps ?? exportPreset.mp4Fps
        let bitrate = exportPreset.mp4Bitrate
        let codec = options?.codec ?? .h264
        let optimizeWeb = options?.optimizeForWeb ?? exportPreset.defaultOptimizeForWeb
        header.isExportingMedia = true
        header.exportStatusLabel = "MP4"
        header.exportProgress = 0
        exportedGifURL = nil
        exportedFileSizeText = ""

        Task.detached {
            do {
                let saved = try await FlowVideoExporter.exportMP4(
                    session: session,
                    pointerConfig: config,
                    webcamConfig: camConfig,
                    subtitles: subs,
                    includeSubtitles: burnSubs,
                    includeAudio: withAudio,
                    audioMixConfig: mixSnapshot,
                    maxWidth: maxW,
                    fps: fps,
                    bitrate: bitrate,
                    codec: codec,
                    optimizeForWeb: optimizeWeb,
                    trimRange: trimRange,
                    keptSegments: keptSegments,
                    timelineSegments: timelineSegments,
                    autoZoomSegments: autoZoomSnapshot,
                    playbackSpeed: playbackSpeed,
                    destinationURL: destURL
                ) { frac in
                    Task { @MainActor in
                        header.exportProgress = frac
                    }
                }
                let sizeLabel = Self.formattedFileSize(at: saved)
                await MainActor.run {
                    header.isExportingMedia = false
                    header.exportStatusLabel = ""
                    header.exportProgress = 1
                    exportedGifURL = saved
                    exportedFileSizeText = sizeLabel
                }
            } catch {
                await MainActor.run {
                    header.isExportingMedia = false
                    header.exportStatusLabel = ""
                    exportError = error.localizedDescription
                }
            }
        }
    }

    private func saveToSession(
        kind: ExportedMediaKind,
        trimRange: ClosedRange<TimeInterval>? = nil,
        keptSegments: [ClosedRange<TimeInterval>]? = nil,
        timelineSegments: [TimelineSegment] = [],
        playbackSpeed: Double = 1.0,
        customFilename: String? = nil,
        options: FlowExportOptions? = nil
    ) {
        guard let session = flowSession,
              !session.pageFrames.isEmpty,
              !header.isExportingMedia,
              !header.isExportingBundle,
              !header.isCopyingMedia else { return }

        vm.saveCurrentFlowEdits(
            name: header.sessionNameDraft,
            steps: stepsDraft,
            transcript: transcriptSegments,
            exportPreset: exportPreset,
            autoZoomSegments: autoZoomSegments,
            autoZoomConfig: autoZoomConfig,
            audioMixConfig: audioMixConfig
        )

        let targetSession = vm.targetSessionForFlow(session)
        let exportsDir = targetSession.folderURL.appendingPathComponent("exports", isDirectory: true)
        let thumbsDir = exportsDir.appendingPathComponent(".thumbs", isDirectory: true)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: exportsDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: thumbsDir, withIntermediateDirectories: true)
        } catch {
            exportError = error.localizedDescription
            return
        }

        let baseName = FlowProjectStore.sanitizeFilename(customFilename ?? header.sessionNameDraft, fallback: "uishot-fluxo")
        let destURL = FlowProjectStore.uniqueURL(
            baseName: baseName,
            extension: kind.fileExtension,
            in: exportsDir
        )
        let mediaId = UUID()
        let thumbURL = thumbsDir.appendingPathComponent("\(mediaId.uuidString).jpg")

        let config = vm.pointerConfig
        let camConfig = vm.webcamConfig
        let subs = transcriptSegments
        let burnSubs = includeSubtitlesInExport && !subs.isEmpty
        let mixSnapshot = audioMixConfig
        let withAudio = mixSnapshot.hasActiveTrack(
            hasMicAudio: session.audioURL != nil,
            hasSystemAudio: session.systemAudioURL != nil
        )
        let preset = exportPreset
        let gifMaxW = options?.customMaxWidth.map { min($0, 1440) } ?? preset.gifMaxWidth
        let gifFps = options?.customFps.map { min($0, 24) } ?? preset.gifFps
        let mp4MaxW = options?.customMaxWidth ?? preset.mp4MaxWidth
        let mp4Fps = options?.customFps ?? preset.mp4Fps
        let codec = options?.codec ?? .h264
        let optimizeWeb = options?.optimizeForWeb ?? preset.defaultOptimizeForWeb
        let normalized = FlowTimelineMapper.normalizedSegments(
            keptSegments: keptSegments,
            trimRange: trimRange,
            fullDuration: session.duration
        )
        let fallbackJpeg = (normalized.first.flatMap { session.pageFrame(at: $0.lowerBound)?.jpegData }) ?? session.pageFrames.first?.jpegData
        let targetSessionId = targetSession.id
        let clipDuration = FlowTimelineMapper.totalOutputDuration(segments: normalized, speed: playbackSpeed)
        let autoZoomSnapshot = autoZoomSegments

        exportError = nil
        savedSessionMedia = nil
        header.savedSessionBadgeText = nil
        header.savedSessionTooltip = ""
        exportedGifURL = nil
        exportedFileSizeText = ""
        header.isExportingMedia = true
        header.exportStatusLabel = kind == .gif ? "Salvando GIF" : "Salvando MP4"
        header.exportProgress = 0

        Task.detached {
            do {
                let savedURL: URL
                switch kind {
                case .gif:
                    savedURL = try FlowExporter.exportGif(
                        session: session,
                        pointerConfig: config,
                        webcamConfig: camConfig,
                        subtitles: subs,
                        includeSubtitles: burnSubs,
                        maxWidth: gifMaxW,
                        fps: gifFps,
                        trimRange: trimRange,
                        keptSegments: keptSegments,
                        timelineSegments: timelineSegments,
                        autoZoomSegments: autoZoomSnapshot,
                        playbackSpeed: playbackSpeed,
                        destinationURL: destURL
                    ) { frac in
                        Task { @MainActor in
                            header.exportProgress = frac
                        }
                    }
                case .mp4:
                    savedURL = try await FlowVideoExporter.exportMP4(
                        session: session,
                        pointerConfig: config,
                        webcamConfig: camConfig,
                        subtitles: subs,
                        includeSubtitles: burnSubs,
                        includeAudio: withAudio,
                        audioMixConfig: mixSnapshot,
                        maxWidth: mp4MaxW,
                        fps: mp4Fps,
                        bitrate: preset.mp4Bitrate,
                        codec: codec,
                        optimizeForWeb: optimizeWeb,
                        trimRange: trimRange,
                        keptSegments: keptSegments,
                        timelineSegments: timelineSegments,
                        autoZoomSegments: autoZoomSnapshot,
                        playbackSpeed: playbackSpeed,
                        destinationURL: destURL
                    ) { frac in
                        Task { @MainActor in
                            header.exportProgress = frac
                        }
                    }
                }

                await StudioSessionStore.generateExportThumbnail(
                    for: savedURL,
                    kind: kind,
                    fallbackJpegData: fallbackJpeg,
                    to: thumbURL
                )

                let attrs = try? FileManager.default.attributesOfItem(atPath: savedURL.path)
                let bytesLen = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
                let finalThumbPath = FileManager.default.fileExists(atPath: thumbURL.path)
                    ? thumbURL.path
                    : savedURL.path

                let media = StudioExportedMedia(
                    id: mediaId,
                    createdAt: Date(),
                    name: savedURL.deletingPathExtension().lastPathComponent,
                    kind: kind,
                    filename: savedURL.lastPathComponent,
                    filePath: savedURL.path,
                    thumbnailPath: finalThumbPath,
                    duration: clipDuration,
                    bytesLen: bytesLen,
                    sourceTakeId: session.id
                )

                await MainActor.run {
                    vm.registerExportedMedia(media, inSessionId: targetSessionId)
                    header.isExportingMedia = false
                    header.exportStatusLabel = ""
                    header.exportProgress = 1
                    savedSessionMedia = (targetSessionId, media)
                    header.savedSessionBadgeText = "Salvo · \(media.formattedSize)"
                    header.savedSessionTooltip = "Abrir sessão para ver \(media.filename)"
                    exportedGifURL = savedURL
                    exportedFileSizeText = media.formattedSize
                }
            } catch {
                await MainActor.run {
                    header.isExportingMedia = false
                    header.exportStatusLabel = ""
                    exportError = error.localizedDescription
                }
            }
        }
    }

    private func exportProjectZip(customFilename: String? = nil) {
        guard let session = flowSession, !header.isExportingBundle, !header.isExportingMedia else { return }
        exportError = nil

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        let base = FlowProjectStore.sanitizeFilename(customFilename ?? header.sessionNameDraft, fallback: "uishot-projeto")
        panel.nameFieldStringValue = "\(base).zip"
        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        let engineRef = vm.engine
        let stepsSnapshot = stepsDraft
        let includePtr = includePointerInPrints
        let ptrConfig = vm.pointerConfig
        let camConfig = vm.webcamConfig
        let subs = transcriptSegments
        let preset = exportPreset
        let autoZoomSnapshot = autoZoomSegments

        header.isExportingBundle = true
        header.bundleProgress = 0
        header.bundleStatusLabel = "Preparando"
        header.exportedBundleURL = nil
        header.exportedBundleSizeText = ""

        Task.detached {
            do {
                let saved = try await FlowProjectBundleExporter.exportZip(
                    engine: engineRef,
                    session: session,
                    steps: stepsSnapshot,
                    includePointerInPrints: includePtr,
                    pointerConfig: ptrConfig,
                    webcamConfig: camConfig,
                    transcriptSegments: subs,
                    exportPreset: preset,
                    autoZoomSegments: autoZoomSnapshot,
                    destinationURL: destURL
                ) { frac, phase in
                    Task { @MainActor in
                        header.bundleProgress = frac
                        header.bundleStatusLabel = phase
                    }
                }
                let sizeLabel = Self.formattedFileSize(at: saved)
                await MainActor.run {
                    header.isExportingBundle = false
                    header.bundleStatusLabel = ""
                    header.bundleProgress = 1
                    header.exportedBundleURL = saved
                    header.exportedBundleSizeText = sizeLabel
                    NSWorkspace.shared.activateFileViewerSelecting([saved])
                }
            } catch {
                await MainActor.run {
                    header.isExportingBundle = false
                    header.bundleStatusLabel = ""
                    exportError = error.localizedDescription
                }
            }
        }
    }

    private func shareCurrentContent() {
        guard !header.isPreparingShare, !header.isExportingMedia, !header.isExportingBundle else { return }
        exportError = nil

        if header.selectedTab == .preview, let saved = activeSavedExport {
            header.shareItems = [saved.media.fileURL]
            return
        }

        let sessionOpt = flowSession
        let ptrConfig = vm.pointerConfig
        let camConfig = vm.webcamConfig
        let subs = transcriptSegments
        let burnSubs = includeSubtitlesInExport && !subs.isEmpty
        let mixSnapshot = audioMixConfig
        let withAudio = mixSnapshot.hasActiveTrack(
            hasMicAudio: sessionOpt?.audioURL != nil,
            hasSystemAudio: sessionOpt?.systemAudioURL != nil
        )
        let preset = exportPreset
        let trimRange = activeHeaderTrimRange
        let keptSegments = activeHeaderKeptSegments
        let timelineSegments = activeHeaderTimelineSegments
        let autoZoomSnapshot = autoZoomSegments
        let speed = activeHeaderSpeed

        guard let session = sessionOpt, !session.pageFrames.isEmpty else { return }
        header.isPreparingShare = true
        header.shareProgress = 0
        let tempVideoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("uishot-fluxo-\(UUID().uuidString).mp4")

        Task.detached {
            do {
                let saved = try await FlowVideoExporter.exportMP4(
                    session: session,
                    pointerConfig: ptrConfig,
                    webcamConfig: camConfig,
                    subtitles: subs,
                    includeSubtitles: burnSubs,
                    includeAudio: withAudio,
                    audioMixConfig: mixSnapshot,
                    maxWidth: preset.mp4MaxWidth,
                    fps: preset.mp4Fps,
                    bitrate: preset.mp4Bitrate,
                    trimRange: trimRange,
                    keptSegments: keptSegments,
                    timelineSegments: timelineSegments,
                    autoZoomSegments: autoZoomSnapshot,
                    playbackSpeed: speed,
                    destinationURL: tempVideoURL
                ) { frac in
                    Task { @MainActor in
                        header.shareProgress = frac
                    }
                }
                await MainActor.run {
                    header.isPreparingShare = false
                    header.shareProgress = 1
                    header.shareItems = [saved]
                }
            } catch {
                await MainActor.run {
                    header.isPreparingShare = false
                    header.shareProgress = 0
                    exportError = error.localizedDescription
                }
            }
        }
    }

    private func showLocalCopyFeedback(_ message: String) {
        mediaCopyFeedback = message
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2400))
            if mediaCopyFeedback == message {
                mediaCopyFeedback = nil
            }
        }
    }

    private func copySelectedStepToClipboard() {
        guard let idx = selectedStepIndex, stepsDraft.indices.contains(idx) else { return }
        let step = stepsDraft[idx]
        let includePtr = includePointerInPrints
        let ptrConfig = vm.pointerConfig
        Task.detached {
            let clipDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("uishot-clipboard", isDirectory: true)
            try? FileManager.default.createDirectory(at: clipDir, withIntermediateDirectories: true)
            let outURL = clipDir.appendingPathComponent("uishot-step-\(UUID().uuidString).png")
            if (try? FlowExporter.writeStepPNG(
                step: step,
                includePointer: includePtr,
                pointerConfig: ptrConfig,
                outputURL: outURL,
                thumbURL: nil
            )) != nil,
               let rawPng = try? Data(contentsOf: outURL) {
                await MainActor.run {
                    let item = NSPasteboardItem()
                    item.setData(outURL.dataRepresentation, forType: .fileURL)
                    item.setData(rawPng, forType: .png)
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.writeObjects([item])
                    showLocalCopyFeedback("Tela copiada")
                }
            }
        }
    }

    private func copyFlowToClipboard(
        asGif: Bool,
        trimRange: ClosedRange<TimeInterval>? = nil,
        keptSegments: [ClosedRange<TimeInterval>]? = nil,
        timelineSegments: [TimelineSegment] = [],
        playbackSpeed: Double = 1.0,
        options: FlowExportOptions? = nil
    ) {
        guard let session = flowSession, !session.pageFrames.isEmpty, !header.isCopyingMedia, !header.isExportingMedia, !header.isExportingBundle else { return }
        exportError = nil
        header.isCopyingMedia = true
        header.copyMediaProgress = 0

        let ptrConfig = vm.pointerConfig
        let camConfig = vm.webcamConfig
        let subs = transcriptSegments
        let burnSubs = includeSubtitlesInExport && !subs.isEmpty
        let mixSnapshot = audioMixConfig
        let withAudio = mixSnapshot.hasActiveTrack(
            hasMicAudio: session.audioURL != nil,
            hasSystemAudio: session.systemAudioURL != nil
        )
        let preset = exportPreset
        let gifMaxW = min(options?.customMaxWidth ?? preset.gifMaxWidth, 960)
        let gifFps = min(options?.customFps ?? preset.gifFps, 15)
        let mp4MaxW = min(options?.customMaxWidth ?? preset.mp4MaxWidth, 1280)
        let mp4Fps = options?.customFps ?? preset.mp4Fps
        let codec = options?.codec ?? .h264
        let optimizeWeb = options?.optimizeForWeb ?? preset.defaultOptimizeForWeb
        let autoZoomSnapshot = autoZoomSegments

        Task.detached {
            do {
                let clipDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("uishot-clipboard", isDirectory: true)
                try? FileManager.default.createDirectory(at: clipDir, withIntermediateDirectories: true)

                if asGif {
                    let outURL = clipDir.appendingPathComponent("uishot-clip-\(UUID().uuidString).gif")
                    let saved = try FlowExporter.exportGif(
                        session: session,
                        pointerConfig: ptrConfig,
                        webcamConfig: camConfig,
                        subtitles: subs,
                        includeSubtitles: burnSubs,
                        maxWidth: gifMaxW,
                        fps: gifFps,
                        trimRange: trimRange,
                        keptSegments: keptSegments,
                        timelineSegments: timelineSegments,
                        autoZoomSegments: autoZoomSnapshot,
                        playbackSpeed: playbackSpeed,
                        destinationURL: outURL
                    ) { frac in
                        Task { @MainActor in
                            header.copyMediaProgress = frac
                        }
                    }
                    await MainActor.run {
                        header.isCopyingMedia = false
                        header.copyMediaProgress = 1
                        vm.copyGifFileToClipboard(saved)
                        showLocalCopyFeedback("GIF copiado para colar")
                    }
                } else {
                    let outURL = clipDir.appendingPathComponent("uishot-clip-\(UUID().uuidString).mp4")
                    let saved = try await FlowVideoExporter.exportMP4(
                        session: session,
                        pointerConfig: ptrConfig,
                        webcamConfig: camConfig,
                        subtitles: subs,
                        includeSubtitles: burnSubs,
                        includeAudio: withAudio,
                        audioMixConfig: mixSnapshot,
                        maxWidth: mp4MaxW,
                        fps: mp4Fps,
                        bitrate: min(preset.mp4Bitrate, 3_500_000),
                        codec: codec,
                        optimizeForWeb: optimizeWeb,
                        trimRange: trimRange,
                        keptSegments: keptSegments,
                        timelineSegments: timelineSegments,
                        autoZoomSegments: autoZoomSnapshot,
                        playbackSpeed: playbackSpeed,
                        destinationURL: outURL
                    ) { frac in
                        Task { @MainActor in
                            header.copyMediaProgress = frac
                        }
                    }
                    await MainActor.run {
                        header.isCopyingMedia = false
                        header.copyMediaProgress = 1
                        vm.copyVideoFileToClipboard(saved)
                        showLocalCopyFeedback("Vídeo MP4 copiado para colar")
                    }
                }
            } catch {
                await MainActor.run {
                    header.isCopyingMedia = false
                    header.copyMediaProgress = 0
                    exportError = error.localizedDescription
                }
            }
        }
    }
}

struct MacSharePickerAnchor: NSViewRepresentable {
    @Binding var items: [URL]

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard !items.isEmpty else { return }
        let snapshot = items
        DispatchQueue.main.async {
            items = []
            let picker = NSSharingServicePicker(items: snapshot)
            picker.show(relativeTo: nsView.bounds, of: nsView, preferredEdge: .minY)
        }
    }
}

private struct HorizontalDragScrollHelper: NSViewRepresentable {
    func makeNSView(context: Context) -> HorizontalDragScrollNSView {
        HorizontalDragScrollNSView()
    }

    func updateNSView(_ nsView: HorizontalDragScrollNSView, context: Context) {}
}

private final class HorizontalDragScrollNSView: NSView {
    private var eventMonitor: Any?
    private var isTracking = false
    private var isDragging = false
    private var startWindowX: CGFloat = 0
    private var startOriginX: CGFloat = 0

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && eventMonitor == nil {
            installMonitor()
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            removeMonitor()
        }
    }

    deinit {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
    }

    private func enclosingNSScrollView() -> NSScrollView? {
        var cur: NSView? = superview
        while let view = cur {
            if let sv = view as? NSScrollView {
                return sv
            }
            cur = view.superview
        }
        return nil
    }

    private func installMonitor() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            guard let self,
                  let window = self.window,
                  event.window === window,
                  let scrollView = self.enclosingNSScrollView() else {
                return event
            }

            switch event.type {
            case .leftMouseDown:
                let local = scrollView.convert(event.locationInWindow, from: nil)
                if scrollView.bounds.contains(local) {
                    self.isTracking = true
                    self.isDragging = false
                    self.startWindowX = event.locationInWindow.x
                    self.startOriginX = scrollView.contentView.bounds.origin.x
                } else {
                    self.isTracking = false
                    self.isDragging = false
                }
                return event

            case .leftMouseDragged:
                guard self.isTracking else { return event }
                let dx = event.locationInWindow.x - self.startWindowX
                if !self.isDragging && abs(dx) > 5 {
                    self.isDragging = true
                }
                guard self.isDragging, let docView = scrollView.documentView else {
                    return event
                }
                let clipView = scrollView.contentView
                let maxX = max(0, docView.bounds.width - clipView.bounds.width)
                let nextX = max(0, min(maxX, self.startOriginX - dx))
                clipView.scroll(to: NSPoint(x: nextX, y: clipView.bounds.origin.y))
                scrollView.reflectScrolledClipView(clipView)
                return nil

            case .leftMouseUp:
                let swallow = self.isDragging
                self.isTracking = false
                self.isDragging = false
                return swallow ? nil : event

            default:
                return event
            }
        }
    }

    private func removeMonitor() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
    }
}

private struct FlowFilmstripTile: View {
    let index: Int
    let step: RecordedFlowStep
    let isSelected: Bool
    let includePointer: Bool
    let pointerConfig: PointerConfig
    let onSelect: () -> Void
    let onToggleInclude: () -> Void

    var body: some View {
        ZStack {
            FlowStepThumbnailView(
                step: step,
                includePointer: includePointer,
                pointerConfig: pointerConfig,
                aspectFill: true,
                cornerRadius: 6,
                drawShadow: false
            )
            .opacity(step.isIncluded ? 1.0 : 0.42)

            VStack {
                HStack {
                    Text(String(format: "%02d", index))
                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.black.opacity(0.62))
                        )

                    Spacer()

                    Button(action: onToggleInclude) {
                        Image(systemName: step.isIncluded ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(step.isIncluded ? Color.uishotBrand : Color.white.opacity(0.85))
                            .background(
                                Circle()
                                    .fill(step.isIncluded ? Color.white : Color.uishotMediaWell)
                                    .frame(width: 11, height: 11)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(step.isIncluded ? "Remover da exportação" : "Incluir na exportação")
                }

                Spacer()

                HStack {
                    Spacer()
                    Text(FlowExporter.formatDuration(step.timestamp))
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color.black.opacity(0.6))
                        )
                }
            }
            .padding(4)
        }
        .frame(width: 96, height: 60)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.uishotBrand : Color.clear,
                    lineWidth: 2.5
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onTapGesture(perform: onSelect)
    }
}

private struct FlowStepThumbnailView: NSViewRepresentable {
    let step: RecordedFlowStep
    let includePointer: Bool
    let pointerConfig: PointerConfig
    var aspectFill: Bool = false
    var cornerRadius: CGFloat = 8
    var drawShadow: Bool = false

    func makeNSView(context: Context) -> FlowStepThumbNSView {
        FlowStepThumbNSView()
    }

    func updateNSView(_ nsView: FlowStepThumbNSView, context: Context) {
        nsView.update(
            step: step,
            includePointer: includePointer,
            pointerConfig: pointerConfig,
            aspectFill: aspectFill,
            cornerRadius: cornerRadius,
            drawShadow: drawShadow
        )
    }
}

private final class FlowStepThumbNSView: NSView {
    private var step: RecordedFlowStep?
    private var includePointer: Bool = false
    private var pointerConfig: PointerConfig = PointerConfig()
    private var aspectFill: Bool = false
    private var cornerRadius: CGFloat = 8
    private var drawShadow: Bool = false
    private var decodedImage: CGImage?
    private var lastJpegCount: Int = -1

    func update(
        step: RecordedFlowStep,
        includePointer: Bool,
        pointerConfig: PointerConfig,
        aspectFill: Bool,
        cornerRadius: CGFloat,
        drawShadow: Bool
    ) {
        if self.step?.id != step.id || self.lastJpegCount != step.jpegData.count || self.aspectFill != aspectFill {
            if aspectFill {
                self.decodedImage = Self.decodeThumbnail(from: step.jpegData, maxPixelSize: 260)
                    ?? FlowExporter.decodeCGImage(from: step.jpegData)
            } else {
                self.decodedImage = FlowExporter.decodeCGImage(from: step.jpegData)
            }
            self.lastJpegCount = step.jpegData.count
        }
        self.step = step
        self.includePointer = includePointer
        self.pointerConfig = pointerConfig
        self.aspectFill = aspectFill
        self.cornerRadius = cornerRadius
        self.drawShadow = drawShadow
        needsDisplay = true
    }

    private static func decodeThumbnail(from data: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext,
              let img = decodedImage,
              let step else { return }

        let imgW = CGFloat(max(1, img.width))
        let imgH = CGFloat(max(1, img.height))

        let containerRect: CGRect
        let drawRect: CGRect
        if aspectFill {
            containerRect = bounds
            let fillScale = max(bounds.width / imgW, bounds.height / imgH)
            let drawW = imgW * fillScale
            let drawH = imgH * fillScale
            drawRect = CGRect(
                x: bounds.midX - drawW / 2,
                y: bounds.midY - drawH / 2,
                width: drawW,
                height: drawH
            )
        } else {
            let safeBounds = drawShadow ? bounds.insetBy(dx: 14, dy: 14) : bounds
            let fitScale = min(safeBounds.width / imgW, safeBounds.height / imgH)
            let drawW = imgW * fitScale
            let drawH = imgH * fitScale
            let fitted = CGRect(
                x: safeBounds.midX - drawW / 2,
                y: safeBounds.midY - drawH / 2,
                width: drawW,
                height: drawH
            )
            containerRect = fitted
            drawRect = fitted
        }

        let clip = CGPath(
            roundedRect: containerRect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )

        if drawShadow {
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -8),
                blur: 24,
                color: NSColor.black.withAlphaComponent(0.44).cgColor
            )
            ctx.addPath(clip)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }

        ctx.saveGState()
        ctx.addPath(clip)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(img, in: drawRect)
        if includePointer, let pt = step.clickCssPoint {
            let ripples: [(point: CGPoint, progress: CGFloat)] =
                pointerConfig.showClickRipple ? [(pt, 0.32)] : []
            PointerOverlayRenderer.draw(
                in: ctx,
                rect: drawRect,
                cssSize: step.cssSize,
                cssPoint: pt,
                isPressed: false,
                clickRipples: ripples,
                config: pointerConfig
            )
        }
        ctx.restoreGState()

        ctx.addPath(clip)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()
    }
}

private struct PointerStylePreviewBox: NSViewRepresentable {
    let config: PointerConfig

    func makeNSView(context: Context) -> PointerPreviewNSView {
        PointerPreviewNSView()
    }

    func updateNSView(_ nsView: PointerPreviewNSView, context: Context) {
        nsView.config = config
    }
}

private final class PointerPreviewNSView: NSView {
    var config = PointerConfig() {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let path = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        NSColor.black.withAlphaComponent(0.32).setFill()
        ctx.fill(bounds)

        // Grade sutil para dar referência de contraste
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.07).cgColor)
        ctx.setLineWidth(0.5)
        let step: CGFloat = 16
        var x: CGFloat = step
        while x < bounds.width {
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: bounds.height))
            x += step
        }
        var y: CGFloat = step
        while y < bounds.height {
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: bounds.width, y: y))
            y += step
        }
        ctx.strokePath()

        let cssSize = CGSize(width: bounds.width * 3.0, height: bounds.height * 3.0)
        let pt = CGPoint(x: cssSize.width * 0.34, y: cssSize.height * 0.36)
        let ripples: [(point: CGPoint, progress: CGFloat)] =
            config.showClickRipple ? [(pt, 0.42)] : []
        PointerOverlayRenderer.draw(
            in: ctx,
            rect: bounds,
            cssSize: cssSize,
            cssPoint: pt,
            isPressed: false,
            clickRipples: ripples,
            config: config
        )
        ctx.restoreGState()

        ctx.addPath(path)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()
    }
}

struct FlowGifPlayerView: View {
    let session: RecordedFlowSession
    let pointerConfig: PointerConfig
    let webcamConfig: WebcamConfig
    let subtitles: [TranscriptSegment]
    let showSubtitles: Bool
    var loopRange: ClosedRange<TimeInterval>? = nil
    var activeSegments: [ClosedRange<TimeInterval>] = []
    var timelineSegments: [TimelineSegment] = []
    var autoZoomSegments: [AutoZoomSegment] = []
    var suppressCropPreview: Bool = false
    var playbackSpeed: Double = 1.0
    var loopPlayback: Bool = true
    @Binding var playhead: TimeInterval
    @Binding var isPlaying: Bool
    let onPlayStateChange: (Bool) -> Void
    let onScrub: (TimeInterval) -> Void

    @State private var timerTask: Task<Void, Never>?

    var body: some View {
        FlowGifCanvasView(
            session: session,
            pointerConfig: pointerConfig,
            webcamConfig: webcamConfig,
            subtitles: subtitles,
            showSubtitles: showSubtitles,
            timelineSegments: timelineSegments,
            autoZoomSegments: autoZoomSegments,
            suppressCropPreview: suppressCropPreview,
            timestamp: playhead
        )
        .onAppear { startLoop() }
        .onDisappear {
            timerTask?.cancel()
            timerTask = nil
        }
        .onChange(of: isPlaying) { _, playing in
            onPlayStateChange(playing)
            if playing {
                startLoop()
            } else {
                timerTask?.cancel()
                timerTask = nil
            }
        }
    }

    private func resolvedRanges() -> [ClosedRange<TimeInterval>] {
        let fullDur = max(0.3, session.duration)
        if !activeSegments.isEmpty {
            return activeSegments
        }
        let lo = max(0, loopRange?.lowerBound ?? 0)
        let hi = max(lo + 0.2, min(fullDur, loopRange?.upperBound ?? fullDur))
        return [lo...hi]
    }

    private func startLoop() {
        timerTask?.cancel()
        guard isPlaying else { return }
        timerTask = Task { @MainActor in
            while !Task.isCancelled && isPlaying {
                try? await Task.sleep(for: .milliseconds(50))
                let ranges = resolvedRanges()
                guard let first = ranges.first, let last = ranges.last else { continue }
                let clampedSpeed = max(0.25, min(4.0, playbackSpeed))
                let next = playhead + 0.05 * clampedSpeed

                if ranges.contains(where: { next >= $0.lowerBound && next <= $0.upperBound }) {
                    playhead = next
                } else if let upcoming = ranges.first(where: { $0.lowerBound > next }) {
                    playhead = upcoming.lowerBound
                    onScrub(upcoming.lowerBound)
                } else if next < first.lowerBound {
                    playhead = first.lowerBound
                    onScrub(first.lowerBound)
                } else {
                    if loopPlayback {
                        playhead = first.lowerBound
                        onScrub(first.lowerBound)
                    } else {
                        playhead = last.upperBound
                        isPlaying = false
                        return
                    }
                }
            }
        }
    }
}

// MARK: - Timeline Multi-Faixa Estilo DaVinci Resolve Cut

private struct CutTimelineView: View {
    let duration: TimeInterval
    @Binding var playhead: TimeInterval
    @Binding var trimStart: TimeInterval
    @Binding var trimEnd: TimeInterval
    @Binding var zoom: CGFloat
    var segments: [TimelineSegment] = []
    @Binding var selectedSegmentId: UUID?
    let screenThumbs: [NSImage]
    let webcamThumbs: [NSImage]
    let waveformPeaks: [Float]
    var systemWaveformPeaks: [Float] = []
    let hasWebcam: Bool
    let hasAudio: Bool
    var hasSystemAudio: Bool = false
    let isPointerVisible: Bool
    let isWebcamVisible: Bool
    let isAudioEnabled: Bool
    var isSystemAudioEnabled: Bool = true
    let steps: [RecordedFlowStep]
    var autoZoomSegments: [AutoZoomSegment] = []
    var selectedAutoZoomId: UUID? = nil
    let onTogglePointer: () -> Void
    let onToggleWebcam: () -> Void
    let onToggleAudio: () -> Void
    var onToggleSystemAudio: () -> Void = {}
    var onSelectSegment: (UUID) -> Void = { _ in }
    var onToggleSegmentRemoved: (UUID) -> Void = { _ in }
    var onSelectAutoZoom: (UUID) -> Void = { _ in }
    var onToggleAcceptAutoZoom: (UUID) -> Void = { _ in }
    var onEditAutoZoom: (UUID) -> Void = { _ in }
    var onDeleteAutoZoom: (UUID) -> Void = { _ in }
    let onScrubStart: () -> Void
    let onScrubEnd: (TimeInterval) -> Void

    @State private var isScrubbing = false
    @State private var isDraggingIn = false
    @State private var isDraggingOut = false

    private let headerWidth: CGFloat = 184
    private let rulerHeight: CGFloat = 30
    private let v1Height: CGFloat = 60
    private let z1Height: CGFloat = 26
    private let v2Height: CGFloat = 44
    private let a1Height: CGFloat = 44
    private let a2Height: CGFloat = 38
    private let trackSpacing: CGFloat = 5
    private let verticalPad: CGFloat = 7
    private let zoomSteps: [CGFloat] = [1.0, 2.0, 3.0, 4.0]

    private var showsAutoZoomTrack: Bool {
        !autoZoomSegments.isEmpty
    }

    private var tracksAreaHeight: CGFloat {
        var total = v1Height + v2Height + a1Height + trackSpacing * 2 + verticalPad * 2
        if showsAutoZoomTrack {
            total += z1Height + trackSpacing
        }
        if hasSystemAudio {
            total += a2Height + trackSpacing
        }
        return total
    }

    private var totalHeight: CGFloat {
        rulerHeight + tracksAreaHeight
    }

    var body: some View {
        HStack(spacing: 0) {
            trackHeadersColumn
                .frame(width: headerWidth)

            Rectangle()
                .fill(Color.uishotSubtleFill)
                .frame(width: 0.75)

            GeometryReader { outerGeo in
                let minCanvasW = max(240, outerGeo.size.width)
                let baseW = max(minCanvasW, CGFloat(max(0.3, duration)) * 72.0)
                let canvasW = baseW * max(1.0, zoom)

                ScrollView(.horizontal, showsIndicators: canvasW > minCanvasW + 1) {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            rulerLayer(width: canvasW)
                                .frame(width: canvasW, height: rulerHeight)

                            Rectangle()
                                .fill(Color.uishotSubtleFill)
                                .frame(width: canvasW, height: 0.75)

                            ZStack(alignment: .topLeading) {
                                VStack(spacing: trackSpacing) {
                                    screenTrackLayer(width: canvasW)
                                        .frame(width: canvasW, height: v1Height)

                                    if showsAutoZoomTrack {
                                        autoZoomTrackLayer(width: canvasW)
                                            .frame(width: canvasW, height: z1Height)
                                    }

                                    webcamTrackLayer(width: canvasW)
                                        .frame(width: canvasW, height: v2Height)

                                    audioTrackLayer(width: canvasW)
                                        .frame(width: canvasW, height: a1Height)

                                    if hasSystemAudio {
                                        systemAudioTrackLayer(width: canvasW)
                                            .frame(width: canvasW, height: a2Height)
                                    }
                                }
                                .padding(.vertical, verticalPad)

                                trimOverlayLayer(width: canvasW, height: tracksAreaHeight)
                                if segments.count > 1 || segments.contains(where: \.hasVisualEdits) {
                                    segmentsOverlayLayer(width: canvasW, height: tracksAreaHeight)
                                }
                            }
                            .frame(width: canvasW, height: tracksAreaHeight)
                        }

                        // Linha do playhead cruzando régua + V1 + V2 + A1
                        playheadLine(width: canvasW)
                    }
                    .frame(width: canvasW, height: totalHeight, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { gesture in
                                if !isScrubbing {
                                    isScrubbing = true
                                    onScrubStart()
                                }
                                let frac = min(1.0, max(0.0, Double(gesture.location.x / max(1, canvasW))))
                                let target = frac * duration
                                playhead = target
                                if segments.count > 1,
                                   let hit = segments.first(where: { target >= $0.start && target <= $0.end }) {
                                    selectedSegmentId = hit.id
                                    onSelectSegment(hit.id)
                                }
                            }
                            .onEnded { gesture in
                                let frac = min(1.0, max(0.0, Double(gesture.location.x / max(1, canvasW))))
                                let target = frac * duration
                                playhead = target
                                isScrubbing = false
                                onScrubEnd(target)
                            }
                    )
                    .overlay(alignment: .topLeading) {
                        trimHandlesOverlay(width: canvasW)
                    }
                    .background(TimelineWheelScrollHelper())
                }
            }
            .frame(height: totalHeight)
        }
        .frame(height: totalHeight)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.uishotTimelineTrackBg)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
        )
    }

    private var trackHeadersColumn: some View {
        VStack(spacing: 0) {
            // Cabeçalho da régua + controles de zoom (- / 1x / +)
            HStack(spacing: 4) {
                Text("TIMELINE")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.uishotInkSecondary)
                    .tracking(0.6)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Button {
                        if let prev = zoomSteps.last(where: { $0 < zoom - 0.05 }) {
                            zoom = prev
                        }
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(zoom <= 1.05 ? Color.uishotInkMuted : Color.uishotInk)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(zoom <= 1.05 ? Color.uishotCardFill : Color.uishotSubtleFill))
                    }
                    .buttonStyle(.plain)
                    .disabled(zoom <= 1.05)
                    .help("Reduzir zoom (-)")

                    Button {
                        if zoom < 1.5 {
                            zoom = 2.0
                        } else if zoom < 2.5 {
                            zoom = 3.0
                        } else if zoom < 3.5 {
                            zoom = 4.0
                        } else {
                            zoom = 1.0
                        }
                    } label: {
                        Text("\(Int(zoom))x")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.uishotInk)
                            .frame(minWidth: 26, minHeight: 18, maxHeight: 18)
                            .background(Capsule(style: .continuous).fill(Color.uishotSubtleFill))
                    }
                    .buttonStyle(.plain)
                    .help("Alternar zoom da timeline (1x, 2x, 3x, 4x)")

                    Button {
                        if let next = zoomSteps.first(where: { $0 > zoom + 0.05 }) {
                            zoom = next
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(zoom >= 3.95 ? Color.uishotInkMuted : Color.uishotInk)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(zoom >= 3.95 ? Color.uishotCardFill : Color.uishotSubtleFill))
                    }
                    .buttonStyle(.plain)
                    .disabled(zoom >= 3.95)
                    .help("Aumentar zoom (+)")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: rulerHeight)

            Rectangle()
                .fill(Color.uishotBorder)
                .frame(height: 0.75)

            VStack(spacing: trackSpacing) {
                // V1 Tela
                HStack(spacing: 8) {
                    trackBadge("V1", color: .uishotBrand)
                    Text("Tela")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.uishotInk)
                    Spacer(minLength: 4)
                    Button(action: onTogglePointer) {
                        Image(systemName: isPointerVisible ? "cursorarrow.motionlines" : "eye.slash")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isPointerVisible ? Color.uishotInk : Color.uishotInkMuted)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(isPointerVisible ? Color.uishotSubtleFill : Color.uishotCardFill))
                    }
                    .buttonStyle(.plain)
                    .help(isPointerVisible ? "Ocultar ponteiro" : "Mostrar ponteiro")
                }
                .padding(.horizontal, 12)
                .frame(height: v1Height)

                if showsAutoZoomTrack {
                    HStack(spacing: 8) {
                        trackBadge("Z1", color: .blue)
                        Text("Zoom")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.uishotInk)
                        Spacer(minLength: 4)
                        Text("\(autoZoomSegments.filter(\.isAccepted).count)/\(autoZoomSegments.count)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.uishotInkSecondary)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: z1Height)
                }

                // V2 Webcam
                HStack(spacing: 8) {
                    trackBadge("V2", color: hasWebcam ? .purple : .gray.opacity(0.45))
                    Text("Cam")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(hasWebcam ? Color.uishotInk : Color.uishotInkMuted)
                    Spacer(minLength: 4)
                    Button(action: onToggleWebcam) {
                        Image(systemName: isWebcamVisible && hasWebcam ? "eye.fill" : "eye.slash.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(hasWebcam ? (isWebcamVisible ? Color.uishotInk : Color.uishotInkMuted) : Color.uishotInkMuted.opacity(0.6))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(hasWebcam && isWebcamVisible ? Color.uishotSubtleFill : Color.uishotCardFill))
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasWebcam)
                    .help(hasWebcam ? (isWebcamVisible ? "Ocultar webcam" : "Exibir webcam") : "Sem webcam gravada")
                }
                .padding(.horizontal, 12)
                .frame(height: v2Height)

                // A1 Áudio
                HStack(spacing: 8) {
                    trackBadge("A1", color: hasAudio ? .green : .gray.opacity(0.45))
                    Text("Áudio")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(hasAudio ? Color.uishotInk : Color.uishotInkMuted)
                    Spacer(minLength: 4)
                    Button(action: onToggleAudio) {
                        Image(systemName: isAudioEnabled && hasAudio ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(hasAudio ? (isAudioEnabled ? Color.uishotInk : Color.red.opacity(0.85)) : Color.uishotInkMuted.opacity(0.6))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(hasAudio && isAudioEnabled ? Color.uishotSubtleFill : Color.uishotCardFill))
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasAudio)
                    .help(hasAudio ? (isAudioEnabled ? "Mutar áudio" : "Ativar áudio") : "Sem áudio gravado")
                }
                .padding(.horizontal, 12)
                .frame(height: a1Height)

                if hasSystemAudio {
                    HStack(spacing: 8) {
                        trackBadge("A2", color: .cyan)
                        Text("Sist.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.uishotInk)
                        Spacer(minLength: 4)
                        Button(action: onToggleSystemAudio) {
                            Image(systemName: isSystemAudioEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(isSystemAudioEnabled ? Color.uishotInk : Color.red.opacity(0.85))
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(isSystemAudioEnabled ? Color.uishotSubtleFill : Color.uishotCardFill))
                        }
                        .buttonStyle(.plain)
                        .help(isSystemAudioEnabled ? "Mutar áudio do sistema" : "Ativar áudio do sistema")
                    }
                    .padding(.horizontal, 12)
                    .frame(height: a2Height)
                }
            }
            .padding(.vertical, verticalPad)
        }
    }

    private func trackBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 20)
            .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(color.opacity(0.85)))
    }

    private func rulerLayer(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Color.uishotSubtleFill

            Canvas { ctx, size in
                let stepSeconds: Double
                let pxPerSec = Double(size.width) / max(0.3, duration)
                if pxPerSec > 110 {
                    stepSeconds = 1.0
                } else if pxPerSec > 55 {
                    stepSeconds = 2.0
                } else if pxPerSec > 25 {
                    stepSeconds = 5.0
                } else {
                    stepSeconds = 10.0
                }

                let minorStep = stepSeconds / 2.0
                var t: Double = 0
                while t <= duration + 0.001 {
                    let x = CGFloat(t / max(0.3, duration)) * size.width
                    let isMajor = abs((t / stepSeconds).rounded() - (t / stepSeconds)) < 0.01
                    let tickH: CGFloat = isMajor ? 8 : 4
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: size.height - tickH))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(path, with: .color(.white.opacity(isMajor ? 0.36 : 0.16)), lineWidth: 0.75)

                    if isMajor && x < size.width - 28 {
                        let label = Text(FlowExporter.formatDuration(t))
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundStyle(Color.uishotInkSecondary)
                        ctx.draw(label, at: CGPoint(x: x + 4, y: 10), anchor: .leading)
                    }
                    t += minorStep
                }
            }

            // Marcadores de passos na régua
            ForEach(steps) { step in
                let x = CGFloat(min(1, max(0, step.timestamp / max(0.3, duration)))) * width
                Rectangle()
                    .fill(Color.uishotBrand)
                    .frame(width: 6, height: 6)
                    .rotationEffect(.degrees(45))
                    .position(x: max(4, min(width - 4, x)), y: rulerHeight - 5)
                    .onTapGesture {
                        onScrubStart()
                        playhead = step.timestamp
                        onScrubEnd(step.timestamp)
                    }
                    .help(step.title)
            }
        }
    }

    private func screenTrackLayer(width: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.uishotSubtleFill)

            if !screenThumbs.isEmpty {
                HStack(spacing: 0) {
                    let tileW = width / CGFloat(screenThumbs.count)
                    ForEach(Array(screenThumbs.enumerated()), id: \.offset) { _, img in
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: tileW, height: v1Height)
                            .clipped()
                    }
                }
            } else {
                Text("Tela")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.uishotInkMuted)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.uishotBrand.opacity(0.35), lineWidth: 0.75)
        )
    }

    private func autoZoomTrackLayer(width: CGFloat) -> some View {
        let safeDur = max(0.3, duration)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.blue.opacity(0.08))

            ForEach(autoZoomSegments) { seg in
                let xStart = CGFloat(min(1, max(0, seg.start / safeDur))) * width
                let xEnd = CGFloat(min(1, max(0, seg.end / safeDur))) * width
                let segW = max(14, xEnd - xStart)
                let isSelected = selectedAutoZoomId == seg.id

                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(seg.isAccepted ? Color.blue.opacity(isSelected ? 0.72 : 0.50) : Color.blue.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color.white.opacity(0.9) : Color.blue.opacity(seg.isAccepted ? 0.85 : 0.55),
                                    style: StrokeStyle(lineWidth: isSelected ? 1.4 : 1.0, dash: seg.isAccepted ? [] : [4, 3])
                                )
                        )

                    if segW >= 34 {
                        HStack(spacing: 3) {
                            Image(systemName: seg.isAccepted ? "plus.magnifyingglass" : "sparkles")
                                .font(.system(size: 8.5, weight: .bold))
                            Text(String(format: "%.1fx", seg.zoomScale))
                                .font(.system(size: 9, weight: .bold).monospacedDigit())
                        }
                        .foregroundStyle(seg.isAccepted ? .white : Color.uishotInk)
                        .lineLimit(1)
                    }
                }
                .frame(width: segW, height: z1Height - 4)
                .offset(x: xStart, y: 2)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    onToggleAcceptAutoZoom(seg.id)
                }
                .onTapGesture {
                    onSelectAutoZoom(seg.id)
                }
                .contextMenu {
                    Button(seg.isAccepted ? "Desativar zoom" : "Aceitar sugestão") {
                        onToggleAcceptAutoZoom(seg.id)
                    }
                    Button("Editar nível e foco…") {
                        onEditAutoZoom(seg.id)
                    }
                    Divider()
                    Button("Remover", role: .destructive) {
                        onDeleteAutoZoom(seg.id)
                    }
                }
                .help(seg.isAccepted
                      ? "Zoom ativo \(String(format: "%.1fx", seg.zoomScale)) (clique duplo para desativar)"
                      : "Sugestão de zoom (clique duplo para aceitar)")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private func webcamTrackLayer(width: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(hasWebcam ? Color.purple.opacity(0.18) : Color.white.opacity(0.03))

            if hasWebcam {
                if !webcamThumbs.isEmpty {
                    HStack(spacing: 0) {
                        let tileW = width / CGFloat(webcamThumbs.count)
                        ForEach(Array(webcamThumbs.enumerated()), id: \.offset) { _, img in
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: tileW, height: v2Height)
                                .clipped()
                        }
                    }
                    .opacity(isWebcamVisible ? 1.0 : 0.25)
                }

                if !isWebcamVisible {
                    Text("Oculta")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule(style: .continuous).fill(Color.black.opacity(0.65)))
                }
            } else {
                Text("Sem webcam")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.uishotInkMuted)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(hasWebcam ? Color.purple.opacity(isWebcamVisible ? 0.45 : 0.20) : Color.uishotSubtleFill, lineWidth: 0.75)
        )
    }

    private func audioTrackLayer(width: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(hasAudio ? Color.green.opacity(0.16) : Color.white.opacity(0.03))

            if hasAudio {
                Canvas { ctx, size in
                    let bars = waveformPeaks.isEmpty ? Array(repeating: Float(0.22), count: 80) : waveformPeaks
                    let step = size.width / CGFloat(max(1, bars.count))
                    let barW = max(1.2, step * 0.62)
                    let midY = size.height / 2
                    let maxBarH = size.height * 0.78
                    for (idx, peak) in bars.enumerated() {
                        let x = CGFloat(idx) * step
                        let h = max(2.0, CGFloat(peak) * maxBarH)
                        let rect = CGRect(x: x, y: midY - h / 2, width: barW, height: h)
                        ctx.fill(
                            Path(roundedRect: rect, cornerRadius: barW / 2),
                            with: .color(Color.green.opacity(isAudioEnabled ? 0.78 : 0.25))
                        )
                    }
                }
                .opacity(isAudioEnabled ? 1.0 : 0.42)

                if !isAudioEnabled {
                    Text("Mudo")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule(style: .continuous).fill(Color.red.opacity(0.75)))
                }
            } else {
                Text("Sem áudio")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.uishotInkMuted)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(hasAudio ? Color.green.opacity(isAudioEnabled ? 0.42 : 0.18) : Color.uishotSubtleFill, lineWidth: 0.75)
        )
    }

    private func systemAudioTrackLayer(width: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.cyan.opacity(0.14))

            Canvas { ctx, size in
                let bars = systemWaveformPeaks.isEmpty ? Array(repeating: Float(0.20), count: 80) : systemWaveformPeaks
                let step = size.width / CGFloat(max(1, bars.count))
                let barW = max(1.2, step * 0.62)
                let midY = size.height / 2
                let maxBarH = size.height * 0.78
                for (idx, peak) in bars.enumerated() {
                    let x = CGFloat(idx) * step
                    let h = max(2.0, CGFloat(peak) * maxBarH)
                    let rect = CGRect(x: x, y: midY - h / 2, width: barW, height: h)
                    ctx.fill(
                        Path(roundedRect: rect, cornerRadius: barW / 2),
                        with: .color(Color.cyan.opacity(isSystemAudioEnabled ? 0.78 : 0.25))
                    )
                }
            }
            .opacity(isSystemAudioEnabled ? 1.0 : 0.42)

            if !isSystemAudioEnabled {
                Text("Mudo")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule(style: .continuous).fill(Color.red.opacity(0.75)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.cyan.opacity(isSystemAudioEnabled ? 0.42 : 0.18), lineWidth: 0.75)
        )
    }

    private func segmentsOverlayLayer(width: CGFloat, height: CGFloat) -> some View {
        let safeDur = max(0.3, duration)
        let innerH = max(2, height - verticalPad * 2)

        return ZStack(alignment: .topLeading) {
            ForEach(Array(segments.enumerated()), id: \.element.id) { idx, seg in
                let xStart = CGFloat(min(1, max(0, seg.start / safeDur))) * width
                let xEnd = CGFloat(min(1, max(0, seg.end / safeDur))) * width
                let segW = max(2, xEnd - xStart)
                let isSelected = seg.id == selectedSegmentId

                ZStack {
                    if seg.isRemoved {
                        Rectangle()
                            .fill(Color.black.opacity(0.68))

                        Canvas { ctx, size in
                            let step: CGFloat = 12
                            var x: CGFloat = -size.height
                            while x < size.width + size.height {
                                var p = Path()
                                p.move(to: CGPoint(x: x, y: size.height))
                                p.addLine(to: CGPoint(x: x + size.height, y: 0))
                                ctx.stroke(p, with: .color(.white.opacity(0.08)), lineWidth: 1)
                                x += step
                            }
                        }

                        if segW >= 54 {
                            Text("Cortado")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color.uishotInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule(style: .continuous).fill(Color.red.opacity(0.65)))
                        }
                    }

                    if isSelected {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(seg.isRemoved ? Color.red.opacity(0.85) : Color.white.opacity(0.75), lineWidth: 1.5)
                    }

                    if !seg.isRemoved && seg.hasVisualEdits && segW >= 34 {
                        VStack {
                            HStack(spacing: 3) {
                                if seg.crop.isCropped {
                                    Image(systemName: "crop")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(3)
                                        .background(Circle().fill(Color.uishotBrand.opacity(0.92)))
                                }
                                if seg.zoomScale > 1.01 {
                                    Text(String(format: "%.2gx", seg.zoomScale))
                                        .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                                        .foregroundStyle(Color.uishotInk)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 2)
                                        .background(Capsule(style: .continuous).fill(Color.blue.opacity(0.88)))
                                }
                                if !seg.captionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Image(systemName: "text.bubble.fill")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(3)
                                        .background(Circle().fill(Color.green.opacity(0.88)))
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 5)
                            .padding(.top, 4)
                            Spacer(minLength: 0)
                        }
                        .allowsHitTesting(false)
                    }
                }
                .frame(width: segW, height: innerH)
                .contentShape(Rectangle())
                .offset(x: xStart, y: verticalPad)
                .onTapGesture(count: 2) {
                    onToggleSegmentRemoved(seg.id)
                }
                .onTapGesture {
                    selectedSegmentId = seg.id
                    onSelectSegment(seg.id)
                }
                .help(seg.isRemoved ? "Clique duplo ou ⌫ para restaurar este trecho" : "Trecho \(idx + 1) (clique duplo ou ⌫ para remover)")

                // Linha divisória nítida entre trechos
                if idx > 0 {
                    Rectangle()
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 2, height: innerH)
                        .offset(x: xStart - 1, y: verticalPad)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private func trimOverlayLayer(width: CGFloat, height: CGFloat) -> some View {
        let startX = CGFloat(min(1, max(0, trimStart / max(0.3, duration)))) * width
        let endX = CGFloat(min(1, max(0, trimEnd / max(0.3, duration)))) * width
        let selW = max(2, endX - startX)

        return ZStack(alignment: .topLeading) {
            if startX > 0 {
                Rectangle()
                    .fill(Color.black.opacity(0.58))
                    .frame(width: startX, height: height)
                    .allowsHitTesting(false)
            }

            if endX < width {
                Rectangle()
                    .fill(Color.black.opacity(0.58))
                    .frame(width: max(0, width - endX), height: height)
                    .offset(x: endX)
                    .allowsHitTesting(false)
            }

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color.uishotBrand, lineWidth: 2)
                .frame(width: selW, height: max(2, height - verticalPad * 2))
                .offset(x: startX, y: verticalPad)
                .allowsHitTesting(false)
        }
    }

    private func trimHandlesOverlay(width: CGFloat) -> some View {
        let startX = CGFloat(min(1, max(0, trimStart / max(0.3, duration)))) * width
        let endX = CGFloat(min(1, max(0, trimEnd / max(0.3, duration)))) * width
        let handleH = tracksAreaHeight - verticalPad * 2

        return ZStack(alignment: .topLeading) {
            // Alça esquerda (Entrada)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.uishotBrand)
                .frame(width: 10, height: handleH)
                .overlay(
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 2, height: 22)
                )
                .frame(width: 16, height: handleH)
                .contentShape(Rectangle())
                .position(x: max(8, min(width - 8, startX + 3)), y: rulerHeight + 0.75 + verticalPad + handleH / 2)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if !isDraggingIn {
                                isDraggingIn = true
                                onScrubStart()
                            }
                            let frac = min(1.0, max(0.0, Double(gesture.location.x / max(1, width))))
                            let t = min(frac * duration, trimEnd - 0.3)
                            trimStart = max(0, t)
                            playhead = trimStart
                        }
                        .onEnded { _ in
                            isDraggingIn = false
                            onScrubEnd(trimStart)
                        }
                )
                .help("Arraste para ajustar o início do corte")

            // Alça direita (Saída)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.uishotBrand)
                .frame(width: 10, height: handleH)
                .overlay(
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 2, height: 22)
                )
                .frame(width: 16, height: handleH)
                .contentShape(Rectangle())
                .position(x: max(8, min(width - 8, endX - 3)), y: rulerHeight + 0.75 + verticalPad + handleH / 2)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if !isDraggingOut {
                                isDraggingOut = true
                                onScrubStart()
                            }
                            let frac = min(1.0, max(0.0, Double(gesture.location.x / max(1, width))))
                            let t = max(frac * duration, trimStart + 0.3)
                            trimEnd = min(duration, t)
                            playhead = trimEnd
                        }
                        .onEnded { _ in
                            isDraggingOut = false
                            onScrubEnd(trimEnd)
                        }
                )
                .help("Arraste para ajustar o fim do corte")
        }
        .frame(width: width, height: totalHeight, alignment: .topLeading)
    }

    private func playheadLine(width: CGFloat) -> some View {
        let x = CGFloat(min(1, max(0, playhead / max(0.3, duration)))) * width
        return VStack(spacing: 0) {
            PlayheadCapShape()
                .fill(Color(red: 1.0, green: 0.27, blue: 0.23))
                .frame(width: 12, height: 10)
            Rectangle()
                .fill(Color(red: 1.0, green: 0.27, blue: 0.23))
                .frame(width: 2, height: totalHeight - 10)
        }
        .position(x: max(1, min(width - 1, x)), y: totalHeight / 2)
        .allowsHitTesting(false)
    }
}

private struct TimelineWheelScrollHelper: NSViewRepresentable {
    func makeNSView(context: Context) -> TimelineWheelScrollNSView {
        TimelineWheelScrollNSView()
    }

    func updateNSView(_ nsView: TimelineWheelScrollNSView, context: Context) {}
}

private final class TimelineWheelScrollNSView: NSView {
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self,
                      let scrollView = self.enclosingScrollView,
                      let docView = scrollView.documentView else {
                    return event
                }
                guard event.window == self.window else { return event }
                let localPt = scrollView.convert(event.locationInWindow, from: nil)
                guard scrollView.bounds.contains(localPt) else { return event }

                let maxX = max(0, docView.bounds.width - scrollView.contentView.bounds.width)
                guard maxX > 1 else { return event }

                // Converte scroll vertical do mouse em rolagem horizontal da timeline.
                if abs(event.scrollingDeltaY) > 0.01 && abs(event.scrollingDeltaX) < 0.01 {
                    let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1.0 : 12.0
                    let current = scrollView.contentView.bounds.origin
                    let nextX = min(maxX, max(0, current.x - event.scrollingDeltaY * multiplier))
                    if abs(nextX - current.x) > 0.1 {
                        scrollView.contentView.scroll(to: NSPoint(x: nextX, y: current.y))
                        scrollView.reflectScrolledClipView(scrollView.contentView)
                        return nil
                    }
                }
                return event
            }
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

private struct PlayheadCapShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.height * 0.55))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.height * 0.55))
        p.closeSubpath()
        return p
    }
}

private struct TimelineKeyboardMonitor: NSViewRepresentable {
    let onKeyDown: (NSEvent) -> Bool

    func makeNSView(context: Context) -> TimelineKeyboardMonitorNSView {
        let view = TimelineKeyboardMonitorNSView()
        view.onKeyDown = onKeyDown
        return view
    }

    func updateNSView(_ nsView: TimelineKeyboardMonitorNSView, context: Context) {
        nsView.onKeyDown = onKeyDown
    }
}

private final class TimelineKeyboardMonitorNSView: NSView {
    var onKeyDown: ((NSEvent) -> Bool)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && monitor == nil {
            installMonitor()
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            removeMonitor()
        }
    }

    deinit {
        removeMonitor()
    }

    private func installMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let win = self.window else { return event }
            guard event.window == win, win.attachedSheet == nil else { return event }
            if let responder = win.firstResponder, (responder is NSTextView || responder is NSTextField) {
                return event
            }
            if self.onKeyDown?(event) == true {
                return nil
            }
            return event
        }
    }

    private func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

private struct FlowGifCanvasView: NSViewRepresentable {
    let session: RecordedFlowSession
    let pointerConfig: PointerConfig
    let webcamConfig: WebcamConfig
    let subtitles: [TranscriptSegment]
    let showSubtitles: Bool
    var timelineSegments: [TimelineSegment] = []
    var autoZoomSegments: [AutoZoomSegment] = []
    var suppressCropPreview: Bool = false
    let timestamp: TimeInterval

    func makeNSView(context: Context) -> FlowGifCanvasNSView {
        FlowGifCanvasNSView()
    }

    func updateNSView(_ nsView: FlowGifCanvasNSView, context: Context) {
        nsView.update(
            session: session,
            pointerConfig: pointerConfig,
            webcamConfig: webcamConfig,
            subtitles: subtitles,
            showSubtitles: showSubtitles,
            timelineSegments: timelineSegments,
            autoZoomSegments: autoZoomSegments,
            suppressCropPreview: suppressCropPreview,
            timestamp: timestamp
        )
    }
}

private final class FlowGifCanvasNSView: NSView {
    private var session: RecordedFlowSession?
    private var pointerConfig = PointerConfig()
    private var webcamConfig = WebcamConfig()
    private var subtitles: [TranscriptSegment] = []
    private var showSubtitles: Bool = false
    private var timelineSegments: [TimelineSegment] = []
    private var autoZoomSegments: [AutoZoomSegment] = []
    private var suppressCropPreview: Bool = false
    private var timestamp: TimeInterval = 0
    private var cachedFrameTimestamp: TimeInterval = -1
    private var cachedImage: CGImage?
    private var cachedCamTimestamp: TimeInterval = -1
    private var cachedCamWasCutout: Bool = false
    private var cachedCamImage: CGImage?
    private var cutoutCache: [TimeInterval: CGImage] = [:]
    private var cachedCursorTrack: SmoothedCursorTrack?
    private var cachedCursorTrackKey: String = ""

    func update(
        session: RecordedFlowSession,
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig,
        subtitles: [TranscriptSegment],
        showSubtitles: Bool,
        timelineSegments: [TimelineSegment],
        autoZoomSegments: [AutoZoomSegment],
        suppressCropPreview: Bool,
        timestamp: TimeInterval
    ) {
        if self.session?.id != session.id || self.session?.startedAt != session.startedAt {
            cachedFrameTimestamp = -1
            cachedImage = nil
            cachedCamTimestamp = -1
            cachedCamWasCutout = false
            cachedCamImage = nil
            cutoutCache.removeAll()
            cachedCursorTrack = nil
            cachedCursorTrackKey = ""
        }
        self.session = session
        self.pointerConfig = pointerConfig
        self.webcamConfig = webcamConfig
        self.subtitles = subtitles
        self.showSubtitles = showSubtitles
        self.timelineSegments = timelineSegments
        self.autoZoomSegments = autoZoomSegments
        self.suppressCropPreview = suppressCropPreview
        self.timestamp = timestamp
        let trackKey = "\(session.id.uuidString)-\(session.cursorSamples.count)-\(pointerConfig.cursorSmoothing.rawValue)"
        if cachedCursorTrackKey != trackKey {
            cachedCursorTrack = CursorSmoother.buildTrack(
                samples: session.cursorSamples,
                strength: pointerConfig.cursorSmoothing
            )
            cachedCursorTrackKey = trackKey
        }
        if let frame = session.pageFrame(at: timestamp), frame.timestamp != cachedFrameTimestamp {
            cachedImage = FlowExporter.decodeCGImage(from: frame.jpegData)
            cachedFrameTimestamp = frame.timestamp
        }
        let isCutout = (webcamConfig.shape == .cutout)
        if webcamConfig.isVisible, let camFrame = session.cameraFrame(at: timestamp) {
            if camFrame.timestamp != cachedCamTimestamp || cachedCamWasCutout != isCutout {
                if isCutout, let cached = cutoutCache[camFrame.timestamp] {
                    cachedCamImage = cached
                } else if let decoded = FlowExporter.decodeCGImage(from: camFrame.jpegData) {
                    if isCutout && !WebcamPersonSegmenter.hasAlphaChannel(decoded) {
                        let segmented = WebcamPersonSegmenter.removeBackground(from: decoded) ?? decoded
                        if cutoutCache.count >= 240 {
                            cutoutCache.removeAll(keepingCapacity: true)
                        }
                        cutoutCache[camFrame.timestamp] = segmented
                        cachedCamImage = segmented
                    } else {
                        cachedCamImage = decoded
                    }
                } else {
                    cachedCamImage = nil
                }
                cachedCamTimestamp = camFrame.timestamp
                cachedCamWasCutout = isCutout
            }
        } else {
            cachedCamImage = nil
            cachedCamTimestamp = -1
            cachedCamWasCutout = false
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext,
              let session,
              let img = cachedImage else { return }

        let safeBounds = bounds.insetBy(dx: 14, dy: 14)
        let cssW = max(1, session.cssSize.width)
        let cssH = max(1, session.cssSize.height)
        let scale = min(safeBounds.width / cssW, safeBounds.height / cssH)
        let w = cssW * scale
        let h = cssH * scale
        let drawRect = CGRect(
            x: safeBounds.midX - w / 2,
            y: safeBounds.midY - h / 2,
            width: w,
            height: h
        )

        let clip = CGPath(roundedRect: drawRect, cornerWidth: 14, cornerHeight: 14, transform: nil)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -10),
            blur: 26,
            color: NSColor.black.withAlphaComponent(0.46).cgColor
        )
        ctx.addPath(clip)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(clip)
        ctx.clip()
        ctx.interpolationQuality = .high
        let activeSeg = FlowTimelineMapper.segment(at: timestamp, in: timelineSegments)
        let renderRect = SegmentFrameRenderer.drawBaseAndPointer(
            in: ctx,
            outputRect: drawRect,
            baseImage: img,
            session: session,
            timestamp: timestamp,
            pointerConfig: pointerConfig,
            segment: activeSeg,
            autoZoomSegments: autoZoomSegments,
            smoothedCursorTrack: cachedCursorTrack,
            ignoreCropAndZoom: suppressCropPreview
        )

        if webcamConfig.isVisible, let camImg = cachedCamImage {
            WebcamOverlayRenderer.draw(
                in: ctx,
                rect: renderRect,
                image: camImg,
                config: webcamConfig,
                borderHex: pointerConfig.hexColor
            )
        }

        SubtitleOverlayRenderer.drawCaptions(
            in: ctx,
            rect: renderRect,
            segment: activeSeg,
            subtitles: subtitles,
            includeSubtitles: showSubtitles,
            timestamp: timestamp
        )
        ctx.restoreGState()

        ctx.addPath(clip)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()
    }
}

// MARK: - Componentes Liquid Glass da Ilha de Edição

struct FlowAmbientBackdrop: View {
    let jpegData: Data?
    let accentHex: String?
    var imageURL: URL? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var ambientImage: NSImage?

    private var isDark: Bool {
        colorScheme == .dark
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if isDark {
                    Color(red: 16.0 / 255.0, green: 18.0 / 255.0, blue: 22.0 / 255.0)
                } else {
                    Color(white: 0.965)
                }

                if let ambientImage {
                    Image(nsImage: ambientImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 76)
                        .saturation(isDark ? 1.3 : 1.1)
                        .opacity(isDark ? 0.65 : 0.22)
                        .transition(.opacity)
                } else {
                    RadialGradient(
                        colors: [
                            PointerColorUtils.swiftUIColor(from: accentHex ?? "#FF6543").opacity(isDark ? 0.22 : 0.14),
                            Color.clear
                        ],
                        center: .topLeading,
                        startRadius: 40,
                        endRadius: 680
                    )
                }

                if isDark {
                    LinearGradient(
                        colors: [
                            Color.black.opacity(0.48),
                            Color.black.opacity(0.64),
                            Color.black.opacity(0.76)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                } else {
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.74),
                            Color.white.opacity(0.80),
                            Color.white.opacity(0.86)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .animation(.easeOut(duration: 0.35), value: ambientImage != nil)
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .allowsHitTesting(false)
        .task(id: "\(jpegData?.count ?? 0)-\(imageURL?.path ?? "")") {
            let dataSnapshot = jpegData
            let urlSnapshot = imageURL
            guard dataSnapshot != nil || urlSnapshot != nil else {
                ambientImage = nil
                return
            }
            let decoded = await Task.detached(priority: .utility) {
                if let data = dataSnapshot {
                    return Self.makeDownscaledImage(from: data, maxPixelSize: 160)
                }
                if let url = urlSnapshot {
                    return Self.makeDownscaledImage(from: url, maxPixelSize: 160)
                }
                return nil
            }.value
            if !Task.isCancelled, let decoded {
                ambientImage = NSImage(
                    cgImage: decoded,
                    size: NSSize(width: decoded.width, height: decoded.height)
                )
            }
        }
    }

    private nonisolated static func makeDownscaledImage(from url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
    }

    private nonisolated static func makeDownscaledImage(from data: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
    }
}

struct FlowGlassCapsuleModifier: ViewModifier {
    var isInteractive: Bool = false

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if isInteractive {
                content
                    .glassEffect(.regular.interactive(), in: .capsule)
            } else {
                content
                    .glassEffect(.regular, in: .capsule)
            }
        } else {
            content
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.uishotSubtleFill)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
                )
        }
    }
}

struct FlowGlassCircleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            content
                .background(
                    Circle()
                        .fill(Color.uishotSubtleFill)
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
                )
        }
    }
}

struct FlowIslandTabControl: View {
    @Binding var selection: FlowReviewTab
    @Namespace private var tabNamespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(FlowReviewTab.allCases) { tab in
                let isSelected = selection == tab
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                        selection = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .white : Color.uishotInkSecondary)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(Color.uishotBrand)
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                                    )
                                    .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "flowIslandTab", in: tabNamespace)
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(height: 36)
        .modifier(FlowGlassCapsuleModifier())
    }
}

private struct FlowDockCapsuleButton: View {
    let title: String
    let systemImage: String?
    let isProminent: Bool
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12, weight: isProminent ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isProminent ? Color.white.opacity(isDisabled ? 0.65 : 1.0) : Color.uishotInk.opacity(isDisabled ? 0.45 : 1.0))
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        isProminent
                            ? Color.uishotBrand.opacity(isDisabled ? 0.45 : (isHovered ? 0.90 : 1.0))
                            : (isHovered && !isDisabled ? Color.uishotCardHoverFill : Color.uishotSubtleFill)
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        isProminent ? Color.white.opacity(0.24) : Color.uishotBorder,
                        lineWidth: 0.75
                    )
            )
            .shadow(
                color: isProminent && !isDisabled ? .black.opacity(0.22) : .clear,
                radius: 4,
                y: 1
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

private struct FlowGlassTogglePill: View {
    let title: String
    let systemImage: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.14)) {
                isOn.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: isOn ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isOn ? Color.uishotAccent : Color.uishotInkSecondary)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(
                Capsule(style: .continuous)
                    .fill(isOn ? Color.uishotBrand.opacity(0.18) : Color.uishotSubtleFill)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        isOn ? Color.uishotBrand.opacity(0.55) : Color.uishotBorder,
                        lineWidth: 0.75
                    )
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct FlowScrubBar: View {
    @Binding var value: TimeInterval
    let range: ClosedRange<TimeInterval>
    let onEditingChanged: (Bool) -> Void

    @State private var isHovered = false
    @State private var isDragging = false

    private var span: TimeInterval {
        max(0.25, range.upperBound - range.lowerBound)
    }

    private var elapsed: TimeInterval {
        min(span, max(0, value - range.lowerBound))
    }

    private var fraction: Double {
        min(1.0, max(0.0, elapsed / span))
    }

    private var remaining: TimeInterval {
        max(0, range.upperBound - value)
    }

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { geo in
                let trackHeight: CGFloat = (isHovered || isDragging) ? 6 : 4
                let width = max(1, geo.size.width)
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.uishotBorderStrong)
                        .frame(height: trackHeight)

                    Capsule(style: .continuous)
                        .fill(Color.uishotInk)
                        .frame(width: max(trackHeight, width * CGFloat(fraction)), height: trackHeight)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if !isDragging {
                                isDragging = true
                                onEditingChanged(true)
                            }
                            let pct = min(1.0, max(0.0, Double(gesture.location.x / width)))
                            value = range.lowerBound + pct * span
                        }
                        .onEnded { gesture in
                            let pct = min(1.0, max(0.0, Double(gesture.location.x / width)))
                            value = range.lowerBound + pct * span
                            isDragging = false
                            onEditingChanged(false)
                        }
                )
            }
            .frame(height: 18)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    isHovered = hovering
                }
            }

            HStack {
                Text(FlowExporter.formatDuration(elapsed))
                Spacer()
                Text("-\(FlowExporter.formatDuration(remaining))")
            }
            .font(.system(size: 10.5).monospacedDigit())
            .foregroundStyle(Color.uishotInkSecondary)
        }
    }
}

private struct PreviewFrameThumb: View {
    let jpegData: Data?
    let imageURL: URL?

    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color.black.opacity(0.42)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "film")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.uishotInkMuted)
            }
        }
        .clipped()
        .onAppear(perform: loadImage)
        .onChange(of: imageURL) { _, _ in loadImage() }
        .onChange(of: jpegData?.count) { _, _ in loadImage() }
    }

    private func loadImage() {
        if let imageURL, FileManager.default.fileExists(atPath: imageURL.path),
           let loaded = NSImage(contentsOf: imageURL) {
            image = loaded
            return
        }
        if let jpegData,
           let src = CGImageSourceCreateWithData(jpegData as CFData, nil),
           let cg = CGImageSourceCreateThumbnailAtIndex(
               src,
               0,
               [
                   kCGImageSourceCreateThumbnailFromImageAlways: true,
                   kCGImageSourceThumbnailMaxPixelSize: 160,
                   kCGImageSourceShouldCacheImmediately: true
               ] as CFDictionary
           ) {
            image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            return
        }
        image = nil
    }
}

private struct SavedExportVideoPlayerView: NSViewRepresentable {
    let url: URL

    final class Coordinator {
        var currentURL: URL?
        var loopObserver: NSObjectProtocol?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.videoGravity = .resizeAspect
        configure(view: view, coordinator: context.coordinator, with: url)
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if context.coordinator.currentURL != url {
            configure(view: nsView, coordinator: context.coordinator, with: url)
        }
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Coordinator) {
        if let observer = coordinator.loopObserver {
            NotificationCenter.default.removeObserver(observer)
            coordinator.loopObserver = nil
        }
        nsView.player?.pause()
        nsView.player = nil
        coordinator.currentURL = nil
    }

    private func configure(view: AVPlayerView, coordinator: Coordinator, with url: URL) {
        if let observer = coordinator.loopObserver {
            NotificationCenter.default.removeObserver(observer)
            coordinator.loopObserver = nil
        }
        view.player?.pause()

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        view.player = player
        coordinator.currentURL = url

        coordinator.loopObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak player] _ in
            player?.seek(to: .zero)
            player?.play()
        }
        player.play()
    }
}

private struct SavedExportGifPlayerView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.animates = true
        view.imageScaling = .scaleProportionallyUpOrDown
        view.imageAlignment = .alignCenter
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.image = NSImage(contentsOf: url)
        return view
    }

    func updateNSView(_ nsView: NSImageView, context: Context) {
        nsView.image = NSImage(contentsOf: url)
        nsView.animates = true
    }
}
