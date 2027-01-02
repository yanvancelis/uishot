import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

struct CameraInputDevice: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}

enum WebcamCorner: String, CaseIterable, Identifiable, Codable, Sendable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .topLeft: return "↖"
        case .topRight: return "↗"
        case .bottomLeft: return "↙"
        case .bottomRight: return "↘"
        }
    }

    var label: String {
        switch self {
        case .topLeft: return "Superior esquerdo"
        case .topRight: return "Superior direito"
        case .bottomLeft: return "Inferior esquerdo"
        case .bottomRight: return "Inferior direito"
        }
    }
}

enum WebcamShape: String, CaseIterable, Identifiable, Codable, Sendable {
    case circle
    case rounded
    case cutout

    var id: String { rawValue }

    var label: String {
        switch self {
        case .circle: return "Círculo"
        case .rounded: return "Borda"
        case .cutout: return "Sem fundo"
        }
    }
}

enum WebcamSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var label: String {
        switch self {
        case .small: return "P"
        case .medium: return "M"
        case .large: return "G"
        }
    }

    var fraction: CGFloat {
        switch self {
        case .small: return 0.16
        case .medium: return 0.21
        case .large: return 0.27
        }
    }

    var cutoutFraction: CGFloat {
        switch self {
        case .small: return 0.22
        case .medium: return 0.28
        case .large: return 0.36
        }
    }
}

struct WebcamConfig: Equatable, Codable, Sendable {
    var isVisible: Bool = true
    var corner: WebcamCorner = .bottomLeft
    var shape: WebcamShape = .circle
    var size: WebcamSize = .medium
    var showColoredBorder: Bool = true
    var mirrorHorizontally: Bool = true
}

struct RecordedCameraFrame: Sendable {
    let timestamp: TimeInterval
    let jpegData: Data
}

enum CameraDeviceDiscovery {
    static func listCameras() -> [CameraInputDevice] {
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external],
            mediaType: .video,
            position: .unspecified
        )
        return session.devices.map { CameraInputDevice(id: $0.uniqueID, name: $0.localizedName) }
    }

    static func resolveDevice(id: String) -> AVCaptureDevice? {
        if id == "default" {
            return AVCaptureDevice.default(for: .video)
        }
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external],
            mediaType: .video,
            position: .unspecified
        )
        return session.devices.first { $0.uniqueID == id } ?? AVCaptureDevice.default(for: .video)
    }
}

enum FlowCameraError: LocalizedError {
    case permissionDenied
    case deviceNotFound
    case setupFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Permissão de câmera negada. Libere em Ajustes do Sistema, Privacidade e Segurança, Câmera."
        case .deviceNotFound:
            return "Nenhuma câmera disponível foi encontrada."
        case .setupFailed(let msg):
            return "Não foi possível iniciar a webcam: \(msg)"
        }
    }
}

/// Remove o fundo da webcam localmente usando Apple Vision (VNGeneratePersonSegmentationRequest).
enum WebcamPersonSegmenter {
    private static let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
    ])

    nonisolated static func hasAlphaChannel(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .premultipliedFirst, .premultipliedLast, .first, .last, .alphaOnly:
            return true
        default:
            return false
        }
    }

    nonisolated static func removeBackground(
        from pixelBuffer: CVPixelBuffer,
        handler: VNSequenceRequestHandler,
        outputSize: Int = 340
    ) -> (CGImage, Data)? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        do {
            try handler.perform([request], on: pixelBuffer, orientation: .up)
        } catch {
            return nil
        }

        guard let maskBuffer = request.results?.first?.pixelBuffer else {
            return nil
        }

        let inputCI = CIImage(cvPixelBuffer: pixelBuffer)
        let inputExtent = inputCI.extent
        guard inputExtent.width > 0, inputExtent.height > 0 else { return nil }

        let rawMask = CIImage(cvPixelBuffer: maskBuffer)
        let maskExtent = rawMask.extent
        guard maskExtent.width > 0, maskExtent.height > 0 else { return nil }

        let scaleX = inputExtent.width / maskExtent.width
        let scaleY = inputExtent.height / maskExtent.height
        let alignedMask = rawMask
            .transformed(by: CGAffineTransform(translationX: -maskExtent.minX, y: -maskExtent.minY))
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            .transformed(by: CGAffineTransform(translationX: inputExtent.minX, y: inputExtent.minY))
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 0.8])
            .cropped(to: inputExtent)

        let blended = inputCI
            .applyingFilter(
                "CIBlendWithMask",
                parameters: [
                    kCIInputBackgroundImageKey: CIImage.empty(),
                    kCIInputMaskImageKey: alignedMask,
                ]
            )
            .cropped(to: inputExtent)

        // Recorte quadrado preservando integralmente a borda inferior (tronco/ombros apoiados na base).
        let side = min(inputExtent.width, inputExtent.height)
        let cropX = inputExtent.minX + (inputExtent.width - side) / 2.0
        let cropRect = CGRect(x: cropX, y: inputExtent.minY, width: side, height: side)
        let targetSide = CGFloat(outputSize)
        let resizeScale = targetSide / side

        let square = blended
            .cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
            .transformed(by: CGAffineTransform(scaleX: resizeScale, y: resizeScale))

        let outputRect = CGRect(x: 0, y: 0, width: targetSide, height: targetSide)
        guard let cgImage = ciContext.createCGImage(
            square,
            from: outputRect,
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        ) else {
            return nil
        }

        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }

        return (cgImage, data as Data)
    }

    nonisolated static func removeBackground(from cgImage: CGImage) -> CGImage? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        guard let maskBuffer = request.results?.first?.pixelBuffer else {
            return nil
        }

        let inputCI = CIImage(cgImage: cgImage)
        let inputExtent = inputCI.extent
        guard inputExtent.width > 0, inputExtent.height > 0 else { return nil }

        let rawMask = CIImage(cvPixelBuffer: maskBuffer)
        let maskExtent = rawMask.extent
        guard maskExtent.width > 0, maskExtent.height > 0 else { return nil }

        let scaleX = inputExtent.width / maskExtent.width
        let scaleY = inputExtent.height / maskExtent.height
        let alignedMask = rawMask
            .transformed(by: CGAffineTransform(translationX: -maskExtent.minX, y: -maskExtent.minY))
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            .transformed(by: CGAffineTransform(translationX: inputExtent.minX, y: inputExtent.minY))
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 0.8])
            .cropped(to: inputExtent)

        let blended = inputCI
            .applyingFilter(
                "CIBlendWithMask",
                parameters: [
                    kCIInputBackgroundImageKey: CIImage.empty(),
                    kCIInputMaskImageKey: alignedMask,
                ]
            )
            .cropped(to: inputExtent)

        return ciContext.createCGImage(
            blended,
            from: inputExtent,
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
    }
}

/// Captura frames da webcam a ~15 fps recortados em quadrado 320x320 (JPEG leve) ou PNG transparente sem fundo.
final class FlowCameraRecorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.yanvancelis.uishot.camera-recorder")
    private let sequenceHandler = VNSequenceRequestHandler()
    private let lock = NSLock()
    private var captureSession: AVCaptureSession?
    private var isStopped = false
    private var removeBackground = false
    private var lastFrameTime: TimeInterval = 0
    private var onFrame: (@Sendable (CGImage, Data) -> Void)?

    static func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { cont in
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    cont.resume(returning: granted)
                }
            }
        default:
            return false
        }
    }

    func setRemoveBackground(_ enabled: Bool) {
        lock.withLock {
            removeBackground = enabled
        }
    }

    func start(
        deviceId: String,
        removeBackground: Bool = false,
        onFrame: @escaping @Sendable (CGImage, Data) -> Void
    ) throws {
        guard let device = CameraDeviceDiscovery.resolveDevice(id: deviceId) else {
            throw FlowCameraError.deviceNotFound
        }

        let session = AVCaptureSession()
        session.beginConfiguration()
        if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
        }

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw FlowCameraError.setupFailed("Falha ao conectar câmera.")
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ]
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            throw FlowCameraError.setupFailed("Falha ao configurar saída de vídeo.")
        }
        session.addOutput(output)
        session.commitConfiguration()

        lock.withLock {
            self.captureSession = session
            self.isStopped = false
            self.removeBackground = removeBackground
            self.lastFrameTime = 0
            self.onFrame = onFrame
        }

        session.startRunning()
    }

    func stop() {
        let session: AVCaptureSession? = lock.withLock {
            if isStopped { return nil }
            isStopped = true
            let s = captureSession
            captureSession = nil
            onFrame = nil
            return s
        }
        session?.stopRunning()
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = ProcessInfo.processInfo.systemUptime
        let (callback, shouldRemoveBg): ((@Sendable (CGImage, Data) -> Void)?, Bool) = lock.withLock {
            if isStopped { return (nil, false) }
            if now - lastFrameTime < 0.066 { return (nil, false) }
            lastFrameTime = now
            return (onFrame, removeBackground)
        }
        guard let callback, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }
        if shouldRemoveBg,
           let (cutoutImage, pngData) = WebcamPersonSegmenter.removeBackground(
               from: pixelBuffer,
               handler: sequenceHandler,
               outputSize: 340
           ) {
            callback(cutoutImage, pngData)
            return
        }
        guard let (squareImage, jpegData) = Self.makeSquareFrame(from: pixelBuffer, size: 320) else {
            return
        }
        callback(squareImage, jpegData)
    }

    nonisolated private static func makeSquareFrame(
        from pixelBuffer: CVPixelBuffer,
        size: Int
    ) -> (CGImage, Data)? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let srcW = CVPixelBufferGetWidth(pixelBuffer)
        let srcH = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard srcW > 0, srcH > 0, let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return nil
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let srcCtx = CGContext(
            data: baseAddr,
            width: srcW,
            height: srcH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ), let fullImage = srcCtx.makeImage() else {
            return nil
        }

        let side = min(srcW, srcH)
        let cropRect = CGRect(
            x: (srcW - side) / 2,
            y: (srcH - side) / 2,
            width: side,
            height: side
        )
        guard let cropped = fullImage.cropping(to: cropRect) else {
            return nil
        }

        guard let dstCtx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        dstCtx.interpolationQuality = .medium
        dstCtx.draw(cropped, in: CGRect(x: 0, y: 0, width: size, height: size))
        guard let resized = dstCtx.makeImage() else { return nil }

        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.72]
        CGImageDestinationAddImage(dest, resized, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }

        return (resized, data as Data)
    }
}

enum WebcamOverlayRenderer {
    /// Desenha bolha PiP da webcam em coordenadas y-up (NSView, GIF e MP4).
    nonisolated static func draw(
        in ctx: CGContext,
        rect: CGRect,
        image: CGImage,
        config: WebcamConfig,
        borderHex: String
    ) {
        guard config.isVisible, rect.width > 120, rect.height > 100 else { return }

        let minDim = min(rect.width, rect.height)

        if config.shape == .cutout {
            let cutoutSize = max(84.0, min(360.0, minDim * config.size.cutoutFraction))
            let edgeInset = max(4.0, minDim * 0.015)
            let isLeft = (config.corner == .bottomLeft || config.corner == .topLeft)
            let originX = isLeft ? (rect.minX + edgeInset) : (rect.maxX - edgeInset - cutoutSize)
            let originY = rect.minY
            let targetRect = CGRect(x: originX, y: originY, width: cutoutSize, height: cutoutSize)

            ctx.saveGState()
            ctx.interpolationQuality = .high
            ctx.setShadow(
                offset: CGSize(width: 0, height: 2),
                blur: 10,
                color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28)
            )

            if config.mirrorHorizontally {
                ctx.translateBy(x: targetRect.midX, y: targetRect.midY)
                ctx.scaleBy(x: -1, y: 1)
                ctx.translateBy(x: -targetRect.midX, y: -targetRect.midY)
            }

            let imgW = CGFloat(max(1, image.width))
            let imgH = CGFloat(max(1, image.height))
            let fillScale = max(targetRect.width / imgW, targetRect.height / imgH)
            let drawW = imgW * fillScale
            let drawH = imgH * fillScale
            let drawRect = CGRect(
                x: targetRect.midX - drawW / 2,
                y: originY,
                width: drawW,
                height: drawH
            )
            ctx.draw(image, in: drawRect)
            ctx.restoreGState()
            return
        }

        let bubbleSize = max(56.0, min(260.0, minDim * config.size.fraction))
        let margin = max(12.0, minDim * 0.036)

        let originX: CGFloat
        let originY: CGFloat
        switch config.corner {
        case .bottomLeft:
            originX = rect.minX + margin
            originY = rect.minY + margin
        case .bottomRight:
            originX = rect.maxX - margin - bubbleSize
            originY = rect.minY + margin
        case .topLeft:
            originX = rect.minX + margin
            originY = rect.maxY - margin - bubbleSize
        case .topRight:
            originX = rect.maxX - margin - bubbleSize
            originY = rect.maxY - margin - bubbleSize
        }

        let bubbleRect = CGRect(x: originX, y: originY, width: bubbleSize, height: bubbleSize)
        let cornerRadius: CGFloat = config.shape == .circle ? (bubbleSize / 2.0) : (bubbleSize * 0.22)
        let clipPath = CGPath(
            roundedRect: bubbleRect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )

        // Sombra externa suave
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -4),
            blur: 14,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.34)
        )
        ctx.addPath(clipPath)
        ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()

        // Frame da câmera com recorte + espelhamento horizontal opcional
        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()
        ctx.interpolationQuality = .high

        if config.mirrorHorizontally {
            ctx.translateBy(x: bubbleRect.midX, y: bubbleRect.midY)
            ctx.scaleBy(x: -1, y: 1)
            ctx.translateBy(x: -bubbleRect.midX, y: -bubbleRect.midY)
        }

        let imgW = CGFloat(max(1, image.width))
        let imgH = CGFloat(max(1, image.height))
        let fillScale = max(bubbleRect.width / imgW, bubbleRect.height / imgH)
        let drawW = imgW * fillScale
        let drawH = imgH * fillScale
        let drawRect = CGRect(
            x: bubbleRect.midX - drawW / 2,
            y: bubbleRect.midY - drawH / 2,
            width: drawW,
            height: drawH
        )
        ctx.draw(image, in: drawRect)
        ctx.restoreGState()

        // Borda nítida (cor da marca ou branca sutil)
        ctx.saveGState()
        ctx.addPath(clipPath)
        let borderColor = config.showColoredBorder
            ? PointerColorUtils.cgColor(from: borderHex, alpha: 0.96)
            : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85)
        ctx.setStrokeColor(borderColor)
        ctx.setLineWidth(max(2.0, bubbleSize * 0.025))
        ctx.strokePath()
        ctx.restoreGState()
    }
}
