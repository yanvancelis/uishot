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
        normalizedCrop: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
        maxWidth: Int = 640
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

        // Preserva proporção ampla (ex: 16:9) aplicando o recorte normalizado (origem top-left -> CIImage bottom-left).
        let clampedX = min(max(0, normalizedCrop.minX), 0.99)
        let clampedY = min(max(0, normalizedCrop.minY), 0.99)
        let clampedW = min(max(0.01, normalizedCrop.width), 1.0 - clampedX)
        let clampedH = min(max(0.01, normalizedCrop.height), 1.0 - clampedY)

        let cropW = inputExtent.width * clampedW
        let cropH = inputExtent.height * clampedH
        let cropX = inputExtent.minX + inputExtent.width * clampedX
        let cropY = inputExtent.minY + (1.0 - (clampedY + clampedH)) * inputExtent.height
        let cropRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)

        let outW = min(CGFloat(maxWidth), max(2, cropW))
        let resizeScale = outW / max(1, cropW)
        let outH = max(2, (cropH * resizeScale).rounded())

        let scaled = blended
            .cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
            .transformed(by: CGAffineTransform(scaleX: resizeScale, y: resizeScale))

        let outputRect = CGRect(x: 0, y: 0, width: outW.rounded(), height: outH)
        guard let cgImage = ciContext.createCGImage(
            scaled,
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

/// Captura frames amplos da webcam (~15 fps, até 640px em proporção nativa 16:9) com suporte a enquadramento automático e remoção de fundo.
final class FlowCameraRecorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private static let fullCrop = CGRect(x: 0, y: 0, width: 1, height: 1)

    private let queue = DispatchQueue(label: "com.yanvancelis.uishot.camera-recorder")
    private let sequenceHandler = VNSequenceRequestHandler()
    private let lock = NSLock()
    private var captureSession: AVCaptureSession?
    private var currentDevice: AVCaptureDevice?
    private var isStopped = false
    private var removeBackground = false
    private var autoFraming = false
    private var usesHardwareCenterStage = false
    private var frameCounter = 0
    private var targetNormCrop = FlowCameraRecorder.fullCrop
    private var smoothedNormCrop = FlowCameraRecorder.fullCrop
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

    func setAutoFraming(_ enabled: Bool) {
        let device: AVCaptureDevice? = lock.withLock {
            autoFraming = enabled
            if !enabled {
                targetNormCrop = Self.fullCrop
            }
            return currentDevice
        }
        let supportsCenterStage = device?.activeFormat.isCenterStageSupported ?? false
        if supportsCenterStage {
            AVCaptureDevice.centerStageControlMode = .cooperative
            AVCaptureDevice.isCenterStageEnabled = enabled
        }
        lock.withLock {
            usesHardwareCenterStage = enabled && supportsCenterStage
            if usesHardwareCenterStage {
                targetNormCrop = Self.fullCrop
            }
        }
    }

    func start(
        deviceId: String,
        removeBackground: Bool = false,
        autoFraming: Bool = false,
        onFrame: @escaping @Sendable (CGImage, Data) -> Void
    ) throws {
        guard let device = CameraDeviceDiscovery.resolveDevice(id: deviceId) else {
            throw FlowCameraError.deviceNotFound
        }

        let session = AVCaptureSession()
        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        } else if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        } else if session.canSetSessionPreset(.medium) {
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

        let supportsCenterStage = device.activeFormat.isCenterStageSupported
        if supportsCenterStage {
            AVCaptureDevice.centerStageControlMode = .cooperative
            AVCaptureDevice.isCenterStageEnabled = autoFraming
        }

        lock.withLock {
            self.captureSession = session
            self.currentDevice = device
            self.isStopped = false
            self.removeBackground = removeBackground
            self.autoFraming = autoFraming
            self.usesHardwareCenterStage = autoFraming && supportsCenterStage
            self.frameCounter = 0
            self.targetNormCrop = Self.fullCrop
            self.smoothedNormCrop = Self.fullCrop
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
            currentDevice = nil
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
        let state = lock.withLock { () -> (callback: (@Sendable (CGImage, Data) -> Void)?, removeBg: Bool, softwareAutoFrame: Bool, counter: Int) in
            if isStopped { return (nil, false, false, 0) }
            if now - lastFrameTime < 0.066 { return (nil, false, false, 0) }
            lastFrameTime = now
            frameCounter += 1
            return (onFrame, removeBackground, autoFraming && !usesHardwareCenterStage, frameCounter)
        }
        guard let callback = state.callback, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        if state.softwareAutoFrame {
            if state.counter % 3 == 1 {
                if let detectedCrop = detectAutoFrameCrop(in: pixelBuffer) {
                    lock.withLock {
                        targetNormCrop = detectedCrop
                    }
                } else {
                    lock.withLock {
                        targetNormCrop = Self.fullCrop
                    }
                }
            }
        } else {
            lock.withLock {
                targetNormCrop = Self.fullCrop
            }
        }

        let activeCrop: CGRect = lock.withLock {
            let alpha: CGFloat = 0.14
            smoothedNormCrop = CGRect(
                x: smoothedNormCrop.minX + (targetNormCrop.minX - smoothedNormCrop.minX) * alpha,
                y: smoothedNormCrop.minY + (targetNormCrop.minY - smoothedNormCrop.minY) * alpha,
                width: smoothedNormCrop.width + (targetNormCrop.width - smoothedNormCrop.width) * alpha,
                height: smoothedNormCrop.height + (targetNormCrop.height - smoothedNormCrop.height) * alpha
            )
            return smoothedNormCrop
        }

        if state.removeBg,
           let (cutoutImage, pngData) = WebcamPersonSegmenter.removeBackground(
               from: pixelBuffer,
               handler: sequenceHandler,
               normalizedCrop: activeCrop,
               maxWidth: 640
           ) {
            callback(cutoutImage, pngData)
            return
        }
        guard let (wideImage, jpegData) = Self.makeWideFrame(from: pixelBuffer, normalizedCrop: activeCrop, maxWidth: 640) else {
            return
        }
        callback(wideImage, jpegData)
    }

    private func detectAutoFrameCrop(in pixelBuffer: CVPixelBuffer) -> CGRect? {
        let request = VNDetectFaceRectanglesRequest()
        do {
            try sequenceHandler.perform([request], on: pixelBuffer, orientation: .up)
        } catch {
            return nil
        }
        guard let faces = request.results, !faces.isEmpty else {
            return nil
        }
        guard let primary = faces.max(by: { ($0.boundingBox.width * $0.boundingBox.height) < ($1.boundingBox.width * $1.boundingBox.height) }) else {
            return nil
        }

        let bbox = primary.boundingBox
        // Vision retorna origem bottom-left; convertemos para top-left normalizado.
        let faceCenterX = bbox.midX
        let faceCenterYTopLeft = 1.0 - bbox.midY
        let faceHeight = max(0.08, bbox.height)

        // Mantém o rosto ocupando ~34% da altura do quadro (folga confortável para cabeça e ombros).
        let desiredCropFrac = min(1.0, max(0.62, faceHeight / 0.34))
        let cropW = desiredCropFrac
        let cropH = desiredCropFrac

        // Posiciona os olhos levemente acima do centro vertical (regra dos terços).
        var cropX = faceCenterX - cropW * 0.5
        var cropY = faceCenterYTopLeft - cropH * 0.40

        cropX = min(max(0, cropX), 1.0 - cropW)
        cropY = min(max(0, cropY), 1.0 - cropH)
        return CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
    }

    nonisolated private static func makeWideFrame(
        from pixelBuffer: CVPixelBuffer,
        normalizedCrop: CGRect,
        maxWidth: Int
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

        let cropped: CGImage
        if normalizedCrop.width < 0.999 || normalizedCrop.height < 0.999 {
            let x = min(max(0, Int((normalizedCrop.minX * CGFloat(srcW)).rounded())), max(0, srcW - 2))
            let y = min(max(0, Int((normalizedCrop.minY * CGFloat(srcH)).rounded())), max(0, srcH - 2))
            let w = min(max(2, Int((normalizedCrop.width * CGFloat(srcW)).rounded())), srcW - x)
            let h = min(max(2, Int((normalizedCrop.height * CGFloat(srcH)).rounded())), srcH - y)
            cropped = fullImage.cropping(to: CGRect(x: x, y: y, width: w, height: h)) ?? fullImage
        } else {
            cropped = fullImage
        }

        let croppedW = CGFloat(cropped.width)
        let croppedH = CGFloat(cropped.height)
        let dstW = min(maxWidth, max(2, cropped.width))
        let dstH = max(2, Int((croppedH * (CGFloat(dstW) / max(1, croppedW))).rounded()))

        guard let dstCtx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        dstCtx.interpolationQuality = .medium
        dstCtx.draw(cropped, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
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
        let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.78]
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
            let imgW = CGFloat(max(1, image.width))
            let imgH = CGFloat(max(1, image.height))
            let drawH = cutoutSize
            let drawW = cutoutSize * (imgW / imgH)
            let edgeInset = max(4.0, minDim * 0.015)
            let isLeft = (config.corner == .bottomLeft || config.corner == .topLeft)
            let originX = isLeft ? (rect.minX + edgeInset) : (rect.maxX - edgeInset - drawW)
            let originY = rect.minY
            let drawRect = CGRect(x: originX, y: originY, width: drawW, height: drawH)

            ctx.saveGState()
            ctx.interpolationQuality = .high
            ctx.setShadow(
                offset: CGSize(width: 0, height: 2),
                blur: 10,
                color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28)
            )

            if config.mirrorHorizontally {
                ctx.translateBy(x: drawRect.midX, y: drawRect.midY)
                ctx.scaleBy(x: -1, y: 1)
                ctx.translateBy(x: -drawRect.midX, y: -drawRect.midY)
            }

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
