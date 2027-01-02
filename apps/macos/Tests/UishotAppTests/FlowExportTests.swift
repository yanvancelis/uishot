import CoreGraphics
import Foundation
import ImageIO
import XCTest

@testable import UishotApp

final class FlowExporterFormattingTests: XCTestCase {
    func testSlugifyRemovesDiacriticsAndPunctuation() {
        XCTAssertEqual(FlowExporter.slugify("Início do Fluxo!"), "inicio-do-fluxo")
        XCTAssertEqual(FlowExporter.slugify("  --Olá,   mundo--  "), "ola-mundo")
        XCTAssertEqual(FlowExporter.slugify("Checkout #2"), "checkout-2")
    }

    func testSlugifyFallbackAndLengthLimit() {
        XCTAssertEqual(FlowExporter.slugify("!!!"), "tela")
        XCTAssertEqual(FlowExporter.slugify(""), "tela")
        XCTAssertLessThanOrEqual(FlowExporter.slugify(String(repeating: "a", count: 200)).count, 40)
    }

    func testDurationAndTimecodeFormatting() {
        XCTAssertEqual(FlowExporter.formatDuration(0), "00:00")
        XCTAssertEqual(FlowExporter.formatDuration(65.9), "01:05")
        XCTAssertEqual(FlowExporter.formatDuration(-4), "00:00")
        XCTAssertEqual(FlowExporter.formatTimecode(0), "00:00.0")
        XCTAssertEqual(FlowExporter.formatTimecode(75.56), "01:15.5")
        XCTAssertEqual(FlowExporter.formatTimecode(-1), "00:00.0")
    }

    func testExportErrorsHaveReadableMessages() {
        let errors: [FlowExportError] = [.emptySession, .destinationFailed, .encodeFailed, .finalizeFailed]
        for error in errors {
            XCTAssertFalse((error.errorDescription ?? "").isEmpty)
        }
    }
}

final class FlowExporterImageTests: TempDirTestCase {
    func testWriteStepPNGProducesImageWithSourceDimensionsAndThumbnail() throws {
        let step = TestFixtures.makeStep(title: "Clique", timestamp: 1)
        let output = tempDir.appendingPathComponent("step.png")
        let thumb = tempDir.appendingPathComponent("step-thumb.jpg")

        let result = try FlowExporter.writeStepPNG(
            step: step,
            includePointer: false,
            pointerConfig: PointerConfig(),
            outputURL: output,
            thumbURL: thumb
        )

        XCTAssertEqual(result.pixelWidth, 64)
        XCTAssertEqual(result.pixelHeight, 48)
        XCTAssertGreaterThan(result.bytesLen, 0)
        XCTAssertEqual(Int(result.bytesLen), try Data(contentsOf: output).count)
        XCTAssertEqual(TestFixtures.readPixelSize(ofImageAt: output)?.width, 64)
        XCTAssertEqual(TestFixtures.readPixelSize(ofImageAt: output)?.height, 48)
        XCTAssertTrue(FileManager.default.fileExists(atPath: thumb.path))

        let header = try Data(contentsOf: output).prefix(8)
        XCTAssertEqual(Array(header), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A], "assinatura PNG")
    }

    func testPointerOverlayChangesPixelsOnlyWhenEnabled() throws {
        let step = TestFixtures.makeStep(title: "Clique", timestamp: 1, clickPoint: CGPoint(x: 32, y: 24))
        func render(includePointer: Bool, style: PointerStyle, name: String) throws -> Data {
            var config = PointerConfig()
            config.style = style
            let url = tempDir.appendingPathComponent(name)
            _ = try FlowExporter.writeStepPNG(
                step: step,
                includePointer: includePointer,
                pointerConfig: config,
                outputURL: url,
                thumbURL: nil
            )
            return try Data(contentsOf: url)
        }

        let plain = try render(includePointer: false, style: .agent, name: "plain.png")
        let withPointer = try render(includePointer: true, style: .agent, name: "pointer.png")
        let hidden = try render(includePointer: true, style: .hidden, name: "hidden.png")

        XCTAssertNotEqual(plain, withPointer)
        XCTAssertEqual(plain, hidden, "estilo oculto não desenha ponteiro")
    }

    func testStepWithoutClickPointIgnoresPointerOverlay() throws {
        let step = TestFixtures.makeStep(title: "Início", timestamp: 0, kind: .initial, clickPoint: nil)
        let a = tempDir.appendingPathComponent("a.png")
        let b = tempDir.appendingPathComponent("b.png")
        _ = try FlowExporter.writeStepPNG(step: step, includePointer: true, pointerConfig: PointerConfig(), outputURL: a, thumbURL: nil)
        _ = try FlowExporter.writeStepPNG(step: step, includePointer: false, pointerConfig: PointerConfig(), outputURL: b, thumbURL: nil)
        XCTAssertEqual(try Data(contentsOf: a), try Data(contentsOf: b))
    }

    func testWriteStepPNGFailsForCorruptImageData() {
        var step = TestFixtures.makeStep(title: "Quebrado", timestamp: 0)
        step.jpegData = Data("isto não é uma imagem".utf8)
        let output = tempDir.appendingPathComponent("broken.png")

        XCTAssertThrowsError(
            try FlowExporter.writeStepPNG(
                step: step,
                includePointer: true,
                pointerConfig: PointerConfig(),
                outputURL: output,
                thumbURL: nil
            )
        ) { error in
            XCTAssertEqual(error as? FlowExportError, .encodeFailed)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testTimelineFrameWithoutPageFramesIsRejected() {
        let session = RecordedFlowSession(
            startedAt: TestFixtures.fixedDate,
            duration: 1,
            cssSize: TestFixtures.cssSize,
            baseUrl: "",
            theme: "light",
            presetId: "x",
            pageColors: [],
            audioURL: nil,
            transcript: [],
            pageFrames: [],
            cameraFrames: [],
            cursorSamples: [],
            clickEvents: [],
            steps: []
        )
        XCTAssertThrowsError(
            try FlowExporter.writeTimelineFramePNG(
                session: session,
                timestamp: 0,
                pointerConfig: PointerConfig(),
                webcamConfig: WebcamConfig(),
                subtitles: [],
                includeSubtitles: false,
                outputURL: tempDir.appendingPathComponent("frame.png"),
                thumbURL: nil
            )
        ) { error in
            XCTAssertEqual(error as? FlowExportError, .emptySession)
        }
    }
}

final class FlowExporterGifTests: TempDirTestCase {
    private func frameCount(ofGifAt url: URL) -> Int? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceGetCount(source)
    }

    private func exportGif(
        session: RecordedFlowSession,
        name: String,
        fps: Int = 12,
        keptSegments: [ClosedRange<TimeInterval>]? = nil,
        speed: Double = 1.0,
        progress: ProgressRecorder = ProgressRecorder()
    ) throws -> URL {
        try FlowExporter.exportGif(
            session: session,
            pointerConfig: PointerConfig(),
            maxWidth: 240,
            fps: fps,
            keptSegments: keptSegments,
            playbackSpeed: speed,
            destinationURL: tempDir.appendingPathComponent(name),
            onProgress: { progress.append($0) }
        )
    }

    func testGifExportWritesValidAnimatedFile() throws {
        let progress = ProgressRecorder()
        let url = try exportGif(session: TestFixtures.makeSession(), name: "clip.gif", progress: progress)

        let header = try Data(contentsOf: url).prefix(6)
        XCTAssertTrue(["GIF87a", "GIF89a"].contains(String(decoding: header, as: UTF8.self)), "assinatura GIF")
        XCTAssertEqual(frameCount(ofGifAt: url), 12, "1s a 12fps")
        XCTAssertEqual(TestFixtures.readPixelSize(ofImageAt: url)?.width, 240)
        XCTAssertEqual(TestFixtures.readPixelSize(ofImageAt: url)?.height, 180)

        let values = progress.values
        XCTAssertFalse(values.isEmpty)
        XCTAssertEqual(values, values.sorted(), "progresso monotônico")
        XCTAssertEqual(try XCTUnwrap(values.last), 1.0, accuracy: 0.0001)
    }

    func testGifFrameCountFollowsSpeedAndKeptSegments() throws {
        let session = TestFixtures.makeSession()

        let faster = try exportGif(session: session, name: "rapido.gif", speed: 2.0)
        XCTAssertEqual(frameCount(ofGifAt: faster), 6, "0.5s de saída a 12fps")

        let trimmed = try exportGif(session: session, name: "recorte.gif", keptSegments: [0...0.5])
        XCTAssertEqual(frameCount(ofGifAt: trimmed), 6)

        let lowFps = try exportGif(session: session, name: "12a.gif", fps: 4)
        XCTAssertEqual(frameCount(ofGifAt: lowFps), 4)
    }

    func testGifExportRejectsSessionWithoutFrames() {
        let empty = RecordedFlowSession(
            startedAt: TestFixtures.fixedDate,
            duration: 1,
            cssSize: TestFixtures.cssSize,
            baseUrl: "",
            theme: "light",
            presetId: "x",
            pageColors: [],
            audioURL: nil,
            transcript: [],
            pageFrames: [],
            cameraFrames: [],
            cursorSamples: [],
            clickEvents: [],
            steps: []
        )
        XCTAssertThrowsError(try exportGif(session: empty, name: "vazio.gif")) { error in
            XCTAssertEqual(error as? FlowExportError, .emptySession)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("vazio.gif").path))
    }
}

final class TranscriptExporterTests: XCTestCase {
    func testSRTTimeFormatting() {
        XCTAssertEqual(TranscriptExporter.formatSRTTime(0), "00:00:00,000")
        XCTAssertEqual(TranscriptExporter.formatSRTTime(3661.5), "01:01:01,500")
        XCTAssertEqual(TranscriptExporter.formatSRTTime(-2), "00:00:00,000")
        XCTAssertEqual(TranscriptExporter.formatSRTTime(59.9996), "00:01:00,000")
    }

    func testSRTDocumentStructure() {
        let segments = [
            TranscriptSegment(startTime: 0, endTime: 1.5, text: "Olá"),
            TranscriptSegment(startTime: 2, endTime: 3.25, text: "mundo"),
        ]
        XCTAssertEqual(
            TranscriptExporter.formatSRT(segments),
            "1\n00:00:00,000 --> 00:00:01,500\nOlá\n\n2\n00:00:02,000 --> 00:00:03,250\nmundo\n"
        )
        XCTAssertEqual(TranscriptExporter.formatSRT([]), "")
    }

    func testPlainScriptTrimsAndDropsEmptySegments() {
        let segments = [
            TranscriptSegment(startTime: 0, endTime: 1, text: "  primeiro "),
            TranscriptSegment(startTime: 1, endTime: 2, text: "   "),
            TranscriptSegment(startTime: 2, endTime: 3, text: "segundo"),
        ]
        XCTAssertEqual(TranscriptExporter.formatPlainScript(segments), "primeiro segundo")
    }

    func testAIAgentScriptAssignsSpeechToTheMatchingStep() {
        let session = TestFixtures.makeSession(duration: 5)
        let segments = [
            TranscriptSegment(startTime: 0.1, endTime: 0.3, text: "Abrindo a página"),
            TranscriptSegment(startTime: 1.0, endTime: 1.4, text: "Clicando em entrar"),
        ]
        let script = TranscriptExporter.formatAIAgentScript(session: session, segments: segments)

        XCTAssertTrue(script.contains("# Roteiro de fluxo (uishot)"))
        XCTAssertTrue(script.contains("URL base: https://example.com/app"))
        XCTAssertTrue(script.contains("Duração: 00:05"))
        XCTAssertTrue(script.contains("- 01. [00:00] Início: \"Abrindo a página\""))
        XCTAssertTrue(script.contains("- 02. [00:00] Entrar: \"Clicando em entrar\""))
        XCTAssertTrue(script.contains("## Texto corrido para geração de voz (TTS)"))
        XCTAssertTrue(script.contains("Abrindo a página Clicando em entrar"))
    }

    func testActiveSubtitleLookup() {
        let segments = [
            TranscriptSegment(startTime: 1, endTime: 2, text: "  legenda  "),
            TranscriptSegment(startTime: 3, endTime: 4, text: "   "),
        ]
        XCTAssertEqual(SubtitleOverlayRenderer.activeText(in: segments, at: 1.5), "legenda")
        XCTAssertNil(SubtitleOverlayRenderer.activeText(in: segments, at: 0.5))
        XCTAssertNil(SubtitleOverlayRenderer.activeText(in: segments, at: 3.5), "legenda vazia não aparece")
    }
}

final class FlowTranscriptErrorTests: XCTestCase {
    func testOnDeviceUnavailableMessageExplainsPrivacyGuarantee() throws {
        let message = try XCTUnwrap(FlowTranscriptError.onDeviceUnavailable.errorDescription)
        XCTAssertTrue(message.contains("nunca envia áudio"))
        XCTAssertTrue(message.contains("Ditado"))
    }

    func testAllTranscriptErrorsHaveMessages() {
        let errors: [FlowTranscriptError] = [
            .permissionDenied, .recognizerUnavailable, .onDeviceUnavailable, .emptyAudio, .failed("x"),
        ]
        for error in errors {
            XCTAssertFalse((error.errorDescription ?? "").isEmpty)
        }
    }
}
