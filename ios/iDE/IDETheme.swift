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
