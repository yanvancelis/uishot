import AppKit
import SwiftUI

extension Color {
    /// Cor oficial de marca do uishot (#FF6543), usada em botões principais e preenchimentos sólidos.
    static let uishotBrand = Color(red: 1.0, green: 101.0 / 255.0, blue: 67.0 / 255.0)

    /// Cor de destaque adaptativa: #FF6543 no modo escuro e #E54E2E no modo claro para melhor contraste.
    static let uishotAccent = Color(
        nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
                .map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
            if isDark {
                return NSColor(red: 1.0, green: 101.0 / 255.0, blue: 67.0 / 255.0, alpha: 1.0)
            }
            return NSColor(red: 229.0 / 255.0, green: 78.0 / 255.0, blue: 46.0 / 255.0, alpha: 1.0)
        }
    )
}
