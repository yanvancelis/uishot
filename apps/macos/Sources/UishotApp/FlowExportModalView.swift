import AppKit
import SwiftUI

enum FlowExportFormat: String, CaseIterable, Identifiable, Sendable {
    case mp4
    case gif
    case zip

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mp4: return "Vídeo MP4"
        case .gif: return "GIF"
        case .zip: return "Pacote .ZIP"
        }
    }

    var fileExtension: String {
        switch self {
        case .mp4: return "mp4"
        case .gif: return "gif"
        case .zip: return "zip"
        }
    }

    var iconName: String {
        switch self {
        case .mp4: return "film"
        case .gif: return "photo.on.rectangle"
        case .zip: return "archivebox"
        }
    }
}

private struct ExportResolutionOption: Identifiable, Hashable {
    let id: String
    let label: String
    let maxWidth: Int?

    static let all: [ExportResolutionOption] = [
        ExportResolutionOption(id: "auto", label: "Auto", maxWidth: nil),
        ExportResolutionOption(id: "720", label: "720p", maxWidth: 1280),
        ExportResolutionOption(id: "1080", label: "1080p", maxWidth: 1920),
        ExportResolutionOption(id: "1440", label: "2K", maxWidth: 2560),
        ExportResolutionOption(id: "2160", label: "4K", maxWidth: 3840),
    ]
}

private struct ExportFpsOption: Identifiable, Hashable {
    let id: String
    let label: String
    let fps: Int?

    static let all: [ExportFpsOption] = [
        ExportFpsOption(id: "auto", label: "Auto", fps: nil),
        ExportResolutionFpsHelper.make(12),
        ExportResolutionFpsHelper.make(15),
        ExportResolutionFpsHelper.make(20),
        ExportResolutionFpsHelper.make(24),
        ExportResolutionFpsHelper.make(30),
    ]
}

private enum ExportResolutionFpsHelper {
    static func make(_ fps: Int) -> ExportFpsOption {
        ExportFpsOption(id: "\(fps)", label: "\(fps)", fps: fps)
    }
}

struct FlowExportTabView: View {
    @Bindable var header: FlowEditorHeaderState
    let session: RecordedFlowSession
    let pointerConfig: PointerConfig
    let webcamConfig: WebcamConfig
    let subtitles: [TranscriptSegment]
    let nonRemovedSegments: [TimelineSegment]
    let keptSegments: [ClosedRange<TimeInterval>]
    var timelineSegments: [TimelineSegment] = []
    var autoZoomSegments: [AutoZoomSegment] = []
    let trimRange: ClosedRange<TimeInterval>
    let removedSegmentsCount: Int
    let playbackSpeed: Double
    let isPointerVisible: Bool
    let exportedFileURL: URL?

    @Binding var targetSegmentId: UUID?
    @Binding var exportPreset: FlowExportPreset
    @Binding var includeAudio: Bool
    @Binding var includeSystemAudio: Bool
    @Binding var includeSubtitles: Bool
    @Binding var webcamVisible: Bool

    let onTogglePointer: () -> Void
    let onShare: () -> Void
    let onCopyMedia: (FlowExportFormat, FlowExportOptions, ClosedRange<TimeInterval>, [ClosedRange<TimeInterval>]) -> Void
    let onSaveToSession: (ExportedMediaKind, String, FlowExportOptions, ClosedRange<TimeInterval>, [ClosedRange<TimeInterval>]) -> Void
    let onExportToFolder: (FlowExportFormat, String, FlowExportOptions, ClosedRange<TimeInterval>, [ClosedRange<TimeInterval>]) -> Void

    @State private var selectedFormat: FlowExportFormat = .mp4
    @State private var filenameDraft: String = ""
    @State private var previewPlayhead: TimeInterval = 0
    @State private var previewIsPlaying: Bool = true
    @State private var exportOptions = FlowExportOptions()
    @State private var showFineTuning: Bool = false
    @Namespace private var formatNamespace

    private var hasAudio: Bool { session.audioURL != nil }
    private var hasSystemAudio: Bool { session.systemAudioURL != nil }
    private var hasWebcam: Bool { !session.cameraFrames.isEmpty }
    private var hasSubtitles: Bool { !subtitles.isEmpty }

    private var selectedSegment: TimelineSegment? {
        guard let targetSegmentId else { return nil }
        return nonRemovedSegments.first(where: { $0.id == targetSegmentId })
    }

    private var selectedSegmentNumber: Int? {
        guard let targetSegmentId,
              let idx = nonRemovedSegments.firstIndex(where: { $0.id == targetSegmentId }) else { return nil }
        return idx + 1
    }

    private var effectiveTrimRange: ClosedRange<TimeInterval> {
        if let seg = selectedSegment {
            let s = max(0, seg.start)
            let e = max(s + 0.25, seg.end)
            return s...e
        }
        return trimRange
    }

    private var effectiveKeptSegments: [ClosedRange<TimeInterval>] {
        if let seg = selectedSegment {
            return [max(0, seg.start)...max(seg.start + 0.25, seg.end)]
        }
        return keptSegments
    }

    private var effectiveRemovedCount: Int {
        selectedSegment != nil ? 0 : removedSegmentsCount
    }

    private var editedDuration: TimeInterval {
        FlowTimelineMapper.totalOutputDuration(segments: effectiveKeptSegments, speed: playbackSpeed)
    }

    private var isBusy: Bool {
        header.isExportingMedia || header.isExportingBundle || header.isCopyingMedia || header.isPreparingShare
    }

    private var busyProgressValue: Double {
        if header.isExportingBundle { return header.bundleProgress }
        if header.isExportingMedia { return header.exportProgress }
        if header.isCopyingMedia { return header.copyMediaProgress }
        return header.shareProgress
    }

    private var busyLabel: String {
        if header.isExportingBundle {
            let pct = Int((header.bundleProgress * 100).rounded())
            return header.bundleStatusLabel.isEmpty ? "Exportando ZIP \(pct)%" : "\(header.bundleStatusLabel) \(pct)%"
        }
        if header.isExportingMedia {
            let pct = Int((header.exportProgress * 100).rounded())
            return header.exportStatusLabel.isEmpty ? "Exportando \(pct)%" : "\(header.exportStatusLabel) \(pct)%"
        }
        if header.isCopyingMedia {
            return "Copiando \(Int((header.copyMediaProgress * 100).rounded()))%"
        }
        return header.shareProgress > 0 ? "Preparando \(Int((header.shareProgress * 100).rounded()))%" : "Preparando…"
    }

    private var effectiveMaxWidth: Int {
        if let custom = exportOptions.customMaxWidth {
            return selectedFormat == .gif ? min(custom, 1440) : custom
        }
        return selectedFormat == .gif ? exportPreset.gifMaxWidth : exportPreset.mp4MaxWidth
    }

    private var resolvedDimensions: (width: Int, height: Int) {
        let srcW = max(2, session.cssSize.width)
        let srcH = max(2, session.cssSize.height)
        let targetW = min(effectiveMaxWidth, max(320, Int(srcW.rounded())))
        let evenW = targetW - (targetW % 2)
        let aspect = srcH / srcW
        let rawH = max(240, Int((CGFloat(evenW) * aspect).rounded()))
        let evenH = rawH - (rawH % 2)
        return (max(2, evenW), max(2, evenH))
    }

    private var resolvedFps: Int {
        if let custom = exportOptions.customFps {
            return selectedFormat == .gif ? min(custom, 24) : custom
        }
        return selectedFormat == .gif ? exportPreset.gifFps : exportPreset.mp4Fps
    }

    private var estimatedSizeText: String {
        switch selectedFormat {
        case .mp4:
            let baseBitrate = Double(exportPreset.mp4Bitrate) * exportOptions.codec.bitrateFactor
            let videoBytes = baseBitrate * editedDuration / 8.0
            let audioBytes = (includeAudio && hasAudio) ? (128_000.0 * editedDuration / 8.0) : 0
            return formatApproxBytes(videoBytes + audioBytes)
        case .gif:
            let dims = resolvedDimensions
            let frameCount = min(450, max(2, Int((editedDuration * Double(resolvedFps)).rounded(.up))))
            let approxBytesPerFrame = Double(dims.width * dims.height) * 0.14
            return formatApproxBytes(Double(frameCount) * approxBytesPerFrame)
        case .zip:
            return "Projeto completo"
        }
    }

    private func formatApproxBytes(_ bytes: Double) -> String {
        let mb = bytes / (1024.0 * 1024.0)
        if mb >= 1.0 {
            return String(format: "~%.1f MB", mb)
        }
        return String(format: "~%.0f KB", max(1, bytes / 1024.0))
    }

    private var speedLabel: String {
        if abs(playbackSpeed - 1.0) < 0.01 { return "1x" }
        if abs(playbackSpeed - 2.0) < 0.01 { return "2x" }
        if abs(playbackSpeed - 0.5) < 0.01 { return "0.5x" }
        return String(format: "%.2gx", playbackSpeed)
    }

    private var effectiveFilename: String {
        FlowProjectStore.sanitizeFilename(filenameDraft, fallback: "uishot-fluxo")
    }

    private var previewWebcamConfig: WebcamConfig {
        var cfg = webcamConfig
        cfg.isVisible = webcamVisible
        return cfg
    }

    private var previewPointerConfig: PointerConfig {
        var cfg = pointerConfig
        if !isPointerVisible {
            cfg.style = .hidden
        }
        return cfg
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                previewColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                detailsCard
                    .frame(width: 396)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footerBar
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            syncFilenameDraft()
            previewPlayhead = effectiveKeptSegments.first?.lowerBound ?? 0
            previewIsPlaying = true
            exportOptions.optimizeForWeb = exportPreset.defaultOptimizeForWeb
        }
        .onChange(of: targetSegmentId) { _, _ in
            previewPlayhead = effectiveTrimRange.lowerBound
            previewIsPlaying = true
            syncFilenameDraft()
        }
        .onDisappear {
            previewIsPlaying = false
        }
    }

    private func syncFilenameDraft() {
        let base = FlowProjectStore.sanitizeFilename(header.sessionNameDraft, fallback: "uishot-fluxo")
        if let num = selectedSegmentNumber {
            filenameDraft = "\(base)-trecho-\(num)"
        } else {
            filenameDraft = base
        }
    }

    // MARK: - Coluna Esquerda: Preview ao Vivo

    private var previewColumn: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.uishotMediaWell)

                FlowGifPlayerView(
                    session: session,
                    pointerConfig: previewPointerConfig,
                    webcamConfig: previewWebcamConfig,
                    subtitles: subtitles,
                    showSubtitles: includeSubtitles && hasSubtitles && selectedFormat != .zip,
                    loopRange: effectiveTrimRange,
                    activeSegments: effectiveKeptSegments,
                    timelineSegments: timelineSegments,
                    autoZoomSegments: autoZoomSegments,
                    playbackSpeed: playbackSpeed,
                    loopPlayback: true,
                    playhead: $previewPlayhead,
                    isPlaying: $previewIsPlaying,
                    onPlayStateChange: { _ in },
                    onScrub: { _ in }
                )
                .padding(12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 10) {
                Button {
                    if !previewIsPlaying && previewPlayhead >= effectiveTrimRange.upperBound - 0.05 {
                        previewPlayhead = effectiveTrimRange.lowerBound
                    }
                    previewIsPlaying.toggle()
                } label: {
                    Image(systemName: previewIsPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.uishotSubtleFill))
                        .overlay(Circle().strokeBorder(Color.uishotBorderStrong, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .help(previewIsPlaying ? "Pausar preview" : "Reproduzir preview")

                Slider(
                    value: $previewPlayhead,
                    in: max(0, effectiveTrimRange.lowerBound)...max(effectiveTrimRange.lowerBound + 0.25, effectiveTrimRange.upperBound),
                    onEditingChanged: { editing in
                        if editing { previewIsPlaying = false }
                    }
                )
                .controlSize(.small)

                Text("\(FlowExporter.formatTimecode(previewPlayhead)) / \(FlowExporter.formatTimecode(effectiveTrimRange.upperBound))")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.uishotInkSecondary)
                    .fixedSize()
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.uishotSubtleFill))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))

            HStack(spacing: 6) {
                if selectedFormat != .zip {
                    specPill(icon: "aspectratio", text: "\(resolvedDimensions.width)×\(resolvedDimensions.height)")
                    specPill(icon: "speedometer", text: "\(resolvedFps) fps")
                    if selectedFormat == .mp4 {
                        specPill(icon: "cpu", text: exportOptions.codec.label)
                    }
                } else {
                    specPill(icon: "folder", text: "Vídeo, prints, áudio e legenda")
                }
                if let num = selectedSegmentNumber {
                    specPill(icon: "scissors", text: "Trecho \(num)")
                }
                if abs(playbackSpeed - 1.0) > 0.01 {
                    specPill(icon: "hare", text: speedLabel)
                }
                Spacer(minLength: 4)
                specPill(icon: "internaldrive", text: estimatedSizeText, accent: true)
            }
        }
        .padding(14)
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

    private func specPill(icon: String, text: String, accent: Bool = false) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
            Text(text)
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .lineLimit(1)
        }
        .foregroundStyle(accent ? Color.uishotAccent : Color.uishotInkSecondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(accent ? Color.uishotBrand.opacity(0.16) : Color.uishotSubtleFill)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(accent ? Color.uishotBrand.opacity(0.38) : Color.uishotBorder, lineWidth: 0.75)
        )
    }

    // MARK: - Coluna Direita: Configurações

    private var detailsCard: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if nonRemovedSegments.count > 1 && selectedFormat != .zip {
                    originSelectorSection
                }

                formatSelectorSection
                filenameSection
                usageProfilesSection

                if selectedFormat != .zip {
                    optimizationSection
                }

                includeSection
                summarySection
            }
            .padding(16)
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

    private var originSelectorSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("Origem")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    originPill(title: "Versão principal", subtitle: nil, isSelected: targetSegmentId == nil) {
                        targetSegmentId = nil
                    }
                    ForEach(Array(nonRemovedSegments.enumerated()), id: \.element.id) { idx, seg in
                        let isSelected = targetSegmentId == seg.id
                        originPill(
                            title: "Trecho \(idx + 1)",
                            subtitle: String(format: "%.1fs", seg.duration / max(0.25, playbackSpeed)),
                            isSelected: isSelected
                        ) {
                            targetSegmentId = seg.id
                        }
                    }
                }
            }
        }
    }

    private func originPill(title: String, subtitle: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.uishotInkMuted)
                }
            }
            .foregroundStyle(isSelected ? .white : Color.uishotInkSecondary)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? Color.uishotBrand : Color.uishotSubtleFill)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(isSelected ? Color.white.opacity(0.22) : Color.uishotBorder, lineWidth: 0.75)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var formatSelectorSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("Formato")

            HStack(spacing: 2) {
                ForEach(FlowExportFormat.allCases) { fmt in
                    let isSelected = selectedFormat == fmt
                    Button {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                            selectedFormat = fmt
                        }
                    } label: {
                        Text(fmt.label)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .white : Color.uishotInkSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background {
                                if isSelected {
                                    Capsule(style: .continuous)
                                        .fill(Color.uishotBrand)
                                        .matchedGeometryEffect(id: "exportFormatTab", in: formatNamespace)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Capsule(style: .continuous).fill(Color.uishotSubtleFill))
            .overlay(Capsule(style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
        }
    }

    private var filenameSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("Nome do arquivo")

            HStack(spacing: 0) {
                TextField("uishot-fluxo", text: $filenameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.uishotInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)

                Text(".\(selectedFormat.fileExtension)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInkSecondary)
                    .padding(.horizontal, 10)
                    .frame(maxHeight: .infinity)
                    .background(Color.uishotSubtleFill)
            }
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.uishotSubtleFill))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
        }
    }

    private var usageProfilesSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionLabel("Otimização / uso")

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)],
                spacing: 7
            ) {
                ForEach(FlowExportPreset.allCases) { preset in
                    ExportUsageProfileCard(
                        preset: preset,
                        isSelected: exportPreset == preset
                    ) {
                        withAnimation(.easeOut(duration: 0.16)) {
                            exportPreset = preset
                            exportOptions.optimizeForWeb = preset.defaultOptimizeForWeb
                            exportOptions.customMaxWidth = nil
                            exportOptions.customFps = nil
                        }
                    }
                }
            }

            Text(exportPreset.tooltip)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.uishotInkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var optimizationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel(selectedFormat == .mp4 ? "Otimização do vídeo" : "Ajustes do GIF")

            VStack(alignment: .leading, spacing: 10) {
                if selectedFormat == .mp4 {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Codec")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.uishotInkSecondary)

                        HStack(spacing: 4) {
                            ForEach(FlowVideoCodec.allCases) { codec in
                                let active = exportOptions.codec == codec
                                Button {
                                    exportOptions.codec = codec
                                } label: {
                                    Text(codec.shortLabel)
                                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                                        .foregroundStyle(active ? .white : Color.uishotInkSecondary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 26)
                                        .background(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(active ? Color.uishotBrand : Color.uishotSubtleFill)
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(codec.subtitle)
                            }
                        }
                        Text(exportOptions.codec.subtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(Color.uishotInkMuted)
                    }

                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Fast Start para Web")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.uishotInk)
                            Text("Começa a tocar antes de baixar tudo")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.uishotInkMuted)
                        }
                        Spacer()
                        Toggle("", isOn: $exportOptions.optimizeForWeb)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                }

                DisclosureGroup(isExpanded: $showFineTuning) {
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Resolução máxima")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.uishotInkSecondary)
                            HStack(spacing: 3) {
                                ForEach(ExportResolutionOption.all) { opt in
                                    let active = exportOptions.customMaxWidth == opt.maxWidth
                                    Button(opt.label) {
                                        exportOptions.customMaxWidth = opt.maxWidth
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 10, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? .white : Color.uishotInkSecondary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 22)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(active ? Color.uishotBrand : Color.uishotSubtleFill)
                                    )
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Quadros por segundo (FPS)")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.uishotInkSecondary)
                            HStack(spacing: 3) {
                                ForEach(ExportFpsOption.all) { opt in
                                    let active = exportOptions.customFps == opt.fps
                                    Button(opt.label) {
                                        exportOptions.customFps = opt.fps
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 10, weight: active ? .semibold : .medium).monospacedDigit())
                                    .foregroundStyle(active ? .white : Color.uishotInkSecondary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 22)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(active ? Color.uishotBrand : Color.uishotSubtleFill)
                                    )
                                }
                            }
                        }
                    }
                    .padding(.top, 6)
                } label: {
                    Text("Ajuste fino de resolução e FPS")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.uishotInkSecondary)
                }
                .tint(Color.uishotInkSecondary)
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.uishotCardFill))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
        }
    }

    private var includeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("Incluir no arquivo")

            VStack(spacing: 8) {
                if hasAudio && selectedFormat != .gif {
                    toggleRow("Áudio da narração", icon: "mic.fill", isOn: $includeAudio)
                }

                if hasSystemAudio && selectedFormat != .gif {
                    toggleRow("Áudio do sistema", icon: "speaker.wave.2.fill", isOn: $includeSystemAudio)
                }

                if hasSubtitles && selectedFormat != .zip {
                    toggleRow("Legendas no vídeo", icon: "captions.bubble", isOn: $includeSubtitles)
                }

                if hasWebcam {
                    toggleRow("Webcam (PiP)", icon: "video.fill", isOn: $webcamVisible)
                }

                HStack {
                    Label("Ponteiro do mouse", systemImage: "cursorarrow.motionlines")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.uishotInk)
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { isPointerVisible },
                            set: { _ in onTogglePointer() }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.uishotCardFill))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
        }
    }

    private var summarySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Origem")
                    .foregroundStyle(Color.uishotInkSecondary)
                Spacer()
                Text(selectedSegmentNumber.map { "Trecho \($0)" } ?? "Versão principal")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.uishotInk)
            }
            HStack {
                Text("Intervalo")
                    .foregroundStyle(Color.uishotInkSecondary)
                Spacer()
                Text("\(FlowExporter.formatTimecode(effectiveTrimRange.lowerBound)) → \(FlowExporter.formatTimecode(effectiveTrimRange.upperBound))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color.uishotInk)
            }
            HStack {
                Text("Trechos removidos")
                    .foregroundStyle(Color.uishotInkSecondary)
                Spacer()
                Text("\(effectiveRemovedCount)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color.uishotInk)
            }
            HStack {
                Text("Velocidade")
                    .foregroundStyle(Color.uishotInkSecondary)
                Spacer()
                Text(speedLabel)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color.uishotInk)
            }
        }
        .font(.system(size: 11))
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.uishotCardFill))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.uishotBorder, lineWidth: 0.75))
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.uishotInkSecondary)
    }

    private func toggleRow(_ title: String, icon: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Label(title, systemImage: icon)
                .font(.system(size: 12))
                .foregroundStyle(Color.uishotInk)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }

    // MARK: - Rodapé

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button {
                onShare()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Compartilhar…")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Color.uishotInk)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .modifier(FlowGlassCapsuleModifier(isInteractive: true))
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            .background(MacSharePickerAnchor(items: $header.shareItems))

            if selectedFormat != .zip {
                Button {
                    onCopyMedia(selectedFormat, exportOptions, effectiveTrimRange, effectiveKeptSegments)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(selectedFormat == .gif ? "Copiar GIF" : "Copiar MP4")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(Color.uishotInk)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .modifier(FlowGlassCapsuleModifier(isInteractive: true))
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
            }

            Spacer(minLength: 10)

            if isBusy {
                HStack(spacing: 8) {
                    if busyProgressValue > 0 {
                        ProgressView(value: busyProgressValue)
                            .frame(width: 96)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(busyLabel)
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.uishotInk)
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .modifier(FlowGlassCapsuleModifier())
            } else {
                if let url = exportedFileURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Label("Mostrar no Finder", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(Capsule(style: .continuous).fill(Color.green.opacity(0.16)))
                            .overlay(Capsule(style: .continuous).strokeBorder(Color.green.opacity(0.35), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                } else if let savedText = header.savedSessionBadgeText {
                    Button {
                        header.onOpenSavedSession?()
                    } label: {
                        Label(savedText, systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.green)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(Capsule(style: .continuous).fill(Color.green.opacity(0.16)))
                            .overlay(Capsule(style: .continuous).strokeBorder(Color.green.opacity(0.35), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                }

                if selectedFormat != .zip {
                    Button {
                        onSaveToSession(
                            selectedFormat == .gif ? .gif : .mp4,
                            effectiveFilename,
                            exportOptions,
                            effectiveTrimRange,
                            effectiveKeptSegments
                        )
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Salvar na sessão")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(Color.uishotInk)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .modifier(FlowGlassCapsuleModifier(isInteractive: true))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    onExportToFolder(
                        selectedFormat,
                        effectiveFilename,
                        exportOptions,
                        effectiveTrimRange,
                        effectiveKeptSegments
                    )
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: selectedFormat.iconName)
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(selectedFormat == .zip ? "Exportar pacote .ZIP…" : "Exportar em pasta…")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .frame(height: 36)
                    .background(Capsule(style: .continuous).fill(Color.uishotBrand))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ExportUsageProfileCard: View {
    let preset: FlowExportPreset
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: preset.iconName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : Color.uishotInkSecondary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? Color.white.opacity(0.18) : Color.uishotSubtleFill)
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text(preset.label)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : Color.uishotInk)
                        .lineLimit(1)
                    Text(preset.badgeText)
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(isSelected ? .white.opacity(0.85) : Color.uishotInkMuted)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.uishotBrand
                            : (isHovered ? Color.uishotCardHoverFill : Color.uishotCardFill)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.white.opacity(0.24) : Color.uishotBorder,
                        lineWidth: 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(preset.tooltip)
    }
}
