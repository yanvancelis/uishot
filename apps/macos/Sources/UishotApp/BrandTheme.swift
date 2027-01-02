import AppKit
import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "Automático"
        case .light: return "Claro"
        case .dark: return "Escuro"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

extension Color {
    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
                    .map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
                return isDark ? dark : light
            }
        )
    }

    /// Cor oficial de marca do uishot (#FF6543), usada em botões principais e preenchimentos sólidos.
    static let uishotBrand = Color(red: 1.0, green: 101.0 / 255.0, blue: 67.0 / 255.0)

    /// Cor de destaque adaptativa: #FF6543 no modo escuro e #E54E2E no modo claro para melhor contraste.
    static let uishotAccent = dynamic(
        light: NSColor(red: 229.0 / 255.0, green: 78.0 / 255.0, blue: 46.0 / 255.0, alpha: 1.0),
        dark: NSColor(red: 1.0, green: 101.0 / 255.0, blue: 67.0 / 255.0, alpha: 1.0)
    )

    /// Fundo translúcido de overlays (Sessões, Seletor de Telas/Janelas e Galeria).
    static let uishotOverlayBackdrop = dynamic(
        light: NSColor(calibratedWhite: 0.96, alpha: 0.88),
        dark: NSColor(calibratedWhite: 0.05, alpha: 0.78)
    )

    /// Preenchimento translúcido de painéis grandes (ilha de edição, sidebars).
    static let uishotPanelFill = dynamic(
        light: NSColor(calibratedWhite: 1.0, alpha: 0.76),
        dark: NSColor(calibratedWhite: 0.0, alpha: 0.28)
    )

    /// Preenchimento de cards dentro de painéis e overlays.
    static let uishotCardFill = dynamic(
        light: NSColor(calibratedWhite: 1.0, alpha: 0.82),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.065)
    )

    /// Preenchimento de cards em estado hover.
    static let uishotCardHoverFill = dynamic(
        light: NSColor(calibratedWhite: 1.0, alpha: 0.95),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.11)
    )

    /// Preenchimento sutil para campos, chips e botões secundários.
    static let uishotSubtleFill = dynamic(
        light: NSColor(calibratedWhite: 0.0, alpha: 0.055),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.08)
    )

    /// Borda padrão adaptativa.
    static let uishotBorder = dynamic(
        light: NSColor(calibratedWhite: 0.0, alpha: 0.10),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.13)
    )

    /// Borda reforçada para controles interativos ou focados.
    static let uishotBorderStrong = dynamic(
        light: NSColor(calibratedWhite: 0.0, alpha: 0.16),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.18)
    )

    /// Texto e ícone principal sobre superfícies adaptativas.
    static let uishotInk = dynamic(
        light: NSColor(calibratedWhite: 0.10, alpha: 1.0),
        dark: NSColor(calibratedWhite: 1.0, alpha: 1.0)
    )

    /// Texto e ícone secundário sobre superfícies adaptativas.
    static let uishotInkSecondary = dynamic(
        light: NSColor(calibratedWhite: 0.10, alpha: 0.62),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.65)
    )

    /// Texto e ícone discreto sobre superfícies adaptativas.
    static let uishotInkMuted = dynamic(
        light: NSColor(calibratedWhite: 0.10, alpha: 0.44),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.46)
    )

    /// Poço/moldura ao redor de previews de imagem e vídeo.
    static let uishotMediaWell = dynamic(
        light: NSColor(calibratedWhite: 0.0, alpha: 0.07),
        dark: NSColor(calibratedWhite: 0.0, alpha: 0.45)
    )

    /// Fundo da área de faixas da timeline.
    static let uishotTimelineTrackBg = dynamic(
        light: NSColor(calibratedWhite: 0.93, alpha: 0.92),
        dark: NSColor(calibratedWhite: 0.0, alpha: 0.40)
    )
}
