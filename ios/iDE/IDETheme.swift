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

/// The four palettes from the interactive studio, selectable in Settings.
/// `obsidian` is the shipped default; every palette carries its own light-mode
/// counterpart so the Appearance setting keeps working alongside the theme.
enum IDEThemeName: String, CaseIterable, Hashable {
    case obsidian, oled, vscode, sunlight

    var title: String {
        switch self {
        case .obsidian: return "Machined Obsidian"
        case .oled: return "OLED True-Black"
        case .vscode: return "VS Code Dark+"
        case .sunlight: return "Outdoor High-Contrast"
        }
    }
}

/// A semantic colour with separate dark and light resolutions.
struct IDESemanticColor {
    let dark: UIColor
    let light: UIColor

    var color: Color {
        Color(uiColor: UIColor { traits in
            (traits.userInterfaceStyle == .dark ? dark : light).resolvedColor(with: traits)
        })
    }
}

/// One theme's resolved palette: every semantic colour the app paints with.
struct IDEPalette {
    let editorSurface, canvas, chassis, elevated, thumbBar, onAccent: IDESemanticColor
    let primary, secondary, muted: IDESemanticColor
    let azure, vscode, cyan, emerald, violet, amber, coral: IDESemanticColor
}

// MARK: - Palette construction helpers

private func uiColor(_ rgb: UInt32, brightness: CGFloat = 1) -> UIColor {
    UIColor(
        red: CGFloat((rgb >> 16) & 0xFF) * brightness / 255,
        green: CGFloat((rgb >> 8) & 0xFF) * brightness / 255,
        blue: CGFloat(rgb & 0xFF) * brightness / 255,
        alpha: 1
    )
}

private func semantic(_ dark: UInt32, light: UInt32? = nil) -> IDESemanticColor {
    let darkColor = uiColor(dark)
    return IDESemanticColor(dark: darkColor, light: light.map { uiColor($0) } ?? darkColor)
}

/// Brand accents use the same hues in light mode with stronger contrast.
private func dimmedAccent(_ rgb: UInt32) -> IDESemanticColor {
    IDESemanticColor(dark: uiColor(rgb), light: uiColor(rgb, brightness: 0.53))
}

extension IDEPalette {
    /// Machined Obsidian: the shipped brand palette. Light mode falls back to
    /// the system greys so the app still reads as native in either appearance.
    static let obsidian = IDEPalette(
        editorSurface: IDESemanticColor(dark: uiColor(0x000000), light: .systemBackground),
        canvas: IDESemanticColor(dark: uiColor(0x05080E), light: .systemGroupedBackground),
        chassis: IDESemanticColor(dark: uiColor(0x0A0F18), light: .secondarySystemGroupedBackground),
        elevated: IDESemanticColor(dark: uiColor(0x111926), light: .tertiarySystemFill),
        thumbBar: IDESemanticColor(dark: uiColor(0x131E2E), light: .secondarySystemGroupedBackground),
        onAccent: IDESemanticColor(dark: uiColor(0x000000), light: .white),
        primary: IDESemanticColor(dark: uiColor(0xF4F9FD), light: .label),
        secondary: IDESemanticColor(dark: uiColor(0x9BB0C5), light: .secondaryLabel),
        muted: IDESemanticColor(dark: uiColor(0x64748B), light: .secondaryLabel),
        azure: dimmedAccent(0x38BDF8),
        vscode: dimmedAccent(0x007ACC),
        cyan: dimmedAccent(0x14F1D9),
        emerald: dimmedAccent(0x34D399),
        violet: dimmedAccent(0xA855F7),
        amber: dimmedAccent(0xFBBF24),
        coral: dimmedAccent(0xFC6D26)
    )

    /// OLED True-Black: the canvas and editor go fully black to save the
    /// panel; the chrome stays one step above it so surfaces still separate.
    static let oled = IDEPalette(
        editorSurface: IDESemanticColor(dark: uiColor(0x000000), light: .systemBackground),
        canvas: IDESemanticColor(dark: uiColor(0x000000), light: .systemGroupedBackground),
        chassis: IDESemanticColor(dark: uiColor(0x05080E), light: .secondarySystemGroupedBackground),
        elevated: IDESemanticColor(dark: uiColor(0x0A0F18), light: .tertiarySystemFill),
        thumbBar: IDESemanticColor(dark: uiColor(0x0E1520), light: .secondarySystemGroupedBackground),
        onAccent: IDESemanticColor(dark: uiColor(0x000000), light: .white),
        primary: IDESemanticColor(dark: uiColor(0xF4F9FD), light: .label),
        secondary: IDESemanticColor(dark: uiColor(0x93A9BE), light: .secondaryLabel),
        muted: IDESemanticColor(dark: uiColor(0x64748B), light: .secondaryLabel),
        azure: dimmedAccent(0x38BDF8),
        vscode: dimmedAccent(0x007ACC),
        cyan: dimmedAccent(0x14F1D9),
        emerald: dimmedAccent(0x34D399),
        violet: dimmedAccent(0xA855F7),
        amber: dimmedAccent(0xFBBF24),
        coral: dimmedAccent(0xFC6D26)
    )

    /// VS Code Dark+ (and Light+ in light appearance), with the editor token
    /// hues the real theme uses for keywords, types, numbers and errors.
    static let vscode = IDEPalette(
        editorSurface: semantic(0x1E1E1E, light: 0xFFFFFF),
        canvas: semantic(0x181818, light: 0xF5F5F5),
        chassis: semantic(0x252526, light: 0xF3F3F3),
        elevated: semantic(0x2D2D30, light: 0xE4E6EB),
        thumbBar: semantic(0x333333, light: 0xE4E6EB),
        onAccent: semantic(0xFFFFFF, light: 0xFFFFFF),
        primary: semantic(0xD4D4D4, light: 0x3B3B3B),
        secondary: semantic(0x8E949E, light: 0x6F6F6F),
        muted: semantic(0x6A6A6A, light: 0x8A8A8A),
        azure: semantic(0x3794FF, light: 0x0066BF),
        vscode: semantic(0x007ACC, light: 0x005A9E),
        cyan: semantic(0x22D3EE, light: 0x0891B2),
        emerald: semantic(0x4EC9B0, light: 0x0F8A6E),
        violet: semantic(0xC586C0, light: 0x953D8C),
        amber: semantic(0xDCDCAA, light: 0x8F7A00),
        coral: semantic(0xF14C4C, light: 0xC93030)
    )

    /// Outdoor High-Contrast: pure black under pure white with the brightest
    /// accents for direct sun; in light appearance it mirrors as white-on-black.
    static let sunlight = IDEPalette(
        editorSurface: semantic(0x000000, light: 0xFFFFFF),
        canvas: semantic(0x000000, light: 0xFFFFFF),
        chassis: semantic(0x0E0E0E, light: 0xEEF1F4),
        elevated: semantic(0x161616, light: 0xDDE3E9),
        thumbBar: semantic(0x1C1C1C, light: 0xDDE3E9),
        onAccent: semantic(0x000000, light: 0xFFFFFF),
        primary: semantic(0xFFFFFF, light: 0x000000),
        secondary: semantic(0xDCE3EB, light: 0x2A3440),
        muted: semantic(0x9AA6B2, light: 0x5A6672),
        azure: semantic(0x5AC8FF, light: 0x0072D6),
        vscode: semantic(0x33B1FF, light: 0x005A9E),
        cyan: semantic(0x2CF1E4, light: 0x007A8A),
        emerald: semantic(0x5CF0A8, light: 0x0A7A4A),
        violet: semantic(0xC48CFF, light: 0x7A2FB8),
        amber: semantic(0xFFCC4D, light: 0x9A6A00),
        coral: semantic(0xFF7A45, light: 0xC24A10)
    )
}

/// Native SwiftUI equivalents of the canonical values in brand/tokens.css,
/// resolved against the theme selected in Settings (IDESettings.theme).
enum IDETheme {
    static var editorSurface: Color { current.editorSurface.color }
    static var canvas: Color { current.canvas.color }
    static var chassis: Color { current.chassis.color }
    static var elevated: Color { current.elevated.color }
    static var thumbBar: Color { current.thumbBar.color }
    static var onAccent: Color { current.onAccent.color }

    static var primary: Color { current.primary.color }
    static var secondary: Color { current.secondary.color }
    static var muted: Color { current.muted.color }

    static var azure: Color { current.azure.color }
    static var vscode: Color { current.vscode.color }
    static var cyan: Color { current.cyan.color }
    static var emerald: Color { current.emerald.color }
    static var violet: Color { current.violet.color }
    static var amber: Color { current.amber.color }
    static var coral: Color { current.coral.color }

    // Derived structural borders using existing ink tokens (no new hexes).
    static let border = secondary.opacity(0.18)
    static let borderStrong = secondary.opacity(0.28)

    static let pageGutter: CGFloat = 16
    static let cardRadius: CGFloat = 14
    static let groupRadius: CGFloat = 18
    static let iconTileRadius: CGFloat = 12
    static let iconTileSize: CGFloat = 40
    static let rowHeight: CGFloat = 68
    static let buttonHeight: CGFloat = 54
    static let minimumHitTarget: CGFloat = 44
    static let recommendedHitTarget: CGFloat = 48
    static let minimumGap: CGFloat = 8
    static let codeSize: CGFloat = 13.5

    private static var current: IDEPalette {
        switch IDESettings.theme {
        case .oled: return .oled
        case .vscode: return .vscode
        case .sunlight: return .sunlight
        case .obsidian: return .obsidian
        }
    }

    @MainActor
    static func configureAppearance() {
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = UIColor(canvas)
        nav.shadowColor = UIColor(border)
        nav.titleTextAttributes = [.foregroundColor: UIColor(primary)]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor(primary)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().tintColor = UIColor(azure)

        UITableView.appearance().backgroundColor = UIColor(canvas)
        UITableView.appearance().separatorColor = UIColor(border)
        UICollectionView.appearance().backgroundColor = UIColor(canvas)

        UISegmentedControl.appearance().backgroundColor = UIColor(chassis)
        UISegmentedControl.appearance().selectedSegmentTintColor = UIColor(azure)
        UISegmentedControl.appearance().setTitleTextAttributes(
            [.foregroundColor: UIColor(secondary)],
            for: .normal
        )
        UISegmentedControl.appearance().setTitleTextAttributes(
            [.foregroundColor: UIColor(onAccent)],
            for: .selected
        )
    }
}

struct PocketIconTile: View {
    let systemImage: String
    var color: Color = IDETheme.azure

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: IDETheme.iconTileSize, height: IDETheme.iconTileSize)
            .background(
                IDETheme.elevated,
                in: RoundedRectangle(cornerRadius: IDETheme.iconTileRadius, style: .continuous)
            )
    }
}

struct PocketEmptyStateCard: View {
    let title: String
    let systemImage: String
    let description: String

    var body: some View {
        VStack(spacing: 12) {
            PocketIconTile(systemImage: systemImage, color: IDETheme.azure)
            Text(title)
                .font(.headline)
                .foregroundStyle(IDETheme.primary)
            Text(description)
                .font(.subheadline)
                .foregroundStyle(IDETheme.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .background(
            IDETheme.chassis,
            in: RoundedRectangle(cornerRadius: IDETheme.groupRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: IDETheme.groupRadius, style: .continuous)
                .stroke(IDETheme.border, lineWidth: 1)
        )
    }
}

extension View {
    func pocketNavigationChrome() -> some View {
        self
            .tint(IDETheme.azure)
            .toolbarBackground(IDETheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }

    func pocketCard(radius: CGFloat = IDETheme.groupRadius) -> some View {
        self
            .background(IDETheme.chassis, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(IDETheme.border, lineWidth: 1)
            )
    }

    func ideThumbTarget(minWidth: CGFloat = IDETheme.minimumHitTarget, height: CGFloat = IDETheme.recommendedHitTarget) -> some View {
        self
            .frame(minWidth: minWidth, minHeight: height)
            .contentShape(Rectangle())
    }

    func ideCodingBarButton() -> some View {
        self
            .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
            .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(IDETheme.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
    }
}

struct IDEThemeTokens: Equatable {
    let editorSurface = IDETheme.editorSurface
    let canvas = IDETheme.canvas
    let chassis = IDETheme.chassis
    let elevated = IDETheme.elevated
    let thumbBar = IDETheme.thumbBar
    let primary = IDETheme.primary
    let secondary = IDETheme.secondary
    let muted = IDETheme.muted
    let azure = IDETheme.azure
    let emerald = IDETheme.emerald
    let coral = IDETheme.coral
    let border = IDETheme.border
    let borderStrong = IDETheme.borderStrong
}

private struct IDEThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue = IDEThemeTokens()
}

extension EnvironmentValues {
    var ideTheme: IDEThemeTokens {
        get { self[IDEThemeEnvironmentKey.self] }
        set { self[IDEThemeEnvironmentKey.self] = newValue }
    }
}
