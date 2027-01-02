import AppKit
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreText
import CoreVideo
import Foundation
import Speech
import UishotFFI

struct AudioInputDevice: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}

enum AudioDeviceDiscovery {
    static func listMicrophones() -> [AudioInputDevice] {
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )
        return session.devices.map { AudioInputDevice(id: $0.uniqueID, name: $0.localizedName) }
    }

    static func resolveDevice(id: String) -> AVCaptureDevice? {
        if id == "default" {
            return AVCaptureDevice.default(for: .audio)
        }
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )
        return session.devices.first { $0.uniqueID == id } ?? AVCaptureDevice.default(for: .audio)
    }
}

enum FlowAudioError: LocalizedError {
    case permissionDenied
    case deviceNotFound
    case writerSetupFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Permissão de microfone negada. Libere em Ajustes do Sistema, Privacidade e Segurança, Microfone."
        case .deviceNotFound:
            return "Nenhum microfone disponível foi encontrado."
        case .writerSetupFailed(let reason):
            return "Não foi possível iniciar a gravação de áudio: \(reason)"
        }
    }
}

/// Gravador de microfone assíncrono via AVFoundation gravando .m4a (AAC 48 kHz) sem dependências externas.
final class FlowAudioRecorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.yanvancelis.uishot.audio-recorder")
    private let lock = NSLock()
    private var captureSession: AVCaptureSession?
    private var assetWriter: AVAssetWriter?
    private var writerInput: AVAssetWriterInput?
    private var hasStartedWriting = false
    private var isStopped = false
    private var isMuted = false
    private var outputURL: URL?
    private var lastLevelReportTime: TimeInterval = 0
    private var onLevel: (@Sendable (Float) -> Void)?

    static func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { cont in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    cont.resume(returning: granted)
                }
            }
        default:
            return false
        }
    }

    func start(
        deviceId: String,
        outputURL: URL,
        onLevel: @escaping @Sendable (Float) -> Void
    ) throws {
        guard let device = AudioDeviceDiscovery.resolveDevice(id: deviceId) else {
            throw FlowAudioError.deviceNotFound
        }
        try? FileManager.default.removeItem(at: outputURL)

        let session = AVCaptureSession()
        session.beginConfiguration()

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw FlowAudioError.writerSetupFailed("Falha ao conectar microfone.")
        }
        session.addInput(input)

        let output = AVCaptureAudioDataOutput()
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            throw FlowAudioError.writerSetupFailed("Falha ao configurar saída de áudio.")
        }
        session.addOutput(output)
        session.commitConfiguration()

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .m4a)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 128_000,
        ]
        let writerInput = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
        writerInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(writerInput) else {
            throw FlowAudioError.writerSetupFailed("Falha ao configurar codec AAC.")
        }
        writer.add(writerInput)
        guard writer.startWriting() else {
            throw FlowAudioError.writerSetupFailed(writer.error?.localizedDescription ?? "Erro desconhecido.")
        }

        lock.lock()
        self.captureSession = session
        self.assetWriter = writer
        self.writerInput = writerInput
        self.outputURL = outputURL
        self.hasStartedWriting = false
        self.isStopped = false
        self.onLevel = onLevel
        lock.unlock()

        session.startRunning()
    }

    func setMuted(_ muted: Bool) {
        lock.withLock {
            isMuted = muted
        }
    }

    func stop() async -> URL? {
        let stopResult: (alreadyStopped: Bool, url: URL?, session: AVCaptureSession?) = lock.withLock {
            if isStopped {
                return (true, outputURL, nil)
            }
            isStopped = true
            let s = captureSession
            captureSession = nil
            onLevel = nil
            return (false, outputURL, s)
        }
        if stopResult.alreadyStopped {
            return stopResult.url
        }

        stopResult.session?.stopRunning()

        return await withCheckedContinuation { cont in
            queue.async { [weak self] in
                guard let self else {
                    cont.resume(returning: nil)
                    return
                }
                self.lock.lock()
                let writer = self.assetWriter
                let input = self.writerInput
                let started = self.hasStartedWriting
                let url = self.outputURL
                self.assetWriter = nil
                self.writerInput = nil
                self.lock.unlock()

                guard let writer, started else {
                    writer?.cancelWriting()
                    if let url {
                        try? FileManager.default.removeItem(at: url)
                    }
                    cont.resume(returning: nil)
                    return
                }

                input?.markAsFinished()
                writer.finishWriting {
                    if writer.status == .completed, let url, FileManager.default.fileExists(atPath: url.path) {
                        cont.resume(returning: url)
                    } else {
                        if let url {
                            try? FileManager.default.removeItem(at: url)
                        }
                        cont.resume(returning: nil)
                    }
                }
            }
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }

        let state = lock.withLock {
            (stopped: isStopped, muted: isMuted, writer: assetWriter, input: writerInput, started: hasStartedWriting, levelCb: onLevel)
        }
        if state.stopped { return }

        if state.muted,
           let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
            var totalLength: Int = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(
                blockBuffer,
                atOffset: 0,
                lengthAtOffsetOut: nil,
                totalLengthOut: &totalLength,
                dataPointerOut: &dataPointer
            )
            if status == kCMBlockBufferNoErr, let dataPointer, totalLength > 0 {
                memset(dataPointer, 0, totalLength)
            }
        }

        if let writer = state.writer, let input = state.input, writer.status == .writing {
            if !state.started {
                let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                writer.startSession(atSourceTime: pts)
                lock.withLock {
                    hasStartedWriting = true
                }
            }
            if input.isReadyForMoreMediaData {
                input.append(sampleBuffer)
            }
        }

        if let levelCb = state.levelCb {
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastLevelReportTime >= 0.06 {
                lastLevelReportTime = now
                if state.muted {
                    levelCb(0)
                } else {
                    let rms = Self.computeNormalizedLevel(from: sampleBuffer)
                    levelCb(rms)
                }
            }
        }
    }

    nonisolated private static func computeNormalizedLevel(from sampleBuffer: CMSampleBuffer) -> Float {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return 0 }
        var totalLength: Int = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(
            blockBuffer,
            atOffset: 0,
            lengthAtOffsetOut: nil,
            totalLengthOut: &totalLength,
            dataPointerOut: &dataPointer
        )
        guard status == kCMBlockBufferNoErr, let dataPointer, totalLength >= 4 else { return 0 }

        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc)?.pointee else {
            return 0
        }

        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        var sumSquares: Double = 0
        var sampleCount: Int = 0

        if isFloat && asbd.mBitsPerChannel == 32 {
            let count = totalLength / MemoryLayout<Float>.size
            let floats = dataPointer.withMemoryRebound(to: Float.self, capacity: count) { $0 }
            let strideStep = max(1, count / 256)
            var idx = 0
            while idx < count {
                let s = Double(floats[idx])
                sumSquares += s * s
                sampleCount += 1
                idx += strideStep
            }
        } else if asbd.mBitsPerChannel == 16 {
            let count = totalLength / MemoryLayout<Int16>.size
            let ints = dataPointer.withMemoryRebound(to: Int16.self, capacity: count) { $0 }
            let strideStep = max(1, count / 256)
            var idx = 0
            while idx < count {
                let s = Double(ints[idx]) / 32768.0
                sumSquares += s * s
                sampleCount += 1
                idx += strideStep
            }
        } else {
            return 0
        }

        guard sampleCount > 0 else { return 0 }
        let rms = sqrt(sumSquares / Double(sampleCount))
        let scaled = min(1.0, max(0.0, rms * 4.5))
        return Float(scaled)
    }
}

struct TranscriptSegment: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    var startTime: TimeInterval
    var endTime: TimeInterval
    var text: String

    init(id: UUID = UUID(), startTime: TimeInterval, endTime: TimeInterval, text: String) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }
}

enum TranscriptLocale: String, CaseIterable, Identifiable, Sendable {
    case ptBR = "pt-BR"
    case enUS = "en-US"
    case esES = "es-ES"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ptBR: return "Português (Brasil)"
        case .enUS: return "English (US)"
        case .esES: return "Español"
        }
    }
}

enum FlowTranscriptError: LocalizedError {
    case permissionDenied
    case recognizerUnavailable
    case onDeviceUnavailable
    case emptyAudio
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Permissão de reconhecimento de fala negada. Libere em Ajustes do Sistema, Privacidade e Segurança, Reconhecimento de Fala."
        case .recognizerUnavailable:
            return "Reconhecimento de fala indisponível neste macOS para o idioma selecionado."
        case .onDeviceUnavailable:
            return "A transcrição local não está disponível para este idioma neste Mac. Para proteger sua privacidade, o uishot nunca envia áudio para servidores da Apple. Baixe o idioma em Ajustes do Sistema, Teclado, Ditado, ou escolha outro idioma."
        case .emptyAudio:
            return "Nenhuma fala foi detectada no áudio gravado."
        case .failed(let message):
            return "Falha na transcrição: \(message)"
        }
    }
}

enum FlowTranscriber {
    static func requestPermission() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { cont in
                SFSpeechRecognizer.requestAuthorization { status in
                    cont.resume(returning: status == .authorized)
                }
            }
        default:
            return false
        }
    }

    static func transcribe(audioURL: URL, locale: TranscriptLocale) async throws -> [TranscriptSegment] {
        let authorized = await requestPermission()
        guard authorized else {
            throw FlowTranscriptError.permissionDenied
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale.rawValue)),
              recognizer.isAvailable else {
            throw FlowTranscriptError.recognizerUnavailable
        }

        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        // A narração nunca sai do Mac: sem suporte local para o idioma, a transcrição é recusada
        // em vez de cair silenciosamente no reconhecimento em servidores da Apple.
        guard recognizer.supportsOnDeviceRecognition else {
            throw FlowTranscriptError.onDeviceUnavailable
        }
        request.requiresOnDeviceRecognition = true

        return try await withCheckedThrowingContinuation { cont in
            var resumed = false
            recognizer.recognitionTask(with: request) { result, error in
                if resumed { return }
                if let error {
                    resumed = true
                    cont.resume(throwing: FlowTranscriptError.failed(error.localizedDescription))
                    return
                }
                guard let result, result.isFinal else { return }
                resumed = true
                let grouped = groupSegments(result.bestTranscription.segments, fallbackText: result.bestTranscription.formattedString)
                if grouped.isEmpty {
                    cont.resume(throwing: FlowTranscriptError.emptyAudio)
                } else {
                    cont.resume(returning: grouped)
                }
            }
        }
    }

    private static func groupSegments(_ words: [SFTranscriptionSegment], fallbackText: String) -> [TranscriptSegment] {
        guard !words.isEmpty else {
            let trimmed = fallbackText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return [] }
            return [TranscriptSegment(startTime: 0, endTime: 3.0, text: trimmed)]
        }

        var phrases: [TranscriptSegment] = []
        var buffer: [String] = []
        var phraseStart: TimeInterval = words[0].timestamp
        var phraseEnd: TimeInterval = words[0].timestamp + max(0.2, words[0].duration)

        func flush() {
            let text = buffer.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            phrases.append(
                TranscriptSegment(
                    startTime: max(0, phraseStart),
                    endTime: max(phraseStart + 0.35, phraseEnd),
                    text: text
                )
            )
            buffer.removeAll(keepingCapacity: true)
        }

        for word in words {
            let token = word.substring.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { continue }
            let wordStart = word.timestamp
            let wordEnd = word.timestamp + max(0.12, word.duration)

            if buffer.isEmpty {
                phraseStart = wordStart
                phraseEnd = wordEnd
                buffer.append(token)
            } else {
                let gap = wordStart - phraseEnd
                let projectedLen = buffer.joined(separator: " ").count + 1 + token.count
                let projectedDur = wordEnd - phraseStart
                if gap > 0.55 || projectedLen > 44 || projectedDur > 3.2 {
                    flush()
                    phraseStart = wordStart
                }
                buffer.append(token)
                phraseEnd = max(phraseEnd, wordEnd)
            }

            if token.hasSuffix(".") || token.hasSuffix("?") || token.hasSuffix("!") {
                flush()
            }
        }
        flush()
        return phrases
    }
}

enum TranscriptExporter {
    static func formatSRTTime(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        let totalMs = Int((clamped * 1000.0).rounded())
        let ms = totalMs % 1000
        let totalSec = totalMs / 1000
        let s = totalSec % 60
        let m = (totalSec / 60) % 60
        let h = totalSec / 3600
        return String(format: "%02d:%02d:%02d,%03d", h, m, s, ms)
    }

    static func formatSRT(_ segments: [TranscriptSegment]) -> String {
        segments.enumerated().map { idx, seg in
            "\(idx + 1)\n\(formatSRTTime(seg.startTime)) --> \(formatSRTTime(seg.endTime))\n\(seg.text)\n"
        }.joined(separator: "\n")
    }

    static func formatPlainScript(_ segments: [TranscriptSegment]) -> String {
        segments
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func formatAIAgentScript(session: RecordedFlowSession, segments: [TranscriptSegment]) -> String {
        var lines: [String] = []
        lines.append("# Roteiro de fluxo (uishot)")
        if !session.baseUrl.isEmpty {
            lines.append("URL base: \(session.baseUrl)")
        }
        lines.append("Duração: \(FlowExporter.formatDuration(session.duration))")
        lines.append("")

        if !session.steps.isEmpty {
            lines.append("## Passos e narração")
            for (idx, step) in session.steps.enumerated() {
                let nextTime = idx + 1 < session.steps.count ? session.steps[idx + 1].timestamp : session.duration + 1.0
                let matchingSpeech = segments
                    .filter { seg in
                        let mid = (seg.startTime + seg.endTime) / 2.0
                        return mid >= step.timestamp && mid < nextTime
                    }
                    .map(\.text)
                    .joined(separator: " ")
                let header = String(format: "%02d. [%@] %@", idx + 1, FlowExporter.formatDuration(step.timestamp), step.title)
                if matchingSpeech.isEmpty {
                    lines.append("- \(header)")
                } else {
                    lines.append("- \(header): \"\(matchingSpeech)\"")
                }
            }
            lines.append("")
        }

        let fullText = formatPlainScript(segments)
        if !fullText.isEmpty {
            lines.append("## Texto corrido para geração de voz (TTS)")
            lines.append(fullText)
        }
        return lines.joined(separator: "\n")
    }
}

enum SubtitleOverlayRenderer {
    nonisolated static func activeText(in segments: [TranscriptSegment], at timestamp: TimeInterval) -> String? {
        for seg in segments {
            if timestamp >= seg.startTime && timestamp <= seg.endTime {
                let trimmed = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }

    /// Desenha legenda posicionada (inferior, centro ou superior) em coordenadas y-up (NSView, GIF e MP4).
    nonisolated static func draw(
        in ctx: CGContext,
        rect: CGRect,
        text: String,
        position: SegmentCaptionPosition = .bottom
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, rect.width > 120, rect.height > 80 else { return }

        let fontSize = max(12.0, min(28.0, rect.height * 0.038))
        let font = CTFontCreateWithName("SFProText-Semibold" as CFString, fontSize, nil)
        let maxTextW = rect.width * 0.80

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping

        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
            .paragraphStyle: paragraph,
        ]
        let attrString = NSAttributedString(string: trimmed, attributes: attrs)
        let framesetter = CTFramesetterCreateWithAttributedString(attrString)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRangeMake(0, attrString.length),
            nil,
            CGSize(width: maxTextW, height: fontSize * 3.4),
            nil
        )

        let padX = fontSize * 0.9
        let padY = fontSize * 0.45
        let pillW = min(rect.width - 28, ceil(suggested.width) + padX * 2)
        let pillH = ceil(suggested.height) + padY * 2
        let edgeMargin = max(14.0, rect.height * 0.055)
        let pillY: CGFloat
        switch position {
        case .bottom:
            pillY = rect.minY + edgeMargin
        case .center:
            pillY = rect.midY - pillH / 2
        case .top:
            pillY = rect.maxY - edgeMargin - pillH
        }
        let pillRect = CGRect(
            x: rect.midX - pillW / 2,
            y: pillY,
            width: pillW,
            height: pillH
        )
        let pillPath = CGPath(
            roundedRect: pillRect,
            cornerWidth: min(12, pillH * 0.35),
            cornerHeight: min(12, pillH * 0.35),
            transform: nil
        )

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -2),
            blur: 8,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.32)
        )
        ctx.addPath(pillPath)
        ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.07, blue: 0.09, alpha: 0.80))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        let textRect = pillRect.insetBy(dx: padX, dy: padY)
        let textPath = CGPath(rect: textRect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, attrString.length), textPath, nil)
        ctx.textMatrix = .identity
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()
    }

    nonisolated static func drawCaptions(
        in ctx: CGContext,
        rect: CGRect,
        segment: TimelineSegment?,
        subtitles: [TranscriptSegment],
        includeSubtitles: Bool,
        timestamp: TimeInterval
    ) {
        let manualText = segment?.captionText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let manualPos = segment?.captionPosition ?? .bottom
        let hasBottomManual = !manualText.isEmpty && manualPos == .bottom

        if !manualText.isEmpty {
            draw(in: ctx, rect: rect, text: manualText, position: manualPos)
        }
        if includeSubtitles && !hasBottomManual, let caption = activeText(in: subtitles, at: timestamp) {
            draw(in: ctx, rect: rect, text: caption, position: .bottom)
        }
    }
}

enum FlowAudioWaveform {
    nonisolated static func extractPeaks(from url: URL, barCount: Int = 140) async -> [Float] {
        guard barCount > 0, FileManager.default.fileExists(atPath: url.path) else { return [] }
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio),
              let track = tracks.first else {
            return []
        }

        let durationSeconds: Double
        if let dur = try? await asset.load(.duration) {
            durationSeconds = max(0.0, CMTimeGetSeconds(dur))
        } else {
            durationSeconds = 0.0
        }

        guard let reader = try? AVAssetReader(asset: asset) else { return [] }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }

        var allBuckets = [Float]()
        allBuckets.reserveCapacity(barCount * 8)

        while reader.status == .reading {
            guard let sampleBuffer = output.copyNextSampleBuffer() else { break }
            guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            var totalLength = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(
                blockBuffer,
                atOffset: 0,
                lengthAtOffsetOut: nil,
                totalLengthOut: &totalLength,
                dataPointerOut: &dataPointer
            )
            guard status == kCMBlockBufferNoErr, let dataPointer, totalLength >= 2 else { continue }
            let count = totalLength / MemoryLayout<Int16>.size
            let samples = dataPointer.withMemoryRebound(to: Int16.self, capacity: count) { $0 }

            let chunkSize = max(1, count / max(1, durationSeconds > 0 ? Int(max(4, min(64, 160 / durationSeconds))) : 8))
            var idx = 0
            while idx < count {
                let end = min(count, idx + chunkSize)
                var sumSquares: Double = 0
                var maxAbs: Float = 0
                let len = end - idx
                for i in idx..<end {
                    let s = Float(samples[i]) / 32768.0
                    let a = abs(s)
                    if a > maxAbs { maxAbs = a }
                    sumSquares += Double(s * s)
                }
                let rms = Float(sqrt(sumSquares / Double(max(1, len))))
                allBuckets.append(max(rms, maxAbs * 0.55))
                idx = end
            }
        }

        if reader.status == .failed || allBuckets.isEmpty {
            return []
        }

        var peaks = [Float](repeating: 0, count: barCount)
        let bucketCount = allBuckets.count
        for i in 0..<barCount {
            let start = (i * bucketCount) / barCount
            let end = max(start + 1, ((i + 1) * bucketCount) / barCount)
            var peak: Float = 0
            for j in start..<min(bucketCount, end) {
                if allBuckets[j] > peak { peak = allBuckets[j] }
            }
            peaks[i] = peak
        }

        let maxPeak = peaks.max() ?? 1.0
        guard maxPeak > 0.0001 else {
            return Array(repeating: 0.08, count: barCount)
        }
        return peaks.map { val in
            let normalized = val / maxPeak
            return max(0.08, min(1.0, normalized))
        }
    }
}

/// Configuração de mixagem de áudio (microfone/narração + áudio do sistema) na reprodução e exportação.
struct AudioMixConfig: Equatable, Codable, Sendable {
    var includeMic: Bool = true
    var includeSystemAudio: Bool = true
    var micVolume: Float = 1.0
    var systemVolume: Float = 0.85

    var clampedMicVolume: Float {
        max(0.0, min(1.0, micVolume))
    }

    var clampedSystemVolume: Float {
        max(0.0, min(1.0, systemVolume))
    }

    nonisolated func hasActiveTrack(hasMicAudio: Bool, hasSystemAudio: Bool) -> Bool {
        let micActive = hasMicAudio && includeMic && clampedMicVolume > 0.001
        let sysActive = hasSystemAudio && includeSystemAudio && clampedSystemVolume > 0.001
        return micActive || sysActive
    }

    nonisolated func activeSources(micURL: URL?, systemURL: URL?) -> [(url: URL, volume: Float)] {
        let fm = FileManager.default
        var sources: [(url: URL, volume: Float)] = []
        if includeMic, clampedMicVolume > 0.001, let micURL, fm.fileExists(atPath: micURL.path) {
            sources.append((micURL, clampedMicVolume))
        }
        if includeSystemAudio, clampedSystemVolume > 0.001, let systemURL, fm.fileExists(atPath: systemURL.path) {
            sources.append((systemURL, clampedSystemVolume))
        }
        return sources
    }
}

/// Gravador de amostras de áudio vindas do ScreenCaptureKit (`SCStreamOutputType.audio`) para `.m4a`.
final class SystemAudioSampleWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.yanvancelis.uishot.system-audio-writer")
    private let lock = NSLock()
    private var assetWriter: AVAssetWriter?
    private var writerInput: AVAssetWriterInput?
    private var outputURL: URL?
    private var hasStartedWriting = false
    private var isStopped = false
    private var isMuted = false
    private var lastLevelReportTime: TimeInterval = 0
    private var onLevel: (@Sendable (Float) -> Void)?

    func start(outputURL: URL, onLevel: (@Sendable (Float) -> Void)? = nil) throws {
        try? FileManager.default.removeItem(at: outputURL)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .m4a)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000,
        ]
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else {
            throw FlowAudioError.writerSetupFailed("Falha ao configurar codec AAC para áudio do sistema.")
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw FlowAudioError.writerSetupFailed(writer.error?.localizedDescription ?? "Erro desconhecido.")
        }

        lock.withLock {
            self.assetWriter = writer
            self.writerInput = input
            self.outputURL = outputURL
            self.hasStartedWriting = false
            self.isStopped = false
            self.onLevel = onLevel
        }
    }

    func setMuted(_ muted: Bool) {
        lock.withLock {
            isMuted = muted
        }
    }

    func append(_ sampleBuffer: CMSampleBuffer) {
        guard CMSampleBufferIsValid(sampleBuffer),
              CMSampleBufferDataIsReady(sampleBuffer),
              CMSampleBufferGetNumSamples(sampleBuffer) > 0 else { return }

        let state = lock.withLock {
            (stopped: isStopped, muted: isMuted, writer: assetWriter, input: writerInput, started: hasStartedWriting, levelCb: onLevel)
        }
        guard !state.stopped else { return }

        if state.muted {
            Self.zeroSampleBuffer(sampleBuffer)
        }

        queue.async { [weak self] in
            guard let self else { return }
            let current = self.lock.withLock {
                (stopped: self.isStopped, writer: self.assetWriter, input: self.writerInput, started: self.hasStartedWriting)
            }
            guard !current.stopped,
                  let writer = current.writer,
                  let input = current.input,
                  writer.status == .writing else {
                return
            }
            if !current.started {
                let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                writer.startSession(atSourceTime: pts)
                self.lock.withLock {
                    self.hasStartedWriting = true
                }
            }
            if input.isReadyForMoreMediaData {
                input.append(sampleBuffer)
            }
        }

        if let levelCb = state.levelCb {
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastLevelReportTime >= 0.08 {
                lastLevelReportTime = now
                levelCb(state.muted ? 0 : Self.computeNormalizedLevel(from: sampleBuffer))
            }
        }
    }

    func finish() async -> URL? {
        let alreadyStopped = lock.withLock { () -> Bool in
            if isStopped { return true }
            isStopped = true
            onLevel = nil
            return false
        }
        if alreadyStopped {
            return lock.withLock { outputURL }
        }

        return await withCheckedContinuation { cont in
            queue.async { [weak self] in
                guard let self else {
                    cont.resume(returning: nil)
                    return
                }
                let state = self.lock.withLock { () -> (AVAssetWriter?, AVAssetWriterInput?, Bool, URL?) in
                    let res = (self.assetWriter, self.writerInput, self.hasStartedWriting, self.outputURL)
                    self.assetWriter = nil
                    self.writerInput = nil
                    return res
                }
                guard let writer = state.0, state.2 else {
                    state.0?.cancelWriting()
                    if let url = state.3 {
                        try? FileManager.default.removeItem(at: url)
                    }
                    cont.resume(returning: nil)
                    return
                }
                state.1?.markAsFinished()
                writer.finishWriting {
                    if writer.status == .completed,
                       let url = state.3,
                       FileManager.default.fileExists(atPath: url.path) {
                        cont.resume(returning: url)
                    } else {
                        if let url = state.3 {
                            try? FileManager.default.removeItem(at: url)
                        }
                        cont.resume(returning: nil)
                    }
                }
            }
        }
    }

    nonisolated private static func zeroSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        if let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
            var totalLength = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(
                blockBuffer,
                atOffset: 0,
                lengthAtOffsetOut: nil,
                totalLengthOut: &totalLength,
                dataPointerOut: &dataPointer
            )
            if status == kCMBlockBufferNoErr, let dataPointer, totalLength > 0 {
                memset(dataPointer, 0, totalLength)
            }
        }
    }

    nonisolated private static func computeNormalizedLevel(from sampleBuffer: CMSampleBuffer) -> Float {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return 0 }
        var totalLength = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(
            blockBuffer,
            atOffset: 0,
            lengthAtOffsetOut: nil,
            totalLengthOut: &totalLength,
            dataPointerOut: &dataPointer
        )
        guard status == kCMBlockBufferNoErr, let dataPointer, totalLength >= 4 else { return 0 }
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc)?.pointee else {
            return 0
        }
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        var sumSquares: Double = 0
        var countSample = 0
        if isFloat && asbd.mBitsPerChannel == 32 {
            let count = totalLength / MemoryLayout<Float>.size
            let floats = dataPointer.withMemoryRebound(to: Float.self, capacity: count) { $0 }
            let step = max(1, count / 256)
            var idx = 0
            while idx < count {
                let s = Double(floats[idx])
                sumSquares += s * s
                countSample += 1
                idx += step
            }
        } else if asbd.mBitsPerChannel == 16 {
            let count = totalLength / MemoryLayout<Int16>.size
            let ints = dataPointer.withMemoryRebound(to: Int16.self, capacity: count) { $0 }
            let step = max(1, count / 256)
            var idx = 0
            while idx < count {
                let s = Double(ints[idx]) / 32768.0
                sumSquares += s * s
                countSample += 1
                idx += step
            }
        } else {
            return 0
        }
        guard countSample > 0 else { return 0 }
        let rms = sqrt(sumSquares / Double(countSample))
        return Float(min(1.0, max(0.0, rms * 4.0)))
    }
}

enum FlowVideoExporter {
    nonisolated static func exportMP4(
        session: RecordedFlowSession,
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig = WebcamConfig(),
        subtitles: [TranscriptSegment],
        includeSubtitles: Bool,
        includeAudio: Bool,
        audioMixConfig: AudioMixConfig? = nil,
        maxWidth: Int,
        fps: Int,
        bitrate: Int? = nil,
        codec: FlowVideoCodec = .h264,
        optimizeForWeb: Bool = true,
        trimRange: ClosedRange<TimeInterval>? = nil,
        keptSegments: [ClosedRange<TimeInterval>]? = nil,
        timelineSegments: [TimelineSegment] = [],
        autoZoomSegments: [AutoZoomSegment] = [],
        playbackSpeed: Double = 1.0,
        destinationURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        guard !session.pageFrames.isEmpty,
              let firstImage = FlowExporter.decodeCGImage(from: session.pageFrames[0].jpegData) else {
            throw FlowExportError.emptySession
        }

        let srcW = firstImage.width
        let srcH = firstImage.height
        let rawW = min(maxWidth, max(320, srcW))
        let targetW = rawW - (rawW % 2)
        let aspect = CGFloat(srcH) / max(1, CGFloat(srcW))
        let rawH = max(240, Int((CGFloat(targetW) * aspect).rounded()))
        let targetH = rawH - (rawH % 2)

        let segments = FlowTimelineMapper.normalizedSegments(
            keptSegments: keptSegments,
            trimRange: trimRange,
            fullDuration: session.duration
        )
        let clipDuration = FlowTimelineMapper.totalOutputDuration(segments: segments, speed: playbackSpeed)
        let frameCount = max(2, Int((clipDuration * Double(fps)).rounded(.up)))
        let frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))

        let tempVideoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("uishot-video-\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: tempVideoURL)

        let writer = try AVAssetWriter(outputURL: tempVideoURL, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = optimizeForWeb
        let baseBitrate = bitrate ?? max(1_800_000, targetW * targetH * 4)
        let effectiveBitrate = Int((Double(baseBitrate) * codec.bitrateFactor).rounded())
        let videoSettings: [String: Any]
        if codec == .hevc {
            videoSettings = [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: targetW,
                AVVideoHeightKey: targetH,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: effectiveBitrate,
                ],
            ]
        } else {
            videoSettings = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: targetW,
                AVVideoHeightKey: targetH,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: effectiveBitrate,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                ],
            ]
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: targetW,
            kCVPixelBufferHeightKey as String: targetH,
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: pixelAttrs
        )
        guard writer.canAdd(input) else {
            throw FlowExportError.destinationFailed
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw FlowExportError.finalizeFailed
        }
        writer.startSession(atSourceTime: .zero)

        let resolvedMix: AudioMixConfig
        if let audioMixConfig {
            resolvedMix = audioMixConfig
        } else {
            resolvedMix = AudioMixConfig(
                includeMic: includeAudio,
                includeSystemAudio: includeAudio,
                micVolume: 1.0,
                systemVolume: 0.85
            )
        }
        let audioSources = resolvedMix.activeSources(
            micURL: session.audioURL,
            systemURL: session.systemAudioURL
        )
        let willMuxAudio = !audioSources.isEmpty

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let drawRect = CGRect(x: 0, y: 0, width: targetW, height: targetH)
        let smoothedCursorTrack = CursorSmoother.buildTrack(
            samples: session.cursorSamples,
            strength: pointerConfig.cursorSmoothing
        )
        var cachedFrameTimestamp: TimeInterval = -1
        var cachedPageImage: CGImage = firstImage
        var cachedCamTimestamp: TimeInterval = -1
        var cachedCamImage: CGImage?

        for idx in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }

            let outT = Double(idx) / Double(fps)
            let t = FlowTimelineMapper.sourceTime(forOutputTime: outT, segments: segments, speed: playbackSpeed)
            if let pageFrame = session.pageFrame(at: t), pageFrame.timestamp != cachedFrameTimestamp {
                if let decoded = FlowExporter.decodeCGImage(from: pageFrame.jpegData) {
                    cachedPageImage = decoded
                    cachedFrameTimestamp = pageFrame.timestamp
                }
            }

            var pixelBufferOpt: CVPixelBuffer?
            let pool = adaptor.pixelBufferPool
            if let pool {
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBufferOpt)
            } else {
                CVPixelBufferCreate(
                    nil,
                    targetW,
                    targetH,
                    kCVPixelFormatType_32ARGB,
                    pixelAttrs as CFDictionary,
                    &pixelBufferOpt
                )
            }
            guard let pixelBuffer = pixelBufferOpt else { continue }

            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            if let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer) {
                let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
                if let ctx = CGContext(
                    data: baseAddr,
                    width: targetW,
                    height: targetH,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                ) {
                    ctx.interpolationQuality = .high
                    let activeSeg = FlowTimelineMapper.segment(at: t, in: timelineSegments)
                    let renderRect = SegmentFrameRenderer.drawBaseAndPointer(
                        in: ctx,
                        outputRect: drawRect,
                        baseImage: cachedPageImage,
                        session: session,
                        timestamp: t,
                        pointerConfig: pointerConfig,
                        segment: activeSeg,
                        autoZoomSegments: autoZoomSegments,
                        smoothedCursorTrack: smoothedCursorTrack
                    )

                    if webcamConfig.isVisible, let camFrame = session.cameraFrame(at: t) {
                        if camFrame.timestamp != cachedCamTimestamp {
                            if let decoded = FlowExporter.decodeCGImage(from: camFrame.jpegData) {
                                if webcamConfig.shape == .cutout && !WebcamPersonSegmenter.hasAlphaChannel(decoded) {
                                    cachedCamImage = WebcamPersonSegmenter.removeBackground(from: decoded) ?? decoded
                                } else {
                                    cachedCamImage = decoded
                                }
                            } else {
                                cachedCamImage = nil
                            }
                            cachedCamTimestamp = camFrame.timestamp
                        }
                        if let camImg = cachedCamImage {
                            WebcamOverlayRenderer.draw(
                                in: ctx,
                                rect: renderRect,
                                image: camImg,
                                config: webcamConfig,
                                borderHex: pointerConfig.hexColor
                            )
                        }
                    }

                    SubtitleOverlayRenderer.drawCaptions(
                        in: ctx,
                        rect: renderRect,
                        segment: activeSeg,
                        subtitles: subtitles,
                        includeSubtitles: includeSubtitles,
                        timestamp: t
                    )
                }
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])

            let pts = CMTimeMultiply(frameDuration, multiplier: Int32(idx))
            adaptor.append(pixelBuffer, withPresentationTime: pts)

            if idx % 5 == 0 || idx == frameCount - 1 {
                let progressMax = willMuxAudio ? 0.85 : 1.0
                onProgress((Double(idx + 1) / Double(frameCount)) * progressMax)
            }
        }

        input.markAsFinished()
        await withCheckedContinuation { cont in
            writer.finishWriting {
                cont.resume()
            }
        }
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: tempVideoURL)
            throw FlowExportError.finalizeFailed
        }

        try? FileManager.default.removeItem(at: destinationURL)
        if willMuxAudio {
            try await muxVideoAndAudio(
                videoURL: tempVideoURL,
                audioSources: audioSources,
                segments: segments,
                playbackSpeed: playbackSpeed,
                codec: codec,
                optimizeForWeb: optimizeForWeb,
                destinationURL: destinationURL
            )
            try? FileManager.default.removeItem(at: tempVideoURL)
        } else {
            try FileManager.default.moveItem(at: tempVideoURL, to: destinationURL)
        }

        onProgress(1.0)
        return destinationURL
    }

    nonisolated private static func muxVideoAndAudio(
        videoURL: URL,
        audioSources: [(url: URL, volume: Float)],
        segments: [ClosedRange<TimeInterval>],
        playbackSpeed: Double,
        codec: FlowVideoCodec,
        optimizeForWeb: Bool,
        destinationURL: URL
    ) async throws {
        let videoAsset = AVURLAsset(url: videoURL)
        let composition = AVMutableComposition()

        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        guard let srcVideo = videoTracks.first,
              let dstVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw FlowExportError.finalizeFailed
        }
        let videoDuration = try await videoAsset.load(.duration)
        try dstVideo.insertTimeRange(CMTimeRange(start: .zero, duration: videoDuration), of: srcVideo, at: .zero)

        let clampedSpeed = max(0.25, min(4.0, playbackSpeed))
        let needsScaling = abs(clampedSpeed - 1.0) > 0.01
        var mixInputParams: [AVMutableAudioMixInputParameters] = []

        for source in audioSources {
            let audioAsset = AVURLAsset(url: source.url)
            guard let audioTracks = try? await audioAsset.loadTracks(withMediaType: .audio),
                  let srcAudio = audioTracks.first,
                  let dstAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                continue
            }
            let audioDuration = (try? await audioAsset.load(.duration)) ?? .zero
            guard CMTimeCompare(audioDuration, .zero) > 0 else { continue }
            var insertCursor = CMTime.zero

            for seg in segments {
                let remainingVideo = CMTimeSubtract(videoDuration, insertCursor)
                guard CMTimeCompare(remainingVideo, .zero) > 0 else { break }

                let segStart = CMTime(seconds: max(0, seg.lowerBound), preferredTimescale: 600)
                let segEnd = CMTime(seconds: max(seg.lowerBound, seg.upperBound), preferredTimescale: 600)
                let available = CMTimeSubtract(audioDuration, segStart)
                guard CMTimeCompare(available, .zero) > 0 else { continue }

                let desiredDur = CMTimeSubtract(segEnd, segStart)
                let clampedSrcDur = CMTimeMinimum(desiredDur, available)
                guard CMTimeCompare(clampedSrcDur, .zero) > 0 else { continue }

                try dstAudio.insertTimeRange(
                    CMTimeRange(start: segStart, duration: clampedSrcDur),
                    of: srcAudio,
                    at: insertCursor
                )

                if needsScaling {
                    let scaledSeconds = clampedSrcDur.seconds / clampedSpeed
                    let scaledDur = CMTime(seconds: max(0.01, scaledSeconds), preferredTimescale: 600)
                    dstAudio.scaleTimeRange(
                        CMTimeRange(start: insertCursor, duration: clampedSrcDur),
                        toDuration: scaledDur
                    )
                    insertCursor = CMTimeAdd(insertCursor, scaledDur)
                } else {
                    insertCursor = CMTimeAdd(insertCursor, clampedSrcDur)
                }
            }

            if CMTimeCompare(insertCursor, videoDuration) > 0 {
                let excess = CMTimeSubtract(insertCursor, videoDuration)
                dstAudio.removeTimeRange(CMTimeRange(start: videoDuration, duration: excess))
            }

            let clampedVolume = max(0.0, min(1.0, source.volume))
            let params = AVMutableAudioMixInputParameters(track: dstAudio)
            params.setVolume(clampedVolume, at: .zero)
            mixInputParams.append(params)
        }

        let exportPresetName = codec == .hevc ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
        guard let exporter = AVAssetExportSession(asset: composition, presetName: exportPresetName) else {
            throw FlowExportError.finalizeFailed
        }
        exporter.shouldOptimizeForNetworkUse = optimizeForWeb
        exporter.outputURL = destinationURL
        exporter.outputFileType = .mp4
        if !mixInputParams.isEmpty {
            let audioMix = AVMutableAudioMix()
            audioMix.inputParameters = mixInputParams
            exporter.audioMix = audioMix
        }

        await withCheckedContinuation { cont in
            exporter.exportAsynchronously {
                cont.resume()
            }
        }
        guard exporter.status == .completed else {
            throw exporter.error ?? FlowExportError.finalizeFailed
        }
    }

    nonisolated static func exportWebcamMP4(
        session: RecordedFlowSession,
        mirrorHorizontally: Bool,
        fps: Int,
        destinationURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        guard !session.cameraFrames.isEmpty,
              let firstImage = FlowExporter.decodeCGImage(from: session.cameraFrames[0].jpegData) else {
            throw FlowExportError.emptySession
        }

        let targetW = max(64, firstImage.width - (firstImage.width % 2))
        let targetH = max(64, firstImage.height - (firstImage.height % 2))
        let totalDuration = max(0.3, session.duration)
        let frameCount = max(2, Int((totalDuration * Double(fps)).rounded(.up)))
        let frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))

        try? FileManager.default.removeItem(at: destinationURL)
        let writer = try AVAssetWriter(outputURL: destinationURL, fileType: .mp4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: targetW,
            AVVideoHeightKey: targetH,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 1_500_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: targetW,
            kCVPixelBufferHeightKey as String: targetH,
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: pixelAttrs
        )
        guard writer.canAdd(input) else {
            throw FlowExportError.destinationFailed
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw FlowExportError.finalizeFailed
        }
        writer.startSession(atSourceTime: .zero)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let drawRect = CGRect(x: 0, y: 0, width: targetW, height: targetH)
        var cachedTimestamp: TimeInterval = -1
        var cachedImage: CGImage?

        for idx in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }

            let t = min(totalDuration, Double(idx) / Double(fps))
            let currentCamImage: CGImage?
            if let camFrame = session.cameraFrame(at: t) {
                if camFrame.timestamp != cachedTimestamp {
                    cachedImage = FlowExporter.decodeCGImage(from: camFrame.jpegData)
                    cachedTimestamp = camFrame.timestamp
                }
                currentCamImage = cachedImage
            } else {
                currentCamImage = nil
            }

            var pixelBufferOpt: CVPixelBuffer?
            if let pool = adaptor.pixelBufferPool {
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBufferOpt)
            } else {
                CVPixelBufferCreate(
                    nil,
                    targetW,
                    targetH,
                    kCVPixelFormatType_32ARGB,
                    pixelAttrs as CFDictionary,
                    &pixelBufferOpt
                )
            }
            guard let pixelBuffer = pixelBufferOpt else { continue }

            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            if let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer) {
                let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
                if let ctx = CGContext(
                    data: baseAddr,
                    width: targetW,
                    height: targetH,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                ) {
                    ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
                    ctx.fill(drawRect)
                    if let img = currentCamImage {
                        ctx.saveGState()
                        ctx.interpolationQuality = .high
                        if mirrorHorizontally {
                            ctx.translateBy(x: drawRect.midX, y: drawRect.midY)
                            ctx.scaleBy(x: -1, y: 1)
                            ctx.translateBy(x: -drawRect.midX, y: -drawRect.midY)
                        }
                        let imgW = CGFloat(max(1, img.width))
                        let imgH = CGFloat(max(1, img.height))
                        let fillScale = max(drawRect.width / imgW, drawRect.height / imgH)
                        let drawW = imgW * fillScale
                        let drawH = imgH * fillScale
                        let imgRect = CGRect(
                            x: drawRect.midX - drawW / 2,
                            y: drawRect.midY - drawH / 2,
                            width: drawW,
                            height: drawH
                        )
                        ctx.draw(img, in: imgRect)
                        ctx.restoreGState()
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])

            let pts = CMTimeMultiply(frameDuration, multiplier: Int32(idx))
            adaptor.append(pixelBuffer, withPresentationTime: pts)

            if idx % 5 == 0 || idx == frameCount - 1 {
                onProgress(Double(idx + 1) / Double(frameCount))
            }
        }

        input.markAsFinished()
        await withCheckedContinuation { cont in
            writer.finishWriting {
                cont.resume()
            }
        }
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: destinationURL)
            throw FlowExportError.finalizeFailed
        }

        onProgress(1.0)
        return destinationURL
    }
}

private struct FlowBundleManifest: Codable, Sendable {
    struct StepItem: Codable, Sendable {
        let index: Int
        let title: String
        let timestampSeconds: Double
        let kind: String
        let url: String
        let selector: String?
        let file: String
    }

    let url: String
    let durationSeconds: Double
    let exportPreset: String
    let fps: Int
    let files: [String]
    let steps: [StepItem]
}

enum FlowProjectBundleExporter {
    nonisolated static func exportZip(
        engine: UishotEngine,
        session: RecordedFlowSession,
        steps: [RecordedFlowStep],
        includePointerInPrints: Bool,
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig,
        transcriptSegments: [TranscriptSegment],
        exportPreset: FlowExportPreset,
        autoZoomSegments: [AutoZoomSegment] = [],
        destinationURL: URL,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> URL {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("uishot-bundle-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        var entries: [FfiZipEntry] = []
        let hasCamera = !session.cameraFrames.isEmpty
        let hasScreen = !session.pageFrames.isEmpty

        // 1. Vídeo limpo da tela (sem webcam e sem legendas queimadas)
        if hasScreen {
            let screenEnd = hasCamera ? 0.65 : 0.80
            let screenURL = stagingDir.appendingPathComponent("tela.mp4")
            onProgress(0.02, "Vídeo da tela")
            _ = try await FlowVideoExporter.exportMP4(
                session: session,
                pointerConfig: pointerConfig,
                webcamConfig: WebcamConfig(isVisible: false),
                subtitles: [],
                includeSubtitles: false,
                includeAudio: false,
                maxWidth: exportPreset.mp4MaxWidth,
                fps: exportPreset.mp4Fps,
                bitrate: exportPreset.mp4Bitrate,
                autoZoomSegments: autoZoomSegments,
                destinationURL: screenURL
            ) { frac in
                onProgress(frac * screenEnd, "Vídeo da tela")
            }
            entries.append(FfiZipEntry(filename: "video/tela.mp4", filePath: screenURL.path))
        }

        // 2. Faixa separada da webcam (sincronizada desde 00:00)
        if hasCamera {
            let camURL = stagingDir.appendingPathComponent("webcam.mp4")
            onProgress(0.66, "Vídeo da webcam")
            _ = try await FlowVideoExporter.exportWebcamMP4(
                session: session,
                mirrorHorizontally: webcamConfig.mirrorHorizontally,
                fps: exportPreset.mp4Fps,
                destinationURL: camURL
            ) { frac in
                onProgress(0.65 + frac * 0.17, "Vídeo da webcam")
            }
            entries.append(FfiZipEntry(filename: "video/webcam.mp4", filePath: camURL.path))
        }

        // 3. Capturas de tela (PNG em resolução original)
        let includedSteps = steps.filter(\.isIncluded)
        var manifestSteps: [FlowBundleManifest.StepItem] = []
        if !includedSteps.isEmpty {
            onProgress(0.82, "Capturas de tela")
            for (idx, step) in includedSteps.enumerated() {
                let slug = FlowExporter.slugify(step.title)
                let filename = String(format: "%02d-%@.png", idx + 1, slug)
                let entryPath = "telas/\(filename)"
                let outURL = stagingDir.appendingPathComponent(filename)
                if (try? FlowExporter.writeStepPNG(
                    step: step,
                    includePointer: includePointerInPrints,
                    pointerConfig: pointerConfig,
                    outputURL: outURL,
                    thumbURL: nil
                )) != nil {
                    entries.append(FfiZipEntry(filename: entryPath, filePath: outURL.path))
                    manifestSteps.append(
                        FlowBundleManifest.StepItem(
                            index: idx + 1,
                            title: step.title,
                            timestampSeconds: (step.timestamp * 100.0).rounded() / 100.0,
                            kind: step.kind.rawValue,
                            url: step.url,
                            selector: step.selector,
                            file: entryPath
                        )
                    )
                }
                let stepFrac = Double(idx + 1) / Double(includedSteps.count)
                onProgress(0.82 + stepFrac * 0.08, "Capturas de tela")
            }
        }

        // 4. Áudio narrado original (.m4a) e áudio do sistema (.m4a)
        if let audioURL = session.audioURL, fm.fileExists(atPath: audioURL.path) {
            entries.append(FfiZipEntry(filename: "audio/narracao.m4a", filePath: audioURL.path))
        }
        if let sysAudioURL = session.systemAudioURL, fm.fileExists(atPath: sysAudioURL.path) {
            entries.append(FfiZipEntry(filename: "audio/sistema.m4a", filePath: sysAudioURL.path))
        }

        // 5. Transcrição e roteiros (.srt, .txt, .md)
        if !transcriptSegments.isEmpty {
            let srtURL = stagingDir.appendingPathComponent("legenda.srt")
            let txtURL = stagingDir.appendingPathComponent("transcricao.txt")
            let mdURL = stagingDir.appendingPathComponent("roteiro-ia.md")

            let srtContent = TranscriptExporter.formatSRT(transcriptSegments)
            let txtContent = TranscriptExporter.formatPlainScript(transcriptSegments)
            var updatedSession = session
            updatedSession.steps = steps
            let mdContent = TranscriptExporter.formatAIAgentScript(session: updatedSession, segments: transcriptSegments)

            try srtContent.write(to: srtURL, atomically: true, encoding: .utf8)
            try txtContent.write(to: txtURL, atomically: true, encoding: .utf8)
            try mdContent.write(to: mdURL, atomically: true, encoding: .utf8)

            entries.append(FfiZipEntry(filename: "transcricao/legenda.srt", filePath: srtURL.path))
            entries.append(FfiZipEntry(filename: "transcricao/transcricao.txt", filePath: txtURL.path))
            entries.append(FfiZipEntry(filename: "transcricao/roteiro-ia.md", filePath: mdURL.path))
        }

        // 6. Manifesto do projeto (projeto.json)
        let manifestURL = stagingDir.appendingPathComponent("projeto.json")
        let allFiles = entries.map(\.filename) + ["projeto.json"]
        let manifest = FlowBundleManifest(
            url: session.baseUrl,
            durationSeconds: (session.duration * 100.0).rounded() / 100.0,
            exportPreset: exportPreset.rawValue,
            fps: exportPreset.mp4Fps,
            files: allFiles,
            steps: manifestSteps
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let manifestData = try encoder.encode(manifest)
        try manifestData.write(to: manifestURL)
        entries.append(FfiZipEntry(filename: "projeto.json", filePath: manifestURL.path))

        // 7. Compactar pacote .ZIP
        onProgress(0.95, "Compactando .ZIP")
        try? fm.removeItem(at: destinationURL)
        _ = try engine.exportZip(entries: entries, destPath: destinationURL.path)
        onProgress(1.0, "Concluído")
        return destinationURL
    }
}
