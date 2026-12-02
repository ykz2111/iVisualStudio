import SwiftUI
import UIKit

enum IDEAppearance: String, CaseIterable, Hashable {
    case system, dark, light

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

/// Native SwiftUI equivalents of the canonical values in brand/tokens.css.
enum IDETheme {
    static let editorSurface = adaptive(0x000000, light: .systemBackground)
    static let canvas = adaptive(0x05080E, light: .systemGroupedBackground)
    static let chassis = adaptive(0x0A0F18, light: .secondarySystemGroupedBackground)
    static let elevated = adaptive(0x111926, light: .tertiarySystemFill)
    static let thumbBar = adaptive(0x131E2E, light: .secondarySystemGroupedBackground)
    static let onAccent = adaptive(0x000000, light: .white)

    static let primary = adaptive(0xF4F9FD, light: .label)
    static let secondary = adaptive(0x9BB0C5, light: .secondaryLabel)
    static let muted = adaptive(0x64748B, light: .secondaryLabel)

    static let azure = accent(0x38BDF8)
    static let vscode = accent(0x007ACC)
    static let cyan = accent(0x14F1D9)
    static let emerald = accent(0x34D399)
    static let violet = accent(0xA855F7)
    static let amber = accent(0xFBBF24)
    static let coral = accent(0xFC6D26)

    static let pageGutter: CGFloat = 16
    static let cardRadius: CGFloat = 12
    static let minimumHitTarget: CGFloat = 44
    static let recommendedHitTarget: CGFloat = 48
    static let minimumGap: CGFloat = 8
    static let codeSize: CGFloat = 13.5

    // Keep dark mode on the brand palette. Light accents use the same hues
    // with stronger contrast against the system background.
    private static func accent(_ rgb: UInt32) -> Color {
        adaptive(rgb, light: color(rgb, brightness: 0.53))
    }

    private static func adaptive(_ darkRGB: UInt32, light: UIColor) -> Color {
        let dark = color(darkRGB)
        return Color(uiColor: UIColor { traits in
            (traits.userInterfaceStyle == .dark ? dark : light).resolvedColor(with: traits)
        })
    }

    private static func color(_ rgb: UInt32, brightness: CGFloat = 1) -> UIColor {
        UIColor(
            red: CGFloat((rgb >> 16) & 0xFF) * brightness / 255,
            green: CGFloat((rgb >> 8) & 0xFF) * brightness / 255,
            blue: CGFloat(rgb & 0xFF) * brightness / 255,
            alpha: 1
        )
    }
}
