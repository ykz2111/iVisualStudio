import SwiftUI
import UIKit

/// Software-keyboard shortcut bar for the web workspace. It is the on-screen
/// counterpart of the editor strip: sticky ⌘ ⌃ ⌥ ⇧ modifiers, then one key. Hardware
/// keyboards are not used. Its geometry follows the design contract: 44 pt targets,
/// a 48 pt bar, 8 pt gaps, and colour carried by a stroke as well as the fill.
struct WebKeyBarView: View {
    @ObservedObject var controller: WebKeyController
    let onRoute: (WebKeyRoute) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .footnote) private var keyFontSize: CGFloat = 13

    private var keys: [KeyboardAccessoryKey] { IDESettings.accessoryKeys(for: .web) }
    private var modifiers: KeyboardModifierState { controller.modifiers }
    private var barHeight: CGFloat { max(IDETheme.recommendedHitTarget + 6, keyFontSize + 16) }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: IDETheme.minimumGap) {
                ForEach(keys) { key in
                    keyButton(key)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
        .frame(height: barHeight)
        .frame(maxWidth: .infinity)
        .background(IDETheme.thumbBar)
        .overlay(alignment: .top) {
            Rectangle().fill(IDETheme.border).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keyboard shortcuts for the web workspace")
    }

    private func keyButton(_ key: KeyboardAccessoryKey) -> some View {
        let isActive = isArmed(key.action)
        return Button {
            tap(key)
        } label: {
            Text(key.label)
                .font(.system(size: keyFontSize, weight: .semibold, design: .monospaced))
                .padding(.horizontal, key.label.count > 2 ? 10 : 6)
                .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                .foregroundStyle(isActive ? IDETheme.onAccent : IDETheme.primary)
                .background(
                    isActive ? IDETheme.azure : IDETheme.elevated,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(isActive ? IDETheme.azure : IDETheme.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityName(for: key))
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityHint(isModifier(key.action) ? "Arms the next key" : "")
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.12), value: isActive)
    }

    private func tap(_ key: KeyboardAccessoryKey) {
        Haptics.light()
        if key.isModifier {
            controller.toggleModifier(key.action)
            return
        }

        // A shortcut button spends any armed modifiers. A character entered by
        // the software keyboard is intercepted separately by the page bridge.
        let armed = modifiers
        controller.clearModifiers()
        onRoute(WebKeyRouter.route(for: key.action, modifiers: armed))
    }

    private func isArmed(_ action: KeyboardAccessoryAction) -> Bool {
        switch action {
        case .meta: return modifiers.meta
        case .ctrl: return modifiers.ctrl
        case .alt: return modifiers.alt
        case .shift: return modifiers.shift
        default: return false
        }
    }

    private func isModifier(_ action: KeyboardAccessoryAction) -> Bool {
        switch action {
        case .meta, .ctrl, .alt, .shift: return true
        default: return false
        }
    }

    /// VoiceOver reads the Mac name, not the glyph: "Command", "Control", "Option".
    private func accessibilityName(for key: KeyboardAccessoryKey) -> String {
        switch key.action {
        case .meta: return "Command"
        case .ctrl: return "Control"
        case .alt: return "Option"
        case .shift: return "Shift"
        case .copy: return "Copy"
        case .paste: return "Paste"
        case .cut: return "Cut"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .openPalette(let quickOpen): return quickOpen ? "Quick open" : "Command palette"
        case .dismissKeyboard: return "Hide keyboard"
        default: return key.label
        }
    }
}
