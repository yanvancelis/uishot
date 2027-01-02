import CoreGraphics
import Foundation

/// Força de suavização do cursor gravado via mola criticamente amortecida (sem overshoot).
enum CursorSmoothingStrength: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case low
    case medium
    case high

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Desligado"
        case .low: return "Baixo"
        case .medium: return "Médio"
        case .high: return "Alto"
        }
    }

    var shortLabel: String {
        switch self {
        case .off: return "Off"
        case .low: return "Baixo"
        case .medium: return "Médio"
        case .high: return "Alto"
        }
    }

    /// Frequência angular natural da mola criticamente amortecida (ζ = 1).
    /// Valores menores aumentam a suavização e eliminam mais tremor.
    var omega: Double {
        switch self {
        case .off: return 0
        case .low: return 28.0
        case .medium: return 16.0
        case .high: return 9.5
        }
    }
}

/// Trajetória suavizada pré-computada a 60 Hz para busca binária O(log N) durante preview e exportação.
struct SmoothedCursorTrack: Sendable {
    let strength: CursorSmoothingStrength
    let rawSamples: [RecordedCursorSample]
    let smoothedSamples: [RecordedCursorSample]

    nonisolated func sample(
        at timestamp: TimeInterval,
        fallbackCenter: CGPoint
    ) -> (point: CGPoint, isVisible: Bool, isPressed: Bool) {
        let source = (strength == .off || smoothedSamples.isEmpty) ? rawSamples : smoothedSamples
        return CursorSmoother.linearSample(at: timestamp, in: source, fallbackCenter: fallbackCenter)
    }
}

enum CursorSmoother {
    static let sampleRateHz: Double = 60.0

    nonisolated static func linearSample(
        at timestamp: TimeInterval,
        in samples: [RecordedCursorSample],
        fallbackCenter: CGPoint
    ) -> (point: CGPoint, isVisible: Bool, isPressed: Bool) {
        guard !samples.isEmpty else {
            return (fallbackCenter, false, false)
        }
        if timestamp <= samples[0].timestamp {
            let s = samples[0]
            return (s.cssPoint, s.isVisible, s.isPressed)
        }
        if let last = samples.last, timestamp >= last.timestamp {
            return (last.cssPoint, last.isVisible, last.isPressed)
        }

        var low = 0
        var high = samples.count - 1
        while low < high - 1 {
            let mid = (low + high) / 2
            if samples[mid].timestamp <= timestamp {
                low = mid
            } else {
                high = mid
            }
        }
        let a = samples[low]
        let b = samples[high]
        if !a.isVisible && !b.isVisible {
            return (b.cssPoint, false, false)
        }
        if !a.isVisible && b.isVisible {
            // Ainda oculto até o instante exato de reentrada em `b`.
            return (b.cssPoint, false, false)
        }
        if a.isVisible && !b.isVisible {
            // Mantém a última posição visível sem arrastar para o ponto fora da tela.
            return (a.cssPoint, true, a.isPressed)
        }
        let span = max(0.0001, b.timestamp - a.timestamp)
        let t = max(0, min(1, CGFloat((timestamp - a.timestamp) / span)))
        let x = a.cssPoint.x + (b.cssPoint.x - a.cssPoint.x) * t
        let y = a.cssPoint.y + (b.cssPoint.y - a.cssPoint.y) * t
        return (CGPoint(x: x, y: y), true, a.isPressed || b.isPressed)
    }

    /// Avança um passo analítico exato de mola criticamente amortecida (ζ = 1, sem overshoot).
    nonisolated private static func stepCriticallyDamped(
        position: Double,
        velocity: Double,
        target: Double,
        omega: Double,
        dt: Double
    ) -> (position: Double, velocity: Double) {
        let x0 = position - target
        let expFactor = exp(-omega * dt)
        let temp = (velocity + omega * x0) * dt
        let nextPos = target + (x0 + temp) * expFactor
        let nextVel = (velocity - omega * temp) * expFactor
        return (nextPos, nextVel)
    }

    nonisolated static func buildTrack(
        samples: [RecordedCursorSample],
        strength: CursorSmoothingStrength
    ) -> SmoothedCursorTrack {
        let sorted = samples.sorted { $0.timestamp < $1.timestamp }
        guard strength != .off, sorted.count >= 2,
              let first = sorted.first,
              let last = sorted.last,
              last.timestamp > first.timestamp else {
            return SmoothedCursorTrack(strength: strength, rawSamples: sorted, smoothedSamples: sorted)
        }

        let omega = strength.omega
        let dt = 1.0 / sampleRateHz
        let startT = first.timestamp
        let endT = last.timestamp
        let totalSteps = max(1, Int(((endT - startT) / dt).rounded(.up)))

        var smoothed: [RecordedCursorSample] = []
        smoothed.reserveCapacity(totalSteps + 1)

        var posX = Double(first.cssPoint.x)
        var posY = Double(first.cssPoint.y)
        var velX = 0.0
        var velY = 0.0
        var wasVisible = first.isVisible

        smoothed.append(first)

        for step in 1...totalSteps {
            let t = min(endT, startT + Double(step) * dt)
            let stepDt = max(0.0001, t - (startT + Double(step - 1) * dt))
            let raw = linearSample(at: t, in: sorted, fallbackCenter: first.cssPoint)

            if raw.isVisible && !wasVisible {
                // Ao reaparecer após ficar oculto, faz snap para evitar arraste artificial.
                posX = Double(raw.point.x)
                posY = Double(raw.point.y)
                velX = 0
                velY = 0
            } else if raw.isVisible {
                let nextX = stepCriticallyDamped(
                    position: posX,
                    velocity: velX,
                    target: Double(raw.point.x),
                    omega: omega,
                    dt: stepDt
                )
                let nextY = stepCriticallyDamped(
                    position: posY,
                    velocity: velY,
                    target: Double(raw.point.y),
                    omega: omega,
                    dt: stepDt
                )
                posX = nextX.position
                velX = nextX.velocity
                posY = nextY.position
                velY = nextY.velocity
            } else {
                posX = Double(raw.point.x)
                posY = Double(raw.point.y)
                velX = 0
                velY = 0
            }

            wasVisible = raw.isVisible
            smoothed.append(
                RecordedCursorSample(
                    timestamp: t,
                    cssPoint: CGPoint(x: posX, y: posY),
                    isVisible: raw.isVisible,
                    isPressed: raw.isPressed
                )
            )
        }

        return SmoothedCursorTrack(strength: strength, rawSamples: sorted, smoothedSamples: smoothed)
    }

    nonisolated static func sample(
        at timestamp: TimeInterval,
        samples: [RecordedCursorSample],
        strength: CursorSmoothingStrength,
        fallbackCenter: CGPoint
    ) -> (point: CGPoint, isVisible: Bool, isPressed: Bool) {
        if strength == .off {
            return linearSample(at: timestamp, in: samples, fallbackCenter: fallbackCenter)
        }
        return buildTrack(samples: samples, strength: strength)
            .sample(at: timestamp, fallbackCenter: fallbackCenter)
    }
}

/// Ponto intermediário de foco para pan suave quando múltiplos cliques são fundidos em um zoom.
struct AutoZoomWaypoint: Equatable, Codable, Sendable {
    var timestamp: TimeInterval
    var focusX: Double
    var focusY: Double
}

struct AutoZoomConfig: Equatable, Codable, Sendable {
    var zoomScale: Double = 1.8
    var mergeWindow: TimeInterval = 1.6
    var leadIn: TimeInterval = 0.35
    var holdAfter: TimeInterval = 0.9
    var easeDuration: TimeInterval = 0.35

    var clamped: AutoZoomConfig {
        AutoZoomConfig(
            zoomScale: max(1.2, min(3.0, zoomScale)),
            mergeWindow: max(0.2, min(5.0, mergeWindow)),
            leadIn: max(0.05, min(2.0, leadIn)),
            holdAfter: max(0.2, min(4.0, holdAfter)),
            easeDuration: max(0.1, min(1.5, easeDuration))
        )
    }
}

struct AutoZoomSegment: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    var start: TimeInterval
    var end: TimeInterval
    var zoomScale: Double
    var focusX: Double
    var focusY: Double
    var easeInDuration: TimeInterval
    var easeOutDuration: TimeInterval
    var isAccepted: Bool
    var clickCount: Int
    /// Vazio quando o usuário ajustou o foco manualmente no viewer.
    var waypoints: [AutoZoomWaypoint]

    init(
        id: UUID = UUID(),
        start: TimeInterval,
        end: TimeInterval,
        zoomScale: Double,
        focusX: Double,
        focusY: Double,
        easeInDuration: TimeInterval = 0.35,
        easeOutDuration: TimeInterval = 0.35,
        isAccepted: Bool = false,
        clickCount: Int = 1,
        waypoints: [AutoZoomWaypoint] = []
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.zoomScale = zoomScale
        self.focusX = focusX
        self.focusY = focusY
        self.easeInDuration = easeInDuration
        self.easeOutDuration = easeOutDuration
        self.isAccepted = isAccepted
        self.clickCount = clickCount
        self.waypoints = waypoints
    }

    var duration: TimeInterval { max(0, end - start) }
}

enum AutoZoomGenerator {
    nonisolated static func generate(
        clicks: [RecordedClickEvent],
        cssSize: CGSize,
        duration: TimeInterval,
        config: AutoZoomConfig = AutoZoomConfig(),
        acceptedByDefault: Bool = false
    ) -> [AutoZoomSegment] {
        guard duration > 0.05, cssSize.width > 0, cssSize.height > 0 else { return [] }
        let cfg = config.clamped

        let validClicks = clicks
            .filter { $0.timestamp >= 0 && $0.timestamp <= duration }
            .sorted { $0.timestamp < $1.timestamp }
        guard !validClicks.isEmpty else { return [] }

        // Agrupa cliques próximos dentro da janela configurada.
        var clusters: [[RecordedClickEvent]] = [[validClicks[0]]]
        for click in validClicks.dropFirst() {
            if let prevTime = clusters.last?.last?.timestamp,
               click.timestamp - prevTime <= cfg.mergeWindow {
                clusters[clusters.count - 1].append(click)
            } else {
                clusters.append([click])
            }
        }

        let safeW = max(1.0, Double(cssSize.width))
        let safeH = max(1.0, Double(cssSize.height))
        let minDuration = min(duration, 0.6)

        var segments: [AutoZoomSegment] = clusters.map { cluster in
            let firstT = cluster[0].timestamp
            let lastT = cluster[cluster.count - 1].timestamp
            var start = max(0, firstT - cfg.leadIn)
            var end = min(duration, lastT + cfg.holdAfter)

            if end - start < minDuration {
                let deficit = minDuration - (end - start)
                start = max(0, start - deficit * 0.35)
                end = min(duration, start + minDuration)
                if end - start < minDuration {
                    start = max(0, end - minDuration)
                }
            }

            let waypoints: [AutoZoomWaypoint] = cluster.map { evt in
                AutoZoomWaypoint(
                    timestamp: evt.timestamp,
                    focusX: max(0.0, min(1.0, Double(evt.cssPoint.x) / safeW)),
                    focusY: max(0.0, min(1.0, Double(evt.cssPoint.y) / safeH))
                )
            }
            let avgX = waypoints.reduce(0.0) { $0 + $1.focusX } / Double(waypoints.count)
            let avgY = waypoints.reduce(0.0) { $0 + $1.focusY } / Double(waypoints.count)
            let segDur = max(0, end - start)
            let ease = min(cfg.easeDuration, segDur * 0.42)

            return AutoZoomSegment(
                start: start,
                end: end,
                zoomScale: cfg.zoomScale,
                focusX: avgX,
                focusY: avgY,
                easeInDuration: ease,
                easeOutDuration: ease,
                isAccepted: acceptedByDefault,
                clickCount: cluster.count,
                waypoints: waypoints.count >= 2 ? waypoints : []
            )
        }

        // Remove qualquer sobreposição dividindo no ponto médio entre segmentos adjacentes.
        if segments.count > 1 {
            for idx in 1..<segments.count {
                if segments[idx].start < segments[idx - 1].end {
                    let mid = (segments[idx - 1].end + segments[idx].start) * 0.5
                    segments[idx - 1].end = mid
                    segments[idx].start = mid
                }
            }
        }

        for idx in segments.indices {
            let dur = max(0, segments[idx].end - segments[idx].start)
            let ease = min(cfg.easeDuration, dur * 0.42)
            segments[idx].easeInDuration = ease
            segments[idx].easeOutDuration = ease
        }

        return segments.filter { $0.duration >= 0.1 }
    }
}

enum AutoZoomEvaluator {
    /// Curva de easing smootherstep de 5ª ordem: 0 nas bordas, 1 no fim, derivadas 0 nos extremos.
    nonisolated static func smootherstep(_ t: Double) -> Double {
        let c = max(0.0, min(1.0, t))
        return c * c * c * (c * (c * 6.0 - 15.0) + 10.0)
    }

    nonisolated static func evaluate(
        at timestamp: TimeInterval,
        segments: [AutoZoomSegment]
    ) -> (zoomScale: Double, focusX: Double, focusY: Double)? {
        guard let seg = segments.first(where: { $0.isAccepted && timestamp >= $0.start && timestamp <= $0.end }) else {
            return nil
        }
        guard seg.zoomScale > 1.01, seg.duration > 0.01 else { return nil }

        let easeIn = max(0.0, min(seg.easeInDuration, seg.duration * 0.5))
        let easeOut = max(0.0, min(seg.easeOutDuration, seg.duration * 0.5))

        let u: Double
        if easeIn > 0.0001 && timestamp < seg.start + easeIn {
            u = smootherstep((timestamp - seg.start) / easeIn)
        } else if easeOut > 0.0001 && timestamp > seg.end - easeOut {
            u = smootherstep((seg.end - timestamp) / easeOut)
        } else {
            u = 1.0
        }

        let effectiveZoom = 1.0 + (max(1.0, min(3.0, seg.zoomScale)) - 1.0) * u
        let focus = interpolatedFocus(at: timestamp, for: seg)
        return (effectiveZoom, focus.x, focus.y)
    }

    nonisolated static func interpolatedFocus(
        at timestamp: TimeInterval,
        for segment: AutoZoomSegment
    ) -> (x: Double, y: Double) {
        let points = segment.waypoints
        guard points.count >= 2 else {
            return (max(0.0, min(1.0, segment.focusX)), max(0.0, min(1.0, segment.focusY)))
        }
        if timestamp <= points[0].timestamp {
            return (points[0].focusX, points[0].focusY)
        }
        if let last = points.last, timestamp >= last.timestamp {
            return (last.focusX, last.focusY)
        }

        for idx in 1..<points.count {
            let a = points[idx - 1]
            let b = points[idx]
            if timestamp <= b.timestamp {
                let span = max(0.0001, b.timestamp - a.timestamp)
                let eased = smootherstep((timestamp - a.timestamp) / span)
                let x = a.focusX + (b.focusX - a.focusX) * eased
                let y = a.focusY + (b.focusY - a.focusY) * eased
                return (max(0.0, min(1.0, x)), max(0.0, min(1.0, y)))
            }
        }
        return (max(0.0, min(1.0, segment.focusX)), max(0.0, min(1.0, segment.focusY)))
    }
}
