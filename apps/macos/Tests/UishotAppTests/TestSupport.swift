import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import UishotApp

/// Base para testes que escrevem em disco: cada teste recebe um diretório temporário exclusivo.
class TempDirTestCase: XCTestCase {
    var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("uishot-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        tempDir = base.resolvingSymlinksInPath()
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }
}

enum TestFixtures {
    static let cssSize = CGSize(width: 64, height: 48)
    static let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// JPEG sólido gerado com CoreGraphics/ImageIO, sem depender de display.
    static func makeJPEG(
        width: Int = 64,
        height: Int = 48,
        red: CGFloat = 0.2,
        green: CGFloat = 0.5,
        blue: CGFloat = 0.8
    ) -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            fatalError("Não foi possível criar CGContext de teste")
        }
        ctx.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = ctx.makeImage() else { fatalError("Sem imagem de teste") }

        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            fatalError("Sem destino JPEG de teste")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { fatalError("Falha ao finalizar JPEG de teste") }
        return data as Data
    }

    static func makeStep(
        title: String,
        timestamp: TimeInterval,
        kind: FlowStepKind = .click,
        clickPoint: CGPoint? = CGPoint(x: 20, y: 10),
        isIncluded: Bool = true
    ) -> RecordedFlowStep {
        RecordedFlowStep(
            id: UUID(),
            title: title,
            url: "https://example.com/\(title)",
            timestamp: timestamp,
            kind: kind,
            clickCssPoint: clickPoint,
            selector: "#btn",
            jpegData: makeJPEG(),
            cssSize: cssSize,
            isIncluded: isIncluded
        )
    }

    static func makeSession(
        name: String = "Take de teste",
        startedAt: Date = fixedDate,
        duration: TimeInterval = 1.0,
        audioURL: URL? = nil,
        withCamera: Bool = true,
        steps: [RecordedFlowStep]? = nil
    ) -> RecordedFlowSession {
        RecordedFlowSession(
            name: name,
            startedAt: startedAt,
            duration: duration,
            cssSize: cssSize,
            baseUrl: "https://example.com/app",
            theme: "dark",
            presetId: "desktop-app",
            pageColors: ["#FF6543", "#0A84FF"],
            audioURL: audioURL,
            transcript: [
                TranscriptSegment(startTime: 0.0, endTime: 0.4, text: "Olá"),
                TranscriptSegment(startTime: 0.5, endTime: 0.9, text: "mundo"),
            ],
            pageFrames: [
                RecordedPageFrame(timestamp: 0.0, jpegData: makeJPEG(red: 0.9, green: 0.1, blue: 0.1), cssSize: cssSize),
                RecordedPageFrame(timestamp: 0.5, jpegData: makeJPEG(red: 0.1, green: 0.9, blue: 0.1), cssSize: cssSize),
            ],
            cameraFrames: withCamera
                ? [RecordedCameraFrame(timestamp: 0.0, jpegData: makeJPEG(width: 32, height: 32))]
                : [],
            cursorSamples: [
                RecordedCursorSample(timestamp: 0.0, cssPoint: CGPoint(x: 5, y: 5), isVisible: true, isPressed: false),
                RecordedCursorSample(timestamp: 1.0, cssPoint: CGPoint(x: 55, y: 35), isVisible: true, isPressed: true),
            ],
            clickEvents: [RecordedClickEvent(timestamp: 0.5, cssPoint: CGPoint(x: 30, y: 20))],
            steps: steps ?? [
                makeStep(title: "Início", timestamp: 0, kind: .initial, clickPoint: nil),
                makeStep(title: "Entrar", timestamp: 0.5),
            ]
        )
    }

    static func readPixelSize(ofImageAt url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (w, h)
    }
}

final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Double] = []

    func append(_ value: Double) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }

    var values: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// Executa um script `sh` gravado em disco e devolve o status de saída.
func runShellScript(_ script: String, in directory: URL) throws -> Int32 {
    let scriptURL = directory.appendingPathComponent("script-\(UUID().uuidString).sh")
    try script.write(to: scriptURL, atomically: true, encoding: .utf8)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = [scriptURL.path]
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
}
