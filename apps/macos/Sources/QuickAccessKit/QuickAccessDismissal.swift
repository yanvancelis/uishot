import Foundation

/// Contagem regressiva do fechamento automático. Não depende de relógio: quem a usa informa
/// o tempo decorrido em `advance(by:)`, o que a deixa trivial de testar.
public struct QuickAccessDismissTimer: Equatable, Sendable {
    public private(set) var timeout: TimeInterval
    public private(set) var remaining: TimeInterval
    public private(set) var isPaused: Bool = false

    public init(timeout: TimeInterval) {
        let normalized = QuickAccessSettings.normalizedTimeout(timeout)
        self.timeout = normalized
        self.remaining = normalized
    }

    /// `false` quando o timeout é "nunca".
    public var isActive: Bool { timeout > 0 }
    public var hasExpired: Bool { isActive && remaining <= 0 }

    /// Fração restante (1 → 0), útil para uma barra de progresso discreta.
    public var fractionRemaining: Double {
        guard isActive else { return 1 }
        return max(0, min(1, remaining / timeout))
    }

    /// Reinicia a contagem (ex.: chegou uma nova captura), opcionalmente com novo timeout.
    public mutating func restart(timeout newTimeout: TimeInterval? = nil) {
        if let newTimeout {
            timeout = QuickAccessSettings.normalizedTimeout(newTimeout)
        }
        remaining = timeout
    }

    public mutating func setPaused(_ paused: Bool) {
        isPaused = paused
    }

    /// Consome `elapsed` segundos, exceto quando pausado ou inativo. Retorna `true` se expirou.
    @discardableResult
    public mutating func advance(by elapsed: TimeInterval) -> Bool {
        guard isActive, !isPaused, elapsed > 0 else { return hasExpired }
        remaining = max(0, remaining - elapsed)
        return hasExpired
    }
}

/// Regras do gesto de deslizar (swipe horizontal) para dispensar a miniatura.
/// Só é possível dispensar deslizando em direção à borda da tela mais próxima do canto escolhido.
public enum QuickAccessSwipePolicy {
    public static let dismissThreshold: CGFloat = 70
    /// Fator de resistência quando o usuário puxa para o lado contrário à borda.
    public static let resistance: CGFloat = 0.18

    /// Deslocamento visual do cartão para um deslocamento bruto do dedo.
    public static func visualOffset(forTranslation dx: CGFloat, corner: QuickAccessCorner) -> CGFloat {
        let towardsEdge = corner.isRight ? dx > 0 : dx < 0
        return towardsEdge ? dx : dx * resistance
    }

    public static func shouldDismiss(
        translation dx: CGFloat,
        corner: QuickAccessCorner,
        threshold: CGFloat = dismissThreshold
    ) -> Bool {
        let towardsEdge = corner.isRight ? dx : -dx
        return towardsEdge >= threshold
    }
}
