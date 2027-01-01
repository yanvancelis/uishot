import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum PointerStyle: String, CaseIterable, Identifiable, Sendable {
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

enum PointerSize: String, CaseIterable, Identifiable, Sendable {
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

struct PointerConfig: Equatable, Sendable {
    var style: PointerStyle = .agent
    var hexColor: String = "#FF6543"
    var badgeText: String = "uishot"
    var size: PointerSize = .medium
    var showClickRipple: Bool = true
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

enum FlowStepKind: String, Sendable {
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
    let startedAt: Date
    let duration: TimeInterval
    let cssSize: CGSize
    let baseUrl: String
    let theme: String
    let presetId: String
    let pageColors: [String]
    let audioURL: URL?
    var transcript: [TranscriptSegment]
    let pageFrames: [RecordedPageFrame]
    let cameraFrames: [RecordedCameraFrame]
    let cursorSamples: [RecordedCursorSample]
    let clickEvents: [RecordedClickEvent]
    var steps: [RecordedFlowStep]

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
        guard !cursorSamples.isEmpty else {
            return (CGPoint(x: cssSize.width * 0.5, y: cssSize.height * 0.5), false, false)
        }
        if timestamp <= cursorSamples[0].timestamp {
            let s = cursorSamples[0]
            return (s.cssPoint, s.isVisible, s.isPressed)
        }
        if let last = cursorSamples.last, timestamp >= last.timestamp {
            return (last.cssPoint, last.isVisible, last.isPressed)
        }

        var low = 0
        var high = cursorSamples.count - 1
        while low < high - 1 {
            let mid = (low + high) / 2
            if cursorSamples[mid].timestamp <= timestamp {
                low = mid
            } else {
                high = mid
            }
        }
        let a = cursorSamples[low]
        let b = cursorSamples[high]
        guard b.isVisible || a.isVisible else {
            return (b.cssPoint, false, false)
        }
        let span = max(0.0001, b.timestamp - a.timestamp)
        let t = max(0, min(1, CGFloat((timestamp - a.timestamp) / span)))
        let x = a.cssPoint.x + (b.cssPoint.x - a.cssPoint.x) * t
        let y = a.cssPoint.y + (b.cssPoint.y - a.cssPoint.y) * t
        return (CGPoint(x: x, y: y), b.isVisible || a.isVisible, a.isPressed || b.isPressed)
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

enum FlowExportPreset: String, CaseIterable, Identifiable, Sendable {
    case web
    case retina
    case ultra

    var id: String { rawValue }

    var label: String {
        switch self {
        case .web: return "Web leve"
        case .retina: return "Retina"
        case .ultra: return "Ultra HD"
        }
    }

    var mp4MaxWidth: Int {
        switch self {
        case .web: return 960
        case .retina: return 1440
        case .ultra: return 2560
        }
    }

    var mp4Fps: Int {
        switch self {
        case .web: return 15
        case .retina: return 20
        case .ultra: return 30
        }
    }

    var mp4Bitrate: Int {
        switch self {
        case .web: return 1_400_000
        case .retina: return 4_500_000
        case .ultra: return 9_000_000
        }
    }

    var gifMaxWidth: Int {
        switch self {
        case .web: return 720
        case .retina: return 960
        case .ultra: return 1280
        }
    }

    var gifFps: Int {
        switch self {
        case .web: return 12
        case .retina: return 15
        case .ultra: return 20
        }
    }

    var tooltip: String {
        switch self {
        case .web: return "MP4 até 960px (15 fps) · GIF até 720px (12 fps). Ideal para sites e PRs."
        case .retina: return "MP4 até 1440px (20 fps) · GIF até 960px (15 fps). Equilíbrio entre nitidez e peso."
        case .ultra: return "MP4 até 2560px (30 fps) · GIF até 1280px (20 fps). Máxima definição."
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

    nonisolated static func exportGif(
        session: RecordedFlowSession,
        pointerConfig: PointerConfig,
        webcamConfig: WebcamConfig = WebcamConfig(),
        subtitles: [TranscriptSegment] = [],
        includeSubtitles: Bool = false,
        maxWidth: Int,
        fps: Int,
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

        let totalDuration = max(0.3, session.duration)
        let maxFrames = 450
        let rawCount = max(2, Int((totalDuration * Double(fps)).rounded(.up)))
        let frameCount = min(maxFrames, rawCount)
        let frameDelay = totalDuration / Double(frameCount)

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

        var cachedFrameTimestamp: TimeInterval = -1
        var cachedPageImage: CGImage = firstImage
        var cachedCamTimestamp: TimeInterval = -1
        var cachedCamImage: CGImage?

        for idx in 0..<frameCount {
            let t = min(totalDuration, Double(idx) * frameDelay)
            if let pageFrame = session.pageFrame(at: t) {
                if pageFrame.timestamp != cachedFrameTimestamp {
                    if let decoded = decodeCGImage(from: pageFrame.jpegData) {
                        cachedPageImage = decoded
                        cachedFrameTimestamp = pageFrame.timestamp
                    }
                }
            }

            ctx.clear(rect)
            ctx.draw(cachedPageImage, in: rect)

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
                        rect: rect,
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
                rect: rect,
                cssSize: session.cssSize,
                cssPoint: cursor.isVisible ? cursor.point : nil,
                isPressed: cursor.isPressed,
                clickRipples: ripples,
                config: pointerConfig
            )

            if includeSubtitles, let caption = SubtitleOverlayRenderer.activeText(in: subtitles, at: t) {
                SubtitleOverlayRenderer.draw(in: ctx, rect: rect, text: caption)
            }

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
}
