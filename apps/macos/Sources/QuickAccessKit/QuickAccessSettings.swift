#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public enum QuickAccessCorner: String, CaseIterable, Codable, Sendable, Identifiable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    public var id: String { rawValue }

    public var isRight: Bool { self == .topRight || self == .bottomRight }
    public var isTop: Bool { self == .topLeft || self == .topRight }

    public var label: String {
        switch self {
        case .topLeft: return "Superior esquerdo"
        case .topRight: return "Superior direito"
        case .bottomLeft: return "Inferior esquerdo"
        case .bottomRight: return "Inferior direito"
        }
    }

    /// Origem (canto inferior esquerdo, coordenadas do AppKit com eixo Y para cima) de um painel
    /// de tamanho `size` encostado neste canto de `visibleFrame`, respeitando `margin`.
    public func panelOrigin(in visibleFrame: CGRect, size: CGSize, margin: CGFloat) -> CGPoint {
        let x = isRight
            ? visibleFrame.maxX - size.width - margin
            : visibleFrame.minX + margin
        let y = isTop
            ? visibleFrame.maxY - size.height - margin
            : visibleFrame.minY + margin
        return CGPoint(x: x, y: y)
    }
}

public struct QuickAccessSettings: Equatable, Sendable {
    public static let defaultTimeout: TimeInterval = 6
    public static let timeoutRange: ClosedRange<TimeInterval> = 2...30
    /// Valor especial: `0` desativa o fechamento automático.
    public static let neverTimeout: TimeInterval = 0
    public static let defaults = QuickAccessSettings(
        isEnabled: true,
        corner: .bottomRight,
        timeout: defaultTimeout
    )

    public var isEnabled: Bool
    public var corner: QuickAccessCorner
    /// Segundos até fechar sozinho; `0` = nunca. Sempre normalizado por `normalizedTimeout`.
    public var timeout: TimeInterval {
        didSet { timeout = Self.normalizedTimeout(timeout) }
    }

    public init(isEnabled: Bool, corner: QuickAccessCorner, timeout: TimeInterval) {
        self.isEnabled = isEnabled
        self.corner = corner
        self.timeout = Self.normalizedTimeout(timeout)
    }

    public var autoDismisses: Bool { timeout > 0 }

    public static func normalizedTimeout(_ value: TimeInterval) -> TimeInterval {
        guard value.isFinite else { return defaultTimeout }
        if value <= 0 { return neverTimeout }
        return min(max(value, timeoutRange.lowerBound), timeoutRange.upperBound)
    }
}

/// Persistência das preferências em `UserDefaults` (injetável para testes).
public struct QuickAccessSettingsStore {
    public enum Keys {
        public static let enabled = "quickAccess.enabled"
        public static let corner = "quickAccess.corner"
        public static let timeout = "quickAccess.timeoutSeconds"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> QuickAccessSettings {
        let base = QuickAccessSettings.defaults
        let enabled = defaults.object(forKey: Keys.enabled) == nil
            ? base.isEnabled
            : defaults.bool(forKey: Keys.enabled)
        let corner = defaults.string(forKey: Keys.corner).flatMap(QuickAccessCorner.init(rawValue:)) ?? base.corner
        let timeout = defaults.object(forKey: Keys.timeout) == nil
            ? base.timeout
            : defaults.double(forKey: Keys.timeout)
        return QuickAccessSettings(isEnabled: enabled, corner: corner, timeout: timeout)
    }

    public func save(_ settings: QuickAccessSettings) {
        defaults.set(settings.isEnabled, forKey: Keys.enabled)
        defaults.set(settings.corner.rawValue, forKey: Keys.corner)
        defaults.set(settings.timeout, forKey: Keys.timeout)
    }
}
