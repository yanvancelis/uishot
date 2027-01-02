import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum PointerStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case agent
    case circle
    case standard
    case hidden

    var id: String { rawValue }

    var label: String {
        switch self {
        case .agent: return "Ponteiro agente"
        case .circle: return "Círculo colorido"
        case .standard: return "Mouse normal"
        case .hidden: return "Oculto"
        }
    }

    var shortLabel: String {
        switch self {
        case .agent: return "Agente"
        case .circle: return "Círculo"
        case .standard: return "Normal"
        case .hidden: return "Oculto"
        }
    }

    var iconName: String {
        switch self {
        case .agent: return "cursorarrow.motionlines"
        case .circle: return "circle.circle"
        case .standard: return "cursorarrow"
        case .hidden: return "eye.slash"
        }
    }
}

enum PointerSize: String, CaseIterable, Identifiable, Codable, Sendable {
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

    var factor: CGFloat {
        switch self {
        case .small: return 0.82
        case .medium: return 1.0
        case .large: return 1.25
        }
    }
}

struct PointerConfig: Equatable, Codable, Sendable {
    var style: PointerStyle = .agent
    var hexColor: String = "#FF6543"
    var badgeText: String = "uishot"
    var size: PointerSize = .medium
    var showClickRipple: Bool = true
    var cursorSmoothing: CursorSmoothingStrength = .medium

    enum CodingKeys: String, CodingKey {
        case style
        case hexColor
        case badgeText
        case size
        case showClickRipple
        case cursorSmoothing
    }

    init(
        style: PointerStyle = .agent,
        hexColor: String = "#FF6543",
        badgeText: String = "uishot",
        size: PointerSize = .medium,
        showClickRipple: Bool = true,
        cursorSmoothing: CursorSmoothingStrength = .medium
    ) {
        self.style = style
        self.hexColor = hexColor
        self.badgeText = badgeText
        self.size = size
        self.showClickRipple = showClickRipple
        self.cursorSmoothing = cursorSmoothing
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.style = (try? c.decode(PointerStyle.self, forKey: .style)) ?? .agent
        self.hexColor = (try? c.decode(String.self, forKey: .hexColor)) ?? "#FF6543"
        self.badgeText = (try? c.decode(String.self, forKey: .badgeText)) ?? "uishot"
        self.size = (try? c.decode(PointerSize.self, forKey: .size)) ?? .medium
        self.showClickRipple = (try? c.decode(Bool.self, forKey: .showClickRipple)) ?? true
        // Projetos antigos sem o campo mantêm interpolação linear exata.
        self.cursorSmoothing = (try? c.decodeIfPresent(CursorSmoothingStrength.self, forKey: .cursorSmoothing)) ?? .off
    }
}

enum PointerColorUtils {
    static let curatedSwatches: [String] = [
        "#FF6543",
        "#0A84FF",
        "#BF5AF2",
        "#32D74B",
        "#FF9F0A",
        "#111827",
    ]

    nonisolated static func normalizeHex(_ raw: String) -> String? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
            .uppercased()
        if cleaned.count == 3 {
            let chars = Array(cleaned)
            let expanded = "\(chars[0])\(chars[0])\(chars[1])\(chars[1])\(chars[2])\(chars[2])"
            if expanded.allSatisfy(\.isHexDigit) {
                return "#\(expanded)"
            }
            return nil
        }
        guard cleaned.count == 6, cleaned.allSatisfy(\.isHexDigit) else { return nil }
        return "#\(cleaned)"
    }

    nonisolated static func rgb(from hex: String) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let normalized = normalizeHex(hex) ?? "#FF6543"
        let digits = normalized.dropFirst()
        guard let value = UInt32(digits, radix: 16) else {
            return (1.0, 101.0 / 255.0, 67.0 / 255.0)
        }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return (r, g, b)
    }

    nonisolated static func cgColor(from hex: String, alpha: CGFloat = 1.0) -> CGColor {
        let (r, g, b) = rgb(from: hex)
        return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    nonisolated static func nsColor(from hex: String, alpha: CGFloat = 1.0) -> NSColor {
        let (r, g, b) = rgb(from: hex)
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    nonisolated static func swiftUIColor(from hex: String, opacity: Double = 1.0) -> Color {
        let (r, g, b) = rgb(from: hex)
        return Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: opacity)
    }

    nonisolated static func hex(from color: Color) -> String {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 1, green: 101.0 / 255.0, blue: 67.0 / 255.0, alpha: 1)
        let r = Int((max(0, min(1, ns.redComponent)) * 255.0).rounded())
        let g = Int((max(0, min(1, ns.greenComponent)) * 255.0).rounded())
        let b = Int((max(0, min(1, ns.blueComponent)) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    nonisolated static func contrastingTextColor(for hex: String) -> CGColor {
        let (r, g, b) = rgb(from: hex)
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        if luminance > 0.62 {
            return CGColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
        }
        return CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    }

    nonisolated private static func colorDistance(_ a: (r: CGFloat, g: CGFloat, b: CGFloat), _ b: (r: CGFloat, g: CGFloat, b: CGFloat)) -> CGFloat {
        let dr = (a.r - b.r) * 255.0
        let dg = (a.g - b.g) * 255.0
        let db = (a.b - b.b) * 255.0
        return sqrt(dr * dr + dg * dg + db * db)
    }

    /// Combina cores de marca extraídas do DOM com quantização dos pixels do preview.
    nonisolated static func extractPrimaryColors(
        from image: CGImage?,
        domColors: [String],
        limit: Int = 6
    ) -> (colors: [String], fromPage: Bool) {
        var picked: [String] = []
        var pickedRgb: [(r: CGFloat, g: CGFloat, b: CGFloat)] = []

        func appendIfDistinct(_ raw: String, minDistance: CGFloat = 42.0) {
            guard picked.count < limit, let norm = normalizeHex(raw) else { return }
            let candidate = rgb(from: norm)
            if pickedRgb.allSatisfy({ colorDistance($0, candidate) >= minDistance }) {
                picked.append(norm)
                pickedRgb.append(candidate)
            }
        }

        for hex in domColors {
            appendIfDistinct(hex)
        }

        if picked.count < limit, let image {
            for hex in extractVibrantPixelColors(from: image, limit: limit) {
                appendIfDistinct(hex)
            }
        }

        let extractedAny = !picked.isEmpty
        for fallback in curatedSwatches {
            appendIfDistinct(fallback, minDistance: 24.0)
        }
        return (picked, extractedAny)
    }

    nonisolated private static func extractVibrantPixelColors(from image: CGImage, limit: Int) -> [String] {
        let sampleSize = 96
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: sampleSize * sampleSize * 4)
        let ok = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ptr = buf.baseAddress,
                  let ctx = CGContext(
                    data: ptr,
                    width: sampleSize,
                    height: sampleSize,
                    bitsPerComponent: 8,
                    bytesPerRow: sampleSize * 4,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))
            return true
        }
        guard ok else { return [] }

        struct Bucket {
            var count: Double = 0
            var rSum: Double = 0
            var gSum: Double = 0
            var bSum: Double = 0
            var satSum: Double = 0
        }

        var buckets: [Int: Bucket] = [:]
        let total = sampleSize * sampleSize
        for i in 0..<total {
            let off = i * 4
            let a = Double(pixels[off + 3]) / 255.0
            if a < 0.7 { continue }
            let r = Double(pixels[off]) / 255.0
            let g = Double(pixels[off + 1]) / 255.0
            let b = Double(pixels[off + 2]) / 255.0

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let sat = maxC > 0.001 ? delta / maxC : 0.0
            if sat < 0.22 || lum < 0.12 || lum > 0.90 { continue }

            let rq = min(15, Int(r * 16.0))
            let gq = min(15, Int(g * 16.0))
            let bq = min(15, Int(b * 16.0))
            let key = (rq << 8) | (gq << 4) | bq

            var bucket = buckets[key] ?? Bucket()
            bucket.count += 1
            bucket.rSum += r
            bucket.gSum += g
            bucket.bSum += b
            bucket.satSum += sat
            buckets[key] = bucket
        }

        let ranked = buckets.values
            .filter { $0.count >= 4 }
            .map { b -> (hex: String, score: Double) in
                let r = b.rSum / b.count
                let g = b.gSum / b.count
                let bl = b.bSum / b.count
                let avgSat = b.satSum / b.count
                let score = sqrt(b.count) * pow(avgSat, 1.8)
                let hex = String(
                    format: "#%02X%02X%02X",
                    Int((r * 255.0).rounded()),
                    Int((g * 255.0).rounded()),
                    Int((bl * 255.0).rounded())
                )
                return (hex, score)
            }
            .sorted { $0.score > $1.score }

        return ranked.prefix(limit * 3).map(\.hex)
    }
}

struct RecordedPageFrame: Sendable {
    let timestamp: TimeInterval
    let jpegData: Data
    let cssSize: CGSize
}

struct RecordedCursorSample: Sendable {
    let timestamp: TimeInterval
    let cssPoint: CGPoint
    let isVisible: Bool
    let isPressed: Bool
}

struct RecordedClickEvent: Sendable {
    let timestamp: TimeInterval
    let cssPoint: CGPoint
}

enum FlowStepKind: String, Codable, Sendable {
    case initial
    case click
    case navigation
    case manual

    var label: String {
        switch self {
        case .initial: return "Início"
        case .click: return "Clique"
        case .navigation: return "Navegação"
        case .manual: return "Marcada"
        }
    }

    var iconName: String {
        switch self {
        case .initial: return "flag"
        case .click: return "cursorarrow.click"
        case .navigation: return "arrow.right.circle"
        case .manual: return "bookmark"
        }
    }
}

struct RecordedFlowStep: Identifiable, Sendable {
    let id: UUID
    var title: String
    var url: String
    let timestamp: TimeInterval
    let kind: FlowStepKind
    let clickCssPoint: CGPoint?
    var selector: String?
    var jpegData: Data
    let cssSize: CGSize
    var isIncluded: Bool
}

struct RecordedFlowSession: Sendable {
    let id: UUID
    var name: String
    var projectFolderURL: URL?
    let startedAt: Date
    let duration: TimeInterval
    let cssSize: CGSize
    let baseUrl: String
    let theme: String
    let presetId: String
    let pageColors: [String]
    var audioURL: URL?
    var systemAudioURL: URL?
    var transcript: [TranscriptSegment]
    let pageFrames: [RecordedPageFrame]
    let cameraFrames: [RecordedCameraFrame]
    let cursorSamples: [RecordedCursorSample]
    let clickEvents: [RecordedClickEvent]
    var steps: [RecordedFlowStep]

    var hasAnyAudio: Bool {
        audioURL != nil || systemAudioURL != nil
    }

    init(
        id: UUID = UUID(),
        name: String = "Take",
        projectFolderURL: URL? = nil,
        startedAt: Date,
        duration: TimeInterval,
        cssSize: CGSize,
        baseUrl: String,
        theme: String,
        presetId: String,
        pageColors: [String],
        audioURL: URL?,
        systemAudioURL: URL? = nil,
        transcript: [TranscriptSegment],
        pageFrames: [RecordedPageFrame],
        cameraFrames: [RecordedCameraFrame],
        cursorSamples: [RecordedCursorSample],
        clickEvents: [RecordedClickEvent],
        steps: [RecordedFlowStep]
    ) {
        self.id = id
        self.name = name
        self.projectFolderURL = projectFolderURL
        self.startedAt = startedAt
        self.duration = duration
        self.cssSize = cssSize
        self.baseUrl = baseUrl
        self.theme = theme
        self.presetId = presetId
        self.pageColors = pageColors
        self.audioURL = audioURL
        self.systemAudioURL = systemAudioURL
        self.transcript = transcript
        self.pageFrames = pageFrames
        self.cameraFrames = cameraFrames
        self.cursorSamples = cursorSamples
        self.clickEvents = clickEvents
        self.steps = steps
    }

    nonisolated func cameraFrame(at timestamp: TimeInterval) -> RecordedCameraFrame? {
        guard !cameraFrames.isEmpty else { return nil }
        var low = 0
        var high = cameraFrames.count - 1
        var best = 0
        while low <= high {
            let mid = (low + high) / 2
            if cameraFrames[mid].timestamp <= timestamp {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        let candidate = cameraFrames[best]
        guard abs(timestamp - candidate.timestamp) <= 0.8 else { return nil }
        return candidate
    }

    nonisolated func pageFrame(at timestamp: TimeInterval) -> RecordedPageFrame? {
        guard !pageFrames.isEmpty else { return nil }
        var low = 0
        var high = pageFrames.count - 1
        var best = 0
        while low <= high {
            let mid = (low + high) / 2
            if pageFrames[mid].timestamp <= timestamp {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return pageFrames[best]
    }

    nonisolated func interpolatedCursor(at timestamp: TimeInterval) -> (point: CGPoint, isVisible: Bool, isPressed: Bool) {
        CursorSmoother.linearSample(
            at: timestamp,
            in: cursorSamples,
            fallbackCenter: CGPoint(x: cssSize.width * 0.5, y: cssSize.height * 0.5)
        )
    }

    nonisolated func interpolatedCursor(
        at timestamp: TimeInterval,
        smoothing: CursorSmoothingStrength,
        cachedTrack: SmoothedCursorTrack? = nil
    ) -> (point: CGPoint, isVisible: Bool, isPressed: Bool) {
        let fallback = CGPoint(x: cssSize.width * 0.5, y: cssSize.height * 0.5)
        if smoothing == .off {
            return CursorSmoother.linearSample(at: timestamp, in: cursorSamples, fallbackCenter: fallback)
        }
        if let cachedTrack, cachedTrack.strength == smoothing {
            return cachedTrack.sample(at: timestamp, fallbackCenter: fallback)
        }
        return CursorSmoother.sample(
            at: timestamp,
            samples: cursorSamples,
            strength: smoothing,
            fallbackCenter: fallback
        )
    }

    nonisolated func activeClickRipples(at timestamp: TimeInterval, duration rippleDuration: TimeInterval = 0.45) -> [(point: CGPoint, progress: CGFloat)] {
        clickEvents.compactMap { evt in
            let elapsed = timestamp - evt.timestamp
            guard elapsed >= 0 && elapsed <= rippleDuration else { return nil }
            return (evt.cssPoint, CGFloat(elapsed / rippleDuration))
        }
    }
}

enum PointerOverlayRenderer {
    /// Desenha ondas de clique e ponteiro vetorial em coordenadas y-up (NSView e CGContext offscreen).
    nonisolated static func draw(
        in ctx: CGContext,
        rect: CGRect,
        cssSize: CGSize,
        cssPoint: CGPoint?,
        isPressed: Bool,
        clickRipples: [(point: CGPoint, progress: CGFloat)],
        config: PointerConfig
    ) {
        guard config.style != .hidden else { return }
        guard cssSize.width > 0, cssSize.height > 0, rect.width > 0, rect.height > 0 else { return }

        let scaleX = rect.width / cssSize.width
        let scaleY = rect.height / cssSize.height
        let visualScale = max(0.55, min(1.8, rect.width / 820.0)) * config.size.factor

        func toViewPoint(_ css: CGPoint) -> CGPoint {
            let x = rect.minX + css.x * scaleX
            let y = rect.maxY - css.y * scaleY
            return CGPoint(x: x, y: y)
        }

        // Efeito de onda (ripple) nos cliques
        if config.showClickRipple {
            for ripple in clickRipples {
                let p = max(0, min(1, ripple.progress))
                let eased = 1.0 - pow(1.0 - p, 3.0)
                let center = toViewPoint(ripple.point)
                let radius = (8.0 + 30.0 * eased) * visualScale
                let alpha = (1.0 - p) * 0.65
                let strokeColor = PointerColorUtils.cgColor(from: config.hexColor, alpha: alpha)
                let fillColor = PointerColorUtils.cgColor(from: config.hexColor, alpha: alpha * 0.22)

                ctx.saveGState()
                ctx.setFillColor(fillColor)
                ctx.setStrokeColor(strokeColor)
                ctx.setLineWidth(max(1.2, 2.2 * visualScale * (1.0 - p * 0.4)))
                let circleRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                ctx.addEllipse(in: circleRect)
                ctx.drawPath(using: .fillStroke)
                ctx.restoreGState()
            }
        }

        guard let cssPoint else { return }
        let tip = toViewPoint(cssPoint)
        let pressScale: CGFloat = isPressed ? 0.88 : 1.0
        let s = visualScale * pressScale

        switch config.style {
        case .hidden:
            return

        case .circle:
            drawCirclePointer(in: ctx, at: tip, scale: s, hexColor: config.hexColor)

        case .standard:
            drawStandardArrow(in: ctx, at: tip, scale: s)

        case .agent:
            drawAgentPointer(
                in: ctx,
                at: tip,
                scale: s,
                hexColor: config.hexColor,
                badgeText: config.badgeText
            )
        }
    }

    nonisolated private static func drawCirclePointer(
        in ctx: CGContext,
        at center: CGPoint,
        scale s: CGFloat,
        hexColor: String
    ) {
        let radius = 14.0 * s
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -2.0 * s),
            blur: 8.0 * s,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.22)
        )
        // Halo branco externo para contraste em qualquer fundo
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9))
        ctx.setLineWidth(max(1.5, 3.0 * s))
        ctx.addEllipse(in: rect)
        ctx.strokePath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setFillColor(PointerColorUtils.cgColor(from: hexColor, alpha: 0.34))
        ctx.setStrokeColor(PointerColorUtils.cgColor(from: hexColor, alpha: 0.95))
        ctx.setLineWidth(max(1.2, 2.0 * s))
        ctx.addEllipse(in: rect)
        ctx.drawPath(using: .fillStroke)

        // Ponto central discreto
        let dotR = 2.6 * s
        ctx.setFillColor(PointerColorUtils.cgColor(from: hexColor, alpha: 1.0))
        ctx.addEllipse(in: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))
        ctx.fillPath()
        ctx.restoreGState()
    }

    nonisolated private static func drawStandardArrow(
        in ctx: CGContext,
        at tip: CGPoint,
        scale s: CGFloat
    ) {
        let path = CGMutablePath()
        path.move(to: tip)
        path.addLine(to: CGPoint(x: tip.x, y: tip.y - 22.0 * s))
        path.addLine(to: CGPoint(x: tip.x + 5.6 * s, y: tip.y - 16.8 * s))
        path.addLine(to: CGPoint(x: tip.x + 9.4 * s, y: tip.y - 24.4 * s))
        path.addLine(to: CGPoint(x: tip.x + 12.6 * s, y: tip.y - 22.8 * s))
        path.addLine(to: CGPoint(x: tip.x + 8.9 * s, y: tip.y - 15.2 * s))
        path.addLine(to: CGPoint(x: tip.x + 15.8 * s, y: tip.y - 15.0 * s))
        path.closeSubpath()

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -2.0 * s),
            blur: 5.5 * s,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.35)
        )
        ctx.addPath(path)
        ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.08, blue: 0.09, alpha: 1.0))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.setLineWidth(max(1.2, 1.8 * s))
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    nonisolated private static func drawAgentPointer(
        in ctx: CGContext,
        at tip: CGPoint,
        scale s: CGFloat,
        hexColor: String,
        badgeText: String
    ) {
        let brandFill = PointerColorUtils.cgColor(from: hexColor, alpha: 1.0)

        // Seta estilizada estilo agente / multiplayer (apontada para o ponto exato do clique)
        let dart = CGMutablePath()
        dart.move(to: tip)
        dart.addLine(to: CGPoint(x: tip.x + 4.8 * s, y: tip.y - 21.0 * s))
        dart.addLine(to: CGPoint(x: tip.x + 9.4 * s, y: tip.y - 13.4 * s))
        dart.addLine(to: CGPoint(x: tip.x + 18.8 * s, y: tip.y - 10.6 * s))
        dart.closeSubpath()

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -2.2 * s),
            blur: 6.5 * s,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28)
        )
        ctx.addPath(dart)
        ctx.setFillColor(brandFill)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(dart)
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.96))
        ctx.setLineWidth(max(1.2, 1.7 * s))
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()

        let trimmed = badgeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let fontSize = max(9.5, 11.5 * s)
        let font = CTFontCreateWithName("SFProText-Semibold" as CFString, fontSize, nil)
        let textColor = PointerColorUtils.contrastingTextColor(for: hexColor)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor,
        ]
        let attrStr = NSAttributedString(string: trimmed, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)

        let padX = 9.0 * s
        let pillH = 22.0 * s
        let pillW = max(pillH, bounds.width + padX * 2)
        let pillRect = CGRect(
            x: tip.x + 14.0 * s,
            y: tip.y - 16.0 * s - pillH,
            width: pillW,
            height: pillH
        )
        let pillPath = CGPath(
            roundedRect: pillRect,
            cornerWidth: pillH * 0.5,
            cornerHeight: pillH * 0.5,
            transform: nil
        )

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -2.0 * s),
            blur: 7.0 * s,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.25)
        )
        ctx.addPath(pillPath)
        ctx.setFillColor(brandFill)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85))
        ctx.setLineWidth(max(0.8, 1.1 * s))
        ctx.strokePath()

        ctx.textMatrix = .identity
        let textX = pillRect.midX - bounds.midX
        let textY = pillRect.midY - bounds.midY
        ctx.textPosition = CGPoint(x: textX, y: textY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}

enum RecordingQuality: String, CaseIterable, Identifiable, Sendable {
    case web
    case high
    case ultra

    var id: String { rawValue }

    var label: String {
        switch self {
        case .web: return "Web"
        case .high: return "Alta"
        case .ultra: return "Ultra"
        }
    }

    var scale: Double {
        switch self {
        case .web: return 1.0
        case .high, .ultra: return 2.0
        }
    }

    var jpegQuality: UInt8 {
        switch self {
        case .web: return 82
        case .high: return 90
        case .ultra: return 95
        }
    }

    var targetFps: Int {
        switch self {
        case .web: return 15
        case .high: return 20
        case .ultra: return 30
        }
    }

    var minFrameInterval: TimeInterval {
        switch self {
        case .web: return 0.066
        case .high: return 0.05
        case .ultra: return 0.033
        }
    }

    var maxBufferedFrames: Int {
        switch self {
        case .web: return 600
        case .high: return 750
        case .ultra: return 900
        }
    }

    var tooltip: String {
        switch self {
        case .web: return "1x · 15 fps · Leve e otimizado para sites, docs e PRs."
        case .high: return "2x Retina · 20 fps · Alta nitidez para demos e portfólio."
        case .ultra: return "2x Retina · 30 fps · Qualidade máxima para apresentações e vídeo."
        }
    }

    var defaultExportPreset: FlowExportPreset {
        switch self {
        case .web: return .web
        case .high: return .retina
        case .ultra: return .ultra
        }
    }
}

enum FlowVideoCodec: String, CaseIterable, Identifiable, Codable, Sendable {
    case h264
    case hevc

    var id: String { rawValue }

    var label: String {
        switch self {
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        }
    }

    var shortLabel: String {
        switch self {
        case .h264: return "H.264"
        case .hevc: return "HEVC (-35%)"
        }
    }

    var subtitle: String {
        switch self {
        case .h264: return "Máxima compatibilidade em navegadores e apps"
        case .hevc: return "Arquivos menores com nitidez equivalente"
        }
    }

    var bitrateFactor: Double {
        switch self {
        case .h264: return 1.0
        case .hevc: return 0.65
        }
    }
}

struct FlowExportOptions: Equatable, Sendable {
    var codec: FlowVideoCodec = .h264
    var optimizeForWeb: Bool = true
    var customMaxWidth: Int? = nil
    var customFps: Int? = nil
}

enum FlowExportPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case web
    case social
    case retina
    case youtube
    case ultra

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        self = FlowExportPreset(rawValue: raw) ?? .retina
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var label: String {
        switch self {
        case .web: return "Página web"
        case .social: return "Chat e redes"
        case .retina: return "Normal"
        case .youtube: return "YouTube"
        case .ultra: return "Máxima"
        }
    }

    var iconName: String {
        switch self {
        case .web: return "globe"
        case .social: return "paperplane"
        case .retina: return "sparkles"
        case .youtube: return "play.rectangle"
        case .ultra: return "crown"
        }
    }

    var badgeText: String {
        switch self {
        case .web: return "Mais leve"
        case .social: return "Compacto"
        case .retina: return "Padrão"
        case .youtube: return "2K · 30 fps"
        case .ultra: return "4K · Edição"
        }
    }

    var mp4MaxWidth: Int {
        switch self {
        case .web: return 1080
        case .social: return 1280
        case .retina: return 1920
        case .youtube: return 2560
        case .ultra: return 3840
        }
    }

    var mp4Fps: Int {
        switch self {
        case .web: return 20
        case .social: return 24
        case .retina: return 24
        case .youtube: return 30
        case .ultra: return 30
        }
    }

    var mp4Bitrate: Int {
        switch self {
        case .web: return 1_100_000
        case .social: return 2_400_000
        case .retina: return 4_800_000
        case .youtube: return 10_000_000
        case .ultra: return 16_000_000
        }
    }

    var gifMaxWidth: Int {
        switch self {
        case .web: return 720
        case .social: return 840
        case .retina: return 960
        case .youtube: return 1280
        case .ultra: return 1440
        }
    }

    var gifFps: Int {
        switch self {
        case .web: return 12
        case .social: return 15
        case .retina: return 15
        case .youtube: return 20
        case .ultra: return 20
        }
    }

    var defaultOptimizeForWeb: Bool {
        self != .ultra
    }

    var tooltip: String {
        switch self {
        case .web: return "Ideal para landing pages e docs: até 1080px, bitrate leve e carregamento rápido."
        case .social: return "Bom para Slack, WhatsApp, PRs e redes sociais: compacto e nítido."
        case .retina: return "Equilíbrio entre definição e tamanho para uso geral e apresentações."
        case .youtube: return "Até 2K a 30 fps com bitrate alto, pronto para upload no YouTube e Vimeo."
        case .ultra: return "Até 4K a 30 fps para arquivamento ou edição em outro programa."
        }
    }
}

enum GifResolution: Int, CaseIterable, Identifiable, Sendable {
    case w720 = 720
    case w960 = 960
    case w1280 = 1280

    var id: Int { rawValue }
    var label: String { "\(rawValue)px" }
}

enum GifFrameRate: Int, CaseIterable, Identifiable, Sendable {
    case fps12 = 12
    case fps15 = 15
    case fps20 = 20

    var id: Int { rawValue }
    var label: String { "\(rawValue) fps" }
}

struct NormalizedCropRect: Equatable, Codable, Sendable {
    var x: Double = 0
    var y: Double = 0
    var width: Double = 1
    var height: Double = 1

    static let full = NormalizedCropRect(x: 0, y: 0, width: 1, height: 1)

    var isCropped: Bool {
        x > 0.005 || y > 0.005 || width < 0.995 || height < 0.995
    }

    var clamped: NormalizedCropRect {
        let minSize = 0.2
        let w = max(minSize, min(1.0, width))
        let h = max(minSize, min(1.0, height))
        let cx = max(0.0, min(1.0 - w, x))
        let cy = max(0.0, min(1.0 - h, y))
        return NormalizedCropRect(x: cx, y: cy, width: w, height: h)
    }

    var cgRect: CGRect {
        let c = clamped
        return CGRect(x: c.x, y: c.y, width: c.width, height: c.height)
    }
}

enum SegmentCaptionPosition: String, CaseIterable, Identifiable, Codable, Sendable {
    case bottom
    case center
    case top

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bottom: return "Inferior"
        case .center: return "Centro"
        case .top: return "Superior"
        }
    }
}

struct TimelineSegment: Identifiable, Equatable, Sendable {
    let id: UUID
    var start: TimeInterval
    var end: TimeInterval
    var isRemoved: Bool = false
    var crop: NormalizedCropRect = .full
    var zoomScale: Double = 1.0
    var zoomFocusX: Double = 0.5
    var zoomFocusY: Double = 0.5
    var captionText: String = ""
    var captionPosition: SegmentCaptionPosition = .bottom

    var duration: TimeInterval { max(0, end - start) }

    var hasVisualEdits: Bool {
        crop.isCropped || zoomScale > 1.01 || !captionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func copyVisualProperties(from other: TimelineSegment) -> TimelineSegment {
        var copy = self
        copy.crop = other.crop
        copy.zoomScale = other.zoomScale
        copy.zoomFocusX = other.zoomFocusX
        copy.zoomFocusY = other.zoomFocusY
        copy.captionText = other.captionText
        copy.captionPosition = other.captionPosition
        return copy
    }
}

enum SegmentFrameRenderer {
    nonisolated static func visibleNormalizedRect(
        for segment: TimelineSegment?,
        autoZoomSegments: [AutoZoomSegment] = [],
        at timestamp: TimeInterval = 0,
        ignoreCropAndZoom: Bool = false
    ) -> CGRect {
        guard !ignoreCropAndZoom else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let base = segment?.crop.cgRect ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let manualZoom = segment.map { max(1.0, min(3.0, $0.zoomScale)) } ?? 1.0

        let effectiveZoom: Double
        let focusX: Double
        let focusY: Double
        if manualZoom > 1.01, let segment {
            // Zoom manual do trecho sempre tem prioridade sobre sugestões automáticas.
            effectiveZoom = manualZoom
            focusX = segment.zoomFocusX
            focusY = segment.zoomFocusY
        } else if let auto = AutoZoomEvaluator.evaluate(at: timestamp, segments: autoZoomSegments),
                  auto.zoomScale > 1.01 {
            effectiveZoom = auto.zoomScale
            focusX = auto.focusX
            focusY = auto.focusY
        } else {
            return base
        }

        let visW = max(0.08, base.width / effectiveZoom)
        let visH = max(0.08, base.height / effectiveZoom)
        let fx = max(0.0, min(1.0, focusX))
        let fy = max(0.0, min(1.0, focusY))
        let desiredMinX = fx - visW / 2
        let desiredMinY = fy - visH / 2
        let clampedX = max(base.minX, min(base.maxX - visW, desiredMinX))
        let clampedY = max(base.minY, min(base.maxY - visH, desiredMinY))
        return CGRect(x: clampedX, y: clampedY, width: visW, height: visH)
    }

    @discardableResult
    nonisolated static func drawBaseAndPointer(
        in ctx: CGContext,
        outputRect: CGRect,
        baseImage: CGImage,
        session: RecordedFlowSession,
        timestamp: TimeInterval,
        pointerConfig: PointerConfig,
        segment: TimelineSegment?,
        autoZoomSegments: [AutoZoomSegment] = [],
        smoothedCursorTrack: SmoothedCursorTrack? = nil,
        ignoreCropAndZoom: Bool = false
    ) -> CGRect {
        let visNorm = visibleNormalizedRect(
            for: segment,
            autoZoomSegments: autoZoomSegments,
            at: timestamp,
            ignoreCropAndZoom: ignoreCropAndZoom
        )
        let isFull = visNorm.minX <= 0.002 && visNorm.minY <= 0.002 && visNorm.width >= 0.996 && visNorm.height >= 0.996

        let renderRect: CGRect
        let imageToDraw: CGImage

        if isFull {
            renderRect = outputRect
            imageToDraw = baseImage
        } else {
            let imgW = CGFloat(max(1, baseImage.width))
            let imgH = CGFloat(max(1, baseImage.height))
            let pxX = max(0, min(imgW - 2, (visNorm.minX * imgW).rounded()))
            let pxY = max(0, min(imgH - 2, (visNorm.minY * imgH).rounded()))
            let pxW = max(2, min(imgW - pxX, (visNorm.width * imgW).rounded()))
            let pxH = max(2, min(imgH - pxY, (visNorm.height * imgH).rounded()))
            let pixelCrop = CGRect(x: pxX, y: pxY, width: pxW, height: pxH)
            imageToDraw = baseImage.cropping(to: pixelCrop) ?? baseImage

            // Fundo escuro discreto caso a proporção recortada difira do viewport.
            ctx.saveGState()
            ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.055, blue: 0.07, alpha: 1.0))
            ctx.fill(outputRect)
            ctx.restoreGState()

            let cropW = CGFloat(max(1, imageToDraw.width))
            let cropH = CGFloat(max(1, imageToDraw.height))
            let fitScale = min(outputRect.width / cropW, outputRect.height / cropH)
            let fitW = cropW * fitScale
            let fitH = cropH * fitScale
            renderRect = CGRect(
                x: outputRect.midX - fitW / 2,
                y: outputRect.midY - fitH / 2,
                width: fitW,
                height: fitH
            )
        }

        ctx.saveGState()
        ctx.addRect(renderRect)
        ctx.clip()
        ctx.draw(imageToDraw, in: renderRect)

        let cursor = session.interpolatedCursor(
            at: timestamp,
            smoothing: pointerConfig.cursorSmoothing,
            cachedTrack: smoothedCursorTrack
        )
        let ripples = session.activeClickRipples(at: timestamp)
        if isFull {
            PointerOverlayRenderer.draw(
                in: ctx,
                rect: renderRect,
                cssSize: session.cssSize,
                cssPoint: cursor.isVisible ? cursor.point : nil,
                isPressed: cursor.isPressed,
                clickRipples: ripples,
                config: pointerConfig
            )
        } else {
            let cssW = max(1, session.cssSize.width)
            let cssH = max(1, session.cssSize.height)
            let offsetX = visNorm.minX * cssW
            let offsetY = visNorm.minY * cssH
            let adjCssSize = CGSize(width: max(1, visNorm.width * cssW), height: max(1, visNorm.height * cssH))
            let adjPoint = cursor.isVisible ? CGPoint(x: cursor.point.x - offsetX, y: cursor.point.y - offsetY) : nil
            let adjRipples: [(point: CGPoint, progress: CGFloat)] = ripples.map { r in
                (CGPoint(x: r.point.x - offsetX, y: r.point.y - offsetY), r.progress)
            }
            PointerOverlayRenderer.draw(
                in: ctx,
                rect: renderRect,
                cssSize: adjCssSize,
                cssPoint: adjPoint,
                isPressed: cursor.isPressed,
                clickRipples: adjRipples,
                config: pointerConfig
            )
        }
        ctx.restoreGState()

        return renderRect
    }
}

enum FlowTimelineMapper {
    nonisolated static func segment(at timestamp: TimeInterval, in segments: [TimelineSegment]) -> TimelineSegment? {
        guard !segments.isEmpty else { return nil }
        if let exact = segments.first(where: { timestamp >= $0.start && timestamp <= $0.end }) {
            return exact
        }
        return segments.min(by: { abs($0.start - timestamp) < abs($1.start - timestamp) })
    }
    nonisolated static func normalizedSegments(
        keptSegments: [ClosedRange<TimeInterval>]?,
        trimRange: ClosedRange<TimeInterval>?,
        fullDuration: TimeInterval
    ) -> [ClosedRange<TimeInterval>] {
        let safeFull = max(0.3, fullDuration)
        if let keptSegments, !keptSegments.isEmpty {
            let clamped = keptSegments.compactMap { seg -> ClosedRange<TimeInterval>? in
                let lo = max(0, min(safeFull, seg.lowerBound))
                let hi = max(lo, min(safeFull, seg.upperBound))
                guard hi - lo >= 0.05 else { return nil }
                return lo...hi
            }.sorted { $0.lowerBound < $1.lowerBound }
            if !clamped.isEmpty {
                return clamped
            }
        }
        let startTime = max(0, min(safeFull - 0.2, trimRange?.lowerBound ?? 0))
        let endTime = max(startTime + 0.2, min(safeFull, trimRange?.upperBound ?? safeFull))
        return [startTime...endTime]
    }

    nonisolated static func totalOutputDuration(
        segments: [ClosedRange<TimeInterval>],
        speed: Double
    ) -> TimeInterval {
        let clampedSpeed = max(0.25, min(4.0, speed))
        let raw = segments.reduce(0.0) { $0 + max(0, $1.upperBound - $1.lowerBound) }
        return max(0.2, raw / clampedSpeed)
    }

    nonisolated static func sourceTime(
        forOutputTime outTime: TimeInterval,
        segments: [ClosedRange<TimeInterval>],
        speed: Double
    ) -> TimeInterval {
        guard !segments.isEmpty else { return max(0, outTime) }
        let clampedSpeed = max(0.25, min(4.0, speed))
        var remaining = max(0, outTime) * clampedSpeed
        for seg in segments {
            let segDur = max(0, seg.upperBound - seg.lowerBound)
            if remaining <= segDur {
                return seg.lowerBound + remaining
            }
            remaining -= segDur
        }
        return segments.last?.upperBound ?? 0
    }
}

enum FlowExportError: LocalizedError {
    case emptySession
    case destinationFailed
    case encodeFailed
    case finalizeFailed

    var errorDescription: String? {
        switch self {
        case .emptySession: return "Nenhum frame foi gravado neste fluxo."
        case .destinationFailed: return "Não foi possível criar o arquivo de saída."
        case .encodeFailed: return "Não foi possível renderizar a imagem."
        case .finalizeFailed: return "Falha ao finalizar a exportação do arquivo."
        }
    }
}

enum FlowExporter {
    nonisolated static func decodeCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    nonisolated static func renderStepImage(
        step: RecordedFlowStep,
        includePointer: Bool,
        pointerConfig: PointerConfig
    ) -> CGImage? {
        guard let baseImage = decodeCGImage(from: step.jpegData) else { return nil }
        if !includePointer || pointerConfig.style == .hidden {
            return baseImage
        }
        guard let point = step.clickCssPoint else {
            return baseImage
        }

        let width = baseImage.width
        let height = baseImage.height
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return baseImage
        }

        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.interpolationQuality = .high
        ctx.draw(baseImage, in: rect)

        let ripples: [(point: CGPoint, progress: CGFloat)] =
            pointerConfig.showClickRipple ? [(point, 0.32)] : []
        PointerOverlayRenderer.draw(
            in: ctx,
            rect: rect,
            cssSize: step.cssSize,
            cssPoint: point,
            isPressed: false,
            clickRipples: ripples,
            config: pointerConfig
        )
        return ctx.makeImage() ?? baseImage
    }

    nonisolated static func writeStepPNG(
        step: RecordedFlowStep,
        includePointer: Bool,
        pointerConfig: PointerConfig,
        outputURL: URL,
        thumbURL: URL?
    ) throws -> (bytesLen: UInt64, pixelWidth: Int, pixelHeight: Int) {
        guard let image = renderStepImage(
            step: step,
            includePointer: includePointer,
            pointerConfig: pointerConfig
        ) else {
            throw FlowExportError.encodeFailed
        }

        guard let dest = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw FlowExportError.destinationFailed
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw FlowExportError.finalizeFailed
        }

        if let thumbURL {
            writeThumbnail(from: image, to: thumbURL, maxPixelSize: 420)
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
        let bytesLen = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        return (bytesLen, image.width, image.height)
    }

    nonisolated private static func writeThumbnail(from image: CGImage, to url: URL, maxPixelSize: Int) {
        let srcW = image.width
        let srcH = image.height
        guard srcW > 0 && srcH > 0 else { return }
        let ratio = min(1.0, Double(maxPixelSize) / Double(max(srcW, srcH)))
        let dstW = max(1, Int((Double(srcW) * ratio).rounded()))
        let dstH = max(1, Int((Double(srcH) * ratio).rounded()))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        guard let thumb = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.jpeg.identifier as CFString,
                1,
                nil
              ) else { return }
        let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.78]
        CGImageDestinationAddImage(dest, thumb, opts as CFDictionary)
        _ = CGImageDestinationFinalize(dest)
    }

    nonisolated static func writeTimelineFramePNG(
        session: RecordedFlowSession,
        timestamp: TimeInterval,
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig,
        subtitles: [TranscriptSegment],
        includeSubtitles: Bool,
        segment: TimelineSegment? = nil,
        autoZoomSegments: [AutoZoomSegment] = [],
        outputURL: URL,
        thumbURL: URL?
    ) throws -> (bytesLen: UInt64, pixelWidth: Int, pixelHeight: Int) {
        guard let pageFrame = session.pageFrame(at: timestamp) ?? session.pageFrames.first,
              let baseImage = decodeCGImage(from: pageFrame.jpegData) else {
            throw FlowExportError.emptySession
        }

        let width = baseImage.width
        let height = baseImage.height
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw FlowExportError.encodeFailed
        }

        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.interpolationQuality = .high
        let renderRect = SegmentFrameRenderer.drawBaseAndPointer(
            in: ctx,
            outputRect: rect,
            baseImage: baseImage,
            session: session,
            timestamp: timestamp,
            pointerConfig: pointerConfig,
            segment: segment,
            autoZoomSegments: autoZoomSegments
        )

        if webcamConfig.isVisible, let camFrame = session.cameraFrame(at: timestamp),
           let decodedCam = decodeCGImage(from: camFrame.jpegData) {
            let finalCam: CGImage
            if webcamConfig.shape == .cutout && !WebcamPersonSegmenter.hasAlphaChannel(decodedCam) {
                finalCam = WebcamPersonSegmenter.removeBackground(from: decodedCam) ?? decodedCam
            } else {
                finalCam = decodedCam
            }
            WebcamOverlayRenderer.draw(
                in: ctx,
                rect: renderRect,
                image: finalCam,
                config: webcamConfig,
                borderHex: pointerConfig.hexColor
            )
        }

        SubtitleOverlayRenderer.drawCaptions(
            in: ctx,
            rect: renderRect,
            segment: segment,
            subtitles: subtitles,
            includeSubtitles: includeSubtitles,
            timestamp: timestamp
        )

        guard let composed = ctx.makeImage() else {
            throw FlowExportError.encodeFailed
        }

        guard let dest = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw FlowExportError.destinationFailed
        }
        CGImageDestinationAddImage(dest, composed, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw FlowExportError.finalizeFailed
        }

        if let thumbURL {
            writeThumbnail(from: composed, to: thumbURL, maxPixelSize: 420)
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
        let bytesLen = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        return (bytesLen, composed.width, composed.height)
    }

    nonisolated static func exportGif(
        session: RecordedFlowSession,
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig = WebcamConfig(),
        subtitles: [TranscriptSegment] = [],
        includeSubtitles: Bool = false,
        maxWidth: Int,
        fps: Int,
        trimRange: ClosedRange<TimeInterval>? = nil,
        keptSegments: [ClosedRange<TimeInterval>]? = nil,
        timelineSegments: [TimelineSegment] = [],
        autoZoomSegments: [AutoZoomSegment] = [],
        playbackSpeed: Double = 1.0,
        destinationURL: URL,
        onProgress: @Sendable (Double) -> Void
    ) throws -> URL {
        guard !session.pageFrames.isEmpty, let firstImage = decodeCGImage(from: session.pageFrames[0].jpegData) else {
            throw FlowExportError.emptySession
        }

        let srcW = firstImage.width
        let srcH = firstImage.height
        let targetW = min(maxWidth, max(240, srcW))
        let aspect = CGFloat(srcH) / max(1, CGFloat(srcW))
        let targetH = max(2, Int((CGFloat(targetW) * aspect).rounded()))

        let segments = FlowTimelineMapper.normalizedSegments(
            keptSegments: keptSegments,
            trimRange: trimRange,
            fullDuration: session.duration
        )
        let clipDuration = FlowTimelineMapper.totalOutputDuration(segments: segments, speed: playbackSpeed)
        let maxFrames = 450
        let rawCount = max(2, Int((clipDuration * Double(fps)).rounded(.up)))
        let frameCount = min(maxFrames, rawCount)
        let frameDelay = clipDuration / Double(frameCount)

        guard let dest = CGImageDestinationCreateWithURL(
            destinationURL as CFURL,
            UTType.gif.identifier as CFString,
            frameCount,
            nil
        ) else {
            throw FlowExportError.destinationFailed
        }

        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ]
        CGImageDestinationSetProperties(dest, fileProps as CFDictionary)

        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFUnclampedDelayTime: frameDelay,
                kCGImagePropertyGIFDelayTime: frameDelay,
            ]
        ]

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw FlowExportError.encodeFailed
        }
        ctx.interpolationQuality = .medium
        let rect = CGRect(x: 0, y: 0, width: targetW, height: targetH)

        let smoothedCursorTrack = CursorSmoother.buildTrack(
            samples: session.cursorSamples,
            strength: pointerConfig.cursorSmoothing
        )
        var cachedFrameTimestamp: TimeInterval = -1
        var cachedPageImage: CGImage = firstImage
        var cachedCamTimestamp: TimeInterval = -1
        var cachedCamImage: CGImage?

        for idx in 0..<frameCount {
            let outT = Double(idx) * frameDelay
            let t = FlowTimelineMapper.sourceTime(forOutputTime: outT, segments: segments, speed: playbackSpeed)
            if let pageFrame = session.pageFrame(at: t) {
                if pageFrame.timestamp != cachedFrameTimestamp {
                    if let decoded = decodeCGImage(from: pageFrame.jpegData) {
                        cachedPageImage = decoded
                        cachedFrameTimestamp = pageFrame.timestamp
                    }
                }
            }

            ctx.clear(rect)
            let activeSeg = FlowTimelineMapper.segment(at: t, in: timelineSegments)
            let renderRect = SegmentFrameRenderer.drawBaseAndPointer(
                in: ctx,
                outputRect: rect,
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
                    if let decoded = decodeCGImage(from: camFrame.jpegData) {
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

            if let composed = ctx.makeImage() {
                CGImageDestinationAddImage(dest, composed, frameProps as CFDictionary)
            }

            if idx % 4 == 0 || idx == frameCount - 1 {
                onProgress(Double(idx + 1) / Double(frameCount))
            }
        }

        guard CGImageDestinationFinalize(dest) else {
            throw FlowExportError.finalizeFailed
        }
        return destinationURL
    }

    nonisolated static func slugify(_ raw: String) -> String {
        let lower = raw.lowercased()
            .folding(options: .diacriticInsensitive, locale: .current)
        var result = ""
        var prevDash = false
        for scalar in lower.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.append(Character(scalar))
                prevDash = false
            } else if !prevDash && !result.isEmpty {
                result.append("-")
                prevDash = true
            }
        }
        let trimmed = result.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if trimmed.isEmpty { return "tela" }
        return String(trimmed.prefix(40))
    }

    nonisolated static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    nonisolated static func formatTimecode(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        let tenths = Int((clamped * 10.0).rounded(.down))
        let d = tenths % 10
        let totalSecs = tenths / 10
        let mins = totalSecs / 60
        let secs = totalSecs % 60
        return String(format: "%02d:%02d.%d", mins, secs, d)
    }
}
