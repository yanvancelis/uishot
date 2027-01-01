import AppKit
import AVFoundation
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

private enum FlowReviewTab: String, CaseIterable, Identifiable {
    case steps = "Telas do fluxo"
    case gif = "Vídeo / GIF"
    case audio = "Áudio & Legenda"
    var id: String { rawValue }
}

struct FlowReviewSheet: View {
    @Bindable var vm: StudioViewModel

    @State private var selectedTab: FlowReviewTab = .steps
    @State private var stepsDraft: [RecordedFlowStep] = []
    @State private var selectedStepId: UUID?
    @State private var includePointerInPrints: Bool = false
    @State private var isPlayingSteps: Bool = false
    @State private var stepsPlayTask: Task<Void, Never>?

    @State private var exportPreset: FlowExportPreset = .retina
    @State private var exportedFileSizeText: String = ""
    @State private var isPlaying: Bool = true
    @State private var playhead: TimeInterval = 0
    @State private var isExportingGif: Bool = false
    @State private var exportProgress: Double = 0
    @State private var exportStatusLabel: String = ""
    @State private var exportedGifURL: URL?
    @State private var exportError: String?

    @State private var includeAudioInExport: Bool = true
    @State private var includeSubtitlesInExport: Bool = true
    @State private var transcriptSegments: [TranscriptSegment] = []
    @State private var isTranscribing: Bool = false
    @State private var transcriptError: String?
    @State private var copyFeedbackText: String?
    @State private var audioPlayer: AVAudioPlayer?
    @State private var isAudioOnlyPlaying: Bool = false
    @State private var audioOnlyTime: TimeInterval = 0
    @State private var audioOnlyTimerTask: Task<Void, Never>?

    @State private var hexDraft: String = "#FF6543"

    private var flowSession: RecordedFlowSession? {
        vm.lastRecordedFlow
    }

    private var includedCount: Int {
        stepsDraft.filter(\.isIncluded).count
    }

    private func closeEditor() {
        stopStepsPlayback()
        stopAllAudio()
        isPlaying = false
        vm.showFlowReviewSheet = false
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color(nsColor: .windowBackgroundColor).opacity(0.90))
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Cabeçalho
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fluxo gravado")
                            .font(.system(size: 16, weight: .semibold))
                        if let flow = flowSession {
                            Text("\(stepsDraft.count) \(stepsDraft.count == 1 ? "passo" : "passos") · \(String(format: "%.1fs", flow.duration))")
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Picker("", selection: $selectedTab) {
                        ForEach(FlowReviewTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 340)

                    Spacer()

                    Button {
                        closeEditor()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(
                                Circle()
                                    .fill(Color.primary.opacity(0.08))
                            )
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .help("Fechar ilha de edição (Esc)")
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)

                Divider()

                HStack(spacing: 0) {
                    // Área principal (esquerda)
                    Group {
                        switch selectedTab {
                        case .steps:
                            stepsPane
                        case .gif:
                            gifPane
                        case .audio:
                            audioTranscriptPane
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider()

                    // Inspetor de ponteiro e webcam (direita)
                    pointerInspectorPane
                        .frame(width: 272)
                        .frame(maxHeight: .infinity)
                        .background(Color.primary.opacity(0.02))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(.uishotBrand)
        .onAppear {
            stepsDraft = vm.lastRecordedFlow?.steps ?? []
            selectedStepId = stepsDraft.first?.id
            transcriptSegments = vm.lastRecordedFlow?.transcript ?? []
            exportPreset = vm.recordingQuality.defaultExportPreset
            exportedFileSizeText = ""
            hexDraft = vm.pointerConfig.hexColor
            playhead = 0
            isPlaying = false
            prepareAudioPlayer()
        }
        .onChange(of: transcriptSegments) { _, newVal in
            vm.updateRecordedTranscript(newVal)
        }
        .onChange(of: vm.lastRecordedFlow?.steps.count) { _, _ in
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
        }
        .onChange(of: vm.pointerConfig.hexColor) { _, newVal in
            if PointerColorUtils.normalizeHex(hexDraft) != newVal {
                hexDraft = newVal
            }
        }
        .onChange(of: selectedTab) { _, newTab in
            if newTab != .steps {
                stopStepsPlayback()
            }
            if newTab != .gif {
                isPlaying = false
            }
            if newTab != .audio {
                stopAudioOnlyPlayback()
            }
        }
        .onDisappear {
            stopStepsPlayback()
            stopAllAudio()
            isPlaying = false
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

    private var stepsPane: some View {
        VStack(spacing: 0) {
            if stepsDraft.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("Nenhuma tela marcada neste fluxo")
                        .font(.system(size: 13.5, weight: .medium))
                    Text("Clique em elementos durante a gravação ou use ⌘K para marcar telas.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                VStack(spacing: 12) {
                    // Palco principal (print selecionado em destaque)
                    if let activeIdx = selectedStepIndex {
                        let activeStep = stepsDraft[activeIdx]

                        FlowStepThumbnailView(
                            step: activeStep,
                            includePointer: includePointerInPrints,
                            pointerConfig: vm.pointerConfig,
                            aspectFill: false,
                            cornerRadius: 10,
                            drawShadow: true
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 20)
                        .padding(.top, 16)

                        // Barra compacta do passo selecionado
                        HStack(spacing: 10) {
                            HStack(spacing: 3) {
                                Button {
                                    toggleStepsPlayback()
                                } label: {
                                    Image(systemName: isPlayingSteps ? "pause.fill" : "play.fill")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(isPlayingSteps ? Color.white : Color.primary)
                                        .frame(width: 24, height: 24)
                                        .background(
                                            Circle()
                                                .fill(isPlayingSteps ? Color.uishotBrand : Color.primary.opacity(0.08))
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
                                        .frame(width: 24, height: 24)
                                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(activeIdx >= stepsDraft.count - 1)
                                .opacity(activeIdx >= stepsDraft.count - 1 ? 0.35 : 1)
                            }

                            Text(String(format: "%02d", activeIdx + 1))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(activeStep.isIncluded ? Color.uishotBrand : Color.secondary.opacity(0.5))
                                )

                            TextField("Título do passo", text: $stepsDraft[activeIdx].title)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, weight: .semibold))
                                .frame(minWidth: 120, maxWidth: 260)

                            Text("\(activeStep.kind.label) · \(FlowExporter.formatDuration(activeStep.timestamp))")
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            Toggle("Incluir", isOn: $stepsDraft[activeIdx].isIncluded)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 11.5))

                            Button {
                                deleteStep(id: activeStep.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, height: 24)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Remover passo")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.primary.opacity(0.045))
                        )
                        .padding(.horizontal, 16)
                    }

                    // Ilha da timeline (filmstrip compacto de prints)
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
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
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                        )
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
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

            Divider()

            HStack(spacing: 12) {
                Toggle("Incluir ponteiro nos prints", isOn: $includePointerInPrints)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))

                Spacer()

                Button("Salvar em pasta…") {
                    vm.saveFlowStepsToFolder(
                        steps: stepsDraft,
                        includePointer: includePointerInPrints,
                        pointerConfig: vm.pointerConfig
                    )
                }
                .controlSize(.regular)
                .disabled(includedCount == 0)

                Button {
                    vm.addFlowStepsToGallery(
                        steps: stepsDraft,
                        includePointer: includePointerInPrints,
                        pointerConfig: vm.pointerConfig
                    )
                } label: {
                    Label(
                        "Adicionar \(includedCount) à galeria",
                        systemImage: "photo.stack"
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(includedCount == 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Aba: Vídeo / GIF

    private var gifPane: some View {
        VStack(spacing: 0) {
            if let session = flowSession, !session.pageFrames.isEmpty {
                VStack(spacing: 12) {
                    FlowGifPlayerView(
                        session: session,
                        pointerConfig: vm.pointerConfig,
                        webcamConfig: vm.webcamConfig,
                        subtitles: transcriptSegments,
                        showSubtitles: includeSubtitlesInExport && !transcriptSegments.isEmpty,
                        playhead: $playhead,
                        isPlaying: $isPlaying,
                        onPlayStateChange: { playing in
                            syncVideoAudio(playing: playing, at: playhead)
                        },
                        onScrub: { newTime in
                            if let player = audioPlayer {
                                player.currentTime = min(max(0, newTime), player.duration)
                            }
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 18)
                    .padding(.top, 16)

                    // Controles de reprodução
                    HStack(spacing: 10) {
                        Button {
                            if !isPlaying && playhead >= session.duration - 0.05 {
                                playhead = 0
                            }
                            isPlaying.toggle()
                        } label: {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 12))
                                .frame(width: 26, height: 26)
                                .background(
                                    Circle()
                                        .fill(Color.primary.opacity(0.08))
                                )
                        }
                        .buttonStyle(.plain)
                        .help(isPlaying ? "Pausar" : "Reproduzir")

                        Text(FlowExporter.formatDuration(playhead))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .trailing)

                        Slider(value: $playhead, in: 0...max(0.3, session.duration)) { editing in
                            if editing {
                                isPlaying = false
                                audioPlayer?.pause()
                            } else if let player = audioPlayer {
                                player.currentTime = min(max(0, playhead), player.duration)
                            }
                        }

                        Text(FlowExporter.formatDuration(session.duration))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .leading)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)

                    if session.audioURL != nil || !transcriptSegments.isEmpty {
                        HStack(spacing: 14) {
                            if session.audioURL != nil {
                                Toggle("Áudio narrado", isOn: $includeAudioInExport)
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 11.5))
                                    .onChange(of: includeAudioInExport) { _, enabled in
                                        if !enabled {
                                            audioPlayer?.pause()
                                        } else if isPlaying {
                                            syncVideoAudio(playing: true, at: playhead)
                                        }
                                    }
                            }
                            if !transcriptSegments.isEmpty {
                                Toggle("Legendas", isOn: $includeSubtitlesInExport)
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 11.5))
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "film")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("Sem quadros suficientes para gerar vídeo ou GIF")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let exportError {
                Text(exportError)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }

            Divider()

            HStack(spacing: 10) {
                Picker("Perfil", selection: $exportPreset) {
                    ForEach(FlowExportPreset.allCases) { preset in
                        Text(preset.label).tag(preset)
                    }
                }
                .frame(width: 152)
                .help(exportPreset.tooltip)

                Image(systemName: "info.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary.opacity(0.75))
                    .help(exportPreset.tooltip)

                Spacer()

                if isExportingGif {
                    HStack(spacing: 8) {
                        ProgressView(value: exportProgress)
                            .frame(width: 84)
                        Text(exportStatusLabel.isEmpty
                             ? String(format: "%.0f%%", exportProgress * 100)
                             : "\(exportStatusLabel) \(String(format: "%.0f%%", exportProgress * 100))")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                } else {
                    if let url = exportedGifURL {
                        HStack(spacing: 6) {
                            if !exportedFileSizeText.isEmpty {
                                Text(exportedFileSizeText)
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Button("Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }
                            .controlSize(.regular)
                        }
                    }

                    Button("Exportar GIF…") {
                        exportGif()
                    }
                    .controlSize(.regular)
                    .disabled(flowSession?.pageFrames.isEmpty ?? true)

                    Button {
                        exportMp4()
                    } label: {
                        Label("Exportar MP4…", systemImage: "film")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(flowSession?.pageFrames.isEmpty ?? true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Aba: Áudio & Legenda

    private var audioTranscriptPane: some View {
        VStack(spacing: 0) {
            // Cabeçalho de áudio + transcrição
            VStack(spacing: 10) {
                if let audioURL = flowSession?.audioURL {
                    HStack(spacing: 12) {
                        Button {
                            toggleAudioOnlyPlayback()
                        } label: {
                            Image(systemName: isAudioOnlyPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Color.uishotBrand))
                        }
                        .buttonStyle(.plain)
                        .help(isAudioOnlyPlaying ? "Pausar narração" : "Ouvir narração")

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Narração gravada")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("\(FlowExporter.formatDuration(audioOnlyTime)) / \(FlowExporter.formatDuration(audioPlayer?.duration ?? flowSession?.duration ?? 0)) · \(audioURL.lastPathComponent)")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        Picker("", selection: $vm.transcriptLocale) {
                            ForEach(TranscriptLocale.allCases) { loc in
                                Text(loc.label).tag(loc)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155)

                        if isTranscribing {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Transcrevendo…")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Button {
                                runTranscription(audioURL: audioURL)
                            } label: {
                                Label("Transcrever áudio", systemImage: "waveform")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.regular)
                        }
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.045))
                    )
                } else {
                    HStack(spacing: 12) {
                        Image(systemName: "mic.slash")
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Este fluxo foi gravado sem áudio")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(vm.micWarning ?? "Selecione um microfone no ícone de mic ao lado do botão Fluxo antes de gravar.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                }

                if let transcriptError {
                    Text(transcriptError)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)

            Divider()

            // Lista editável de segmentos de legenda
            if transcriptSegments.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "captions.bubble")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("Nenhuma legenda ainda")
                        .font(.system(size: 13, weight: .medium))
                    Text("Use \"Transcrever áudio\" (Apple Speech local) ou adicione legendas manualmente.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Button("Adicionar legenda manual") {
                        addManualTranscriptSegment()
                    }
                    .controlSize(.small)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(transcriptSegments.enumerated()), id: \.element.id) { idx, seg in
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(FlowExporter.formatDuration(seg.startTime)) - \(FlowExporter.formatDuration(seg.endTime))")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(Color.primary.opacity(0.06))
                                    )

                                TextField("Texto da legenda", text: $transcriptSegments[idx].text, axis: .vertical)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12.5))
                                    .lineLimit(1...4)

                                Button {
                                    transcriptSegments.removeAll { $0.id == seg.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 22, height: 22)
                                }
                                .buttonStyle(.plain)
                                .help("Remover legenda")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                            )
                        }

                        Button {
                            addManualTranscriptSegment()
                        } label: {
                            Label("Adicionar legenda", systemImage: "plus")
                                .font(.system(size: 11.5))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.uishotAccent)
                        .padding(.top, 4)
                    }
                    .padding(16)
                }
            }

            Divider()

            HStack(spacing: 10) {
                if let copyFeedbackText {
                    Label(copyFeedbackText, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.green)
                }

                Spacer()

                Button("Exportar .SRT…") {
                    exportSRT()
                }
                .controlSize(.regular)
                .disabled(transcriptSegments.isEmpty)

                Button("Copiar texto (TTS)") {
                    let text = TranscriptExporter.formatPlainScript(transcriptSegments)
                    copyToPasteboard(text, feedback: "Texto TTS copiado")
                }
                .controlSize(.regular)
                .disabled(transcriptSegments.isEmpty)

                Button {
                    guard let session = flowSession else { return }
                    var updated = session
                    updated.steps = stepsDraft
                    let script = TranscriptExporter.formatAIAgentScript(session: updated, segments: transcriptSegments)
                    copyToPasteboard(script, feedback: "Roteiro para IA copiado")
                } label: {
                    Label("Copiar para agente de IA", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(transcriptSegments.isEmpty && stepsDraft.isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Inspetor de Ponteiro

    private var pointerInspectorPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Apontador do mouse")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                // Mini preview ao vivo do estilo escolhido
                PointerStylePreviewBox(config: vm.pointerConfig)
                    .frame(height: 82)

                // Grade 2x2 de estilos
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(PointerStyle.allCases) { style in
                        let isSelected = vm.pointerConfig.style == style
                        Button {
                            vm.pointerConfig.style = style
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: style.iconName)
                                    .font(.system(size: 14, weight: .medium))
                                Text(style.shortLabel)
                                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            }
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isSelected ? Color.uishotBrand : Color.primary.opacity(0.06))
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if vm.pointerConfig.style == .agent || vm.pointerConfig.style == .circle {
                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(vm.hasExtractedPageColors ? "Cores da página (HEX)" : "Cor (HEX)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if vm.isLiveActive {
                                Button {
                                    vm.refreshPagePrimaryColors()
                                } label: {
                                    Image(systemName: "eyedropper")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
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

                        HStack(spacing: 7) {
                            ForEach(swatches, id: \.self) { swatch in
                                let isActive = vm.pointerConfig.hexColor.uppercased() == swatch
                                Button {
                                    vm.pointerConfig.hexColor = swatch
                                    hexDraft = swatch
                                } label: {
                                    Circle()
                                        .fill(PointerColorUtils.swiftUIColor(from: swatch))
                                        .frame(width: 22, height: 22)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.white, lineWidth: isActive ? 2 : 0)
                                        )
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.primary.opacity(isActive ? 0.5 : 0.14), lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(swatch)
                            }
                        }

                        HStack(spacing: 8) {
                            TextField("#FF6543", text: $hexDraft)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .font(.system(size: 12, design: .monospaced))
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
                            .foregroundStyle(.secondary)

                        TextField("uishot, Bot, Demo ou vazio", text: $vm.pointerConfig.badgeText)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)

                        Text("Deixe vazio para exibir apenas a seta.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }

                if vm.pointerConfig.style != .hidden {
                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tamanho")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        Picker("", selection: $vm.pointerConfig.size) {
                            ForEach(PointerSize.allCases) { size in
                                Text(size.label).tag(size)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }

                    Toggle("Efeito de onda no clique", isOn: $vm.pointerConfig.showClickRipple)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.system(size: 12))
                }

                if !(flowSession?.cameraFrames.isEmpty ?? true) {
                    Divider()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Webcam (PiP)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)

                        Toggle("Exibir webcam", isOn: $vm.webcamConfig.isVisible)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .font(.system(size: 12))

                        if vm.webcamConfig.isVisible {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(vm.webcamConfig.shape == .cutout ? "Lado inferior" : "Posição")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)

                                if vm.webcamConfig.shape == .cutout {
                                    HStack(spacing: 6) {
                                        let isLeft = (vm.webcamConfig.corner == .bottomLeft || vm.webcamConfig.corner == .topLeft)
                                        Button {
                                            vm.webcamConfig.corner = .bottomLeft
                                        } label: {
                                            Text("Esquerda")
                                                .font(.system(size: 12, weight: isLeft ? .semibold : .medium))
                                                .foregroundStyle(isLeft ? .white : .primary)
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 28)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .fill(isLeft ? Color.uishotBrand : Color.primary.opacity(0.06))
                                                )
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            vm.webcamConfig.corner = .bottomRight
                                        } label: {
                                            Text("Direita")
                                                .font(.system(size: 12, weight: !isLeft ? .semibold : .medium))
                                                .foregroundStyle(!isLeft ? .white : .primary)
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 28)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .fill(!isLeft ? Color.uishotBrand : Color.primary.opacity(0.06))
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                } else {
                                    LazyVGrid(
                                        columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                                        spacing: 6
                                    ) {
                                        ForEach(WebcamCorner.allCases) { corner in
                                            let isSelected = vm.webcamConfig.corner == corner
                                            Button {
                                                vm.webcamConfig.corner = corner
                                            } label: {
                                                Text(corner.symbol)
                                                    .font(.system(size: 14, weight: .semibold))
                                                    .foregroundStyle(isSelected ? .white : .primary)
                                                    .frame(maxWidth: .infinity)
                                                    .frame(height: 28)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                            .fill(isSelected ? Color.uishotBrand : Color.primary.opacity(0.06))
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                            .help(corner.label)
                                        }
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Formato")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Picker("", selection: $vm.webcamConfig.shape) {
                                    ForEach(WebcamShape.allCases) { shape in
                                        Text(shape.label).tag(shape)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Tamanho")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Picker("", selection: $vm.webcamConfig.size) {
                                    ForEach(WebcamSize.allCases) { size in
                                        Text(size.label).tag(size)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                            }

                            if vm.webcamConfig.shape != .cutout {
                                Toggle("Borda na cor da marca", isOn: $vm.webcamConfig.showColoredBorder)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .font(.system(size: 12))
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func prepareAudioPlayer() {
        guard let url = flowSession?.audioURL, FileManager.default.fileExists(atPath: url.path) else {
            audioPlayer = nil
            return
        }
        let player = try? AVAudioPlayer(contentsOf: url)
        player?.prepareToPlay()
        audioPlayer = player
    }

    private func syncVideoAudio(playing: Bool, at time: TimeInterval) {
        guard includeAudioInExport, let player = audioPlayer else {
            audioPlayer?.pause()
            return
        }
        if playing {
            player.currentTime = min(max(0, time), max(0, player.duration - 0.02))
            player.play()
        } else {
            player.pause()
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
        panel.nameFieldStringValue = "uishot-legenda.srt"
        guard panel.runModal() == .OK, let destURL = panel.url else { return }
        let srt = TranscriptExporter.formatSRT(transcriptSegments)
        try? srt.write(to: destURL, atomically: true, encoding: .utf8)
        NSWorkspace.shared.activateFileViewerSelecting([destURL])
    }

    private func exportGif() {
        guard let session = flowSession else { return }
        exportError = nil

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "uishot-fluxo.gif"
        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        let config = vm.pointerConfig
        let camConfig = vm.webcamConfig
        let subs = transcriptSegments
        let burnSubs = includeSubtitlesInExport && !subs.isEmpty
        let maxW = exportPreset.gifMaxWidth
        let fps = exportPreset.gifFps
        isExportingGif = true
        exportStatusLabel = "GIF"
        exportProgress = 0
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
                    destinationURL: destURL
                ) { frac in
                    Task { @MainActor in
                        exportProgress = frac
                    }
                }
                let sizeLabel = Self.formattedFileSize(at: saved)
                await MainActor.run {
                    isExportingGif = false
                    exportStatusLabel = ""
                    exportProgress = 1
                    exportedGifURL = saved
                    exportedFileSizeText = sizeLabel
                }
            } catch {
                await MainActor.run {
                    isExportingGif = false
                    exportStatusLabel = ""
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

    private func exportMp4() {
        guard let session = flowSession else { return }
        exportError = nil

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "uishot-fluxo.mp4"
        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        let config = vm.pointerConfig
        let camConfig = vm.webcamConfig
        let subs = transcriptSegments
        let burnSubs = includeSubtitlesInExport && !subs.isEmpty
        let withAudio = includeAudioInExport && session.audioURL != nil
        let maxW = exportPreset.mp4MaxWidth
        let fps = exportPreset.mp4Fps
        let bitrate = exportPreset.mp4Bitrate
        isExportingGif = true
        exportStatusLabel = "MP4"
        exportProgress = 0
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
                    maxWidth: maxW,
                    fps: fps,
                    bitrate: bitrate,
                    destinationURL: destURL
                ) { frac in
                    Task { @MainActor in
                        exportProgress = frac
                    }
                }
                let sizeLabel = Self.formattedFileSize(at: saved)
                await MainActor.run {
                    isExportingGif = false
                    exportStatusLabel = ""
                    exportProgress = 1
                    exportedGifURL = saved
                    exportedFileSizeText = sizeLabel
                }
            } catch {
                await MainActor.run {
                    isExportingGif = false
                    exportStatusLabel = ""
                    exportError = error.localizedDescription
                }
            }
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
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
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
                                    .fill(step.isIncluded ? Color.white : Color.black.opacity(0.45))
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
        if self.step?.id != step.id || self.lastJpegCount != step.jpegData.count {
            self.decodedImage = FlowExporter.decodeCGImage(from: step.jpegData)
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
            let fitScale = min(bounds.width / imgW, bounds.height / imgH)
            let drawW = imgW * fitScale
            let drawH = imgH * fitScale
            let fitted = CGRect(
                x: (bounds.width - drawW) / 2,
                y: (bounds.height - drawH) / 2,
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
                offset: CGSize(width: 0, height: -4),
                blur: 14,
                color: NSColor.black.withAlphaComponent(0.24).cgColor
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
        ctx.setStrokeColor(NSColor.separatorColor.withAlphaComponent(0.65).cgColor)
        ctx.setLineWidth(1)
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
        let path = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        NSColor.textBackgroundColor.setFill()
        ctx.fill(bounds)

        // Grade sutil para dar referência de contraste
        ctx.setStrokeColor(NSColor.separatorColor.withAlphaComponent(0.35).cgColor)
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
        ctx.setStrokeColor(NSColor.separatorColor.cgColor)
        ctx.setLineWidth(1)
        ctx.strokePath()
    }
}

private struct FlowGifPlayerView: View {
    let session: RecordedFlowSession
    let pointerConfig: PointerConfig
    let webcamConfig: WebcamConfig
    let subtitles: [TranscriptSegment]
    let showSubtitles: Bool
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

    private func startLoop() {
        timerTask?.cancel()
        guard isPlaying else { return }
        let duration = max(0.3, session.duration)
        timerTask = Task { @MainActor in
            while !Task.isCancelled && isPlaying {
                try? await Task.sleep(for: .milliseconds(50))
                let next = playhead + 0.05
                if next > duration {
                    playhead = 0
                    onScrub(0)
                } else {
                    playhead = next
                }
            }
        }
    }
}

private struct FlowGifCanvasView: NSViewRepresentable {
    let session: RecordedFlowSession
    let pointerConfig: PointerConfig
    let webcamConfig: WebcamConfig
    let subtitles: [TranscriptSegment]
    let showSubtitles: Bool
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
    private var timestamp: TimeInterval = 0
    private var cachedFrameTimestamp: TimeInterval = -1
    private var cachedImage: CGImage?
    private var cachedCamTimestamp: TimeInterval = -1
    private var cachedCamWasCutout: Bool = false
    private var cachedCamImage: CGImage?

    func update(
        session: RecordedFlowSession,
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig,
        subtitles: [TranscriptSegment],
        showSubtitles: Bool,
        timestamp: TimeInterval
    ) {
        if self.session?.startedAt != session.startedAt {
            cachedFrameTimestamp = -1
            cachedImage = nil
            cachedCamTimestamp = -1
            cachedCamWasCutout = false
            cachedCamImage = nil
        }
        self.session = session
        self.pointerConfig = pointerConfig
        self.webcamConfig = webcamConfig
        self.subtitles = subtitles
        self.showSubtitles = showSubtitles
        self.timestamp = timestamp
        if let frame = session.pageFrame(at: timestamp), frame.timestamp != cachedFrameTimestamp {
            cachedImage = FlowExporter.decodeCGImage(from: frame.jpegData)
            cachedFrameTimestamp = frame.timestamp
        }
        let isCutout = (webcamConfig.shape == .cutout)
        if webcamConfig.isVisible, let camFrame = session.cameraFrame(at: timestamp) {
            if camFrame.timestamp != cachedCamTimestamp || cachedCamWasCutout != isCutout {
                if let decoded = FlowExporter.decodeCGImage(from: camFrame.jpegData) {
                    if isCutout && !WebcamPersonSegmenter.hasAlphaChannel(decoded) {
                        cachedCamImage = WebcamPersonSegmenter.removeBackground(from: decoded) ?? decoded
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

        let cssW = max(1, session.cssSize.width)
        let cssH = max(1, session.cssSize.height)
        let scale = min(bounds.width / cssW, bounds.height / cssH)
        let w = cssW * scale
        let h = cssH * scale
        let drawRect = CGRect(
            x: (bounds.width - w) / 2,
            y: (bounds.height - h) / 2,
            width: w,
            height: h
        )

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -3),
            blur: 14,
            color: NSColor.black.withAlphaComponent(0.22).cgColor
        )
        let clip = CGPath(roundedRect: drawRect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.addPath(clip)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(img, in: drawRect)

        if webcamConfig.isVisible, let camImg = cachedCamImage {
            WebcamOverlayRenderer.draw(
                in: ctx,
                rect: drawRect,
                image: camImg,
                config: webcamConfig,
                borderHex: pointerConfig.hexColor
            )
        }

        let cursor = session.interpolatedCursor(at: timestamp)
        let ripples = session.activeClickRipples(at: timestamp)
        PointerOverlayRenderer.draw(
            in: ctx,
            rect: drawRect,
            cssSize: session.cssSize,
            cssPoint: cursor.isVisible ? cursor.point : nil,
            isPressed: cursor.isPressed,
            clickRipples: ripples,
            config: pointerConfig
        )

        if showSubtitles, let caption = SubtitleOverlayRenderer.activeText(in: subtitles, at: timestamp) {
            SubtitleOverlayRenderer.draw(in: ctx, rect: drawRect, text: caption)
        }
        ctx.restoreGState()

        ctx.addPath(clip)
        ctx.setStrokeColor(NSColor.separatorColor.cgColor)
        ctx.setLineWidth(1)
        ctx.strokePath()
    }
}
