import AppKit
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreText
import CoreVideo
import Foundation
import Speech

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

struct TranscriptSegment: Identifiable, Equatable, Sendable {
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
    case emptyAudio
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Permissão de reconhecimento de fala negada. Libere em Ajustes do Sistema, Privacidade e Segurança, Reconhecimento de Fala."
        case .recognizerUnavailable:
            return "Reconhecimento de fala indisponível neste macOS para o idioma selecionado."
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
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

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

    /// Desenha legenda centralizada na parte inferior em coordenadas y-up (NSView, GIF e MP4).
    nonisolated static func draw(in ctx: CGContext, rect: CGRect, text: String) {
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
        let bottomMargin = max(14.0, rect.height * 0.055)
        let pillRect = CGRect(
            x: rect.midX - pillW / 2,
            y: rect.minY + bottomMargin,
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
        ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.07, blue: 0.09, alpha: 0.78))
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
}

enum FlowVideoExporter {
    nonisolated static func exportMP4(
        session: RecordedFlowSession,
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig = WebcamConfig(),
        subtitles: [TranscriptSegment],
        includeSubtitles: Bool,
        includeAudio: Bool,
        maxWidth: Int,
        fps: Int,
        bitrate: Int? = nil,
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

        let totalDuration = max(0.3, session.duration)
        let frameCount = max(2, Int((totalDuration * Double(fps)).rounded(.up)))
        let frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))

        let tempVideoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("uishot-video-\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: tempVideoURL)

        let writer = try AVAssetWriter(outputURL: tempVideoURL, fileType: .mp4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: targetW,
            AVVideoHeightKey: targetH,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate ?? max(1_800_000, targetW * targetH * 4),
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
        var cachedFrameTimestamp: TimeInterval = -1
        var cachedPageImage: CGImage = firstImage
        var cachedCamTimestamp: TimeInterval = -1
        var cachedCamImage: CGImage?

        for idx in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }

            let t = min(totalDuration, Double(idx) / Double(fps))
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
                    ctx.draw(cachedPageImage, in: drawRect)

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
                                rect: drawRect,
                                image: camImg,
                                config: webcamConfig,
                                borderHex: pointerConfig.hexColor
                            )
                        }
                    }

                    let cursor = session.interpolatedCursor(at: t)
                    let ripples = session.activeClickRipples(at: t)
                    PointerOverlayRenderer.draw(
                        in: ctx,
                        rect: drawRect,
                        cssSize: session.cssSize,
                        cssPoint: cursor.isVisible ? cursor.point : nil,
                        isPressed: cursor.isPressed,
                        clickRipples: ripples,
                        config: pointerConfig
                    )

                    if includeSubtitles, let caption = SubtitleOverlayRenderer.activeText(in: subtitles, at: t) {
                        SubtitleOverlayRenderer.draw(in: ctx, rect: drawRect, text: caption)
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])

            let pts = CMTimeMultiply(frameDuration, multiplier: Int32(idx))
            adaptor.append(pixelBuffer, withPresentationTime: pts)

            if idx % 5 == 0 || idx == frameCount - 1 {
                let progressMax = (includeAudio && session.audioURL != nil) ? 0.85 : 1.0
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
        if includeAudio, let audioURL = session.audioURL, FileManager.default.fileExists(atPath: audioURL.path) {
            try await muxVideoAndAudio(videoURL: tempVideoURL, audioURL: audioURL, destinationURL: destinationURL)
            try? FileManager.default.removeItem(at: tempVideoURL)
        } else {
            try FileManager.default.moveItem(at: tempVideoURL, to: destinationURL)
        }

        onProgress(1.0)
        return destinationURL
    }

    nonisolated private static func muxVideoAndAudio(
        videoURL: URL,
        audioURL: URL,
        destinationURL: URL
    ) async throws {
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)
        let composition = AVMutableComposition()

        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        guard let srcVideo = videoTracks.first,
              let dstVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw FlowExportError.finalizeFailed
        }
        let videoDuration = try await videoAsset.load(.duration)
        try dstVideo.insertTimeRange(CMTimeRange(start: .zero, duration: videoDuration), of: srcVideo, at: .zero)

        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        if let srcAudio = audioTracks.first,
           let dstAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let audioDuration = try await audioAsset.load(.duration)
            let clamped = CMTimeMinimum(videoDuration, audioDuration)
            try dstAudio.insertTimeRange(CMTimeRange(start: .zero, duration: clamped), of: srcAudio, at: .zero)
        }

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw FlowExportError.finalizeFailed
        }
        exporter.outputURL = destinationURL
        exporter.outputFileType = .mp4

        await withCheckedContinuation { cont in
            exporter.exportAsynchronously {
                cont.resume()
            }
        }
        guard exporter.status == .completed else {
            throw exporter.error ?? FlowExportError.finalizeFailed
        }
    }
}
