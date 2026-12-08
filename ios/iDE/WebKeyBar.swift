import SwiftUI
import UIKit

/// Software-keyboard shortcut bar for the web workspace. It is the on-screen
/// counterpart of the editor strip: sticky ⌘ ⌃ ⌥ ⇧ modifiers, then one key. Hardware
/// keyboards are not used. Its geometry follows the design contract: 44 pt targets,
/// a 48 pt bar, 8 pt gaps, and colour carried by a stroke as well as the fill.
struct WebKeyBarView: View {
    @ObservedObject var controller: WebKeyController
    let onRoute: (WebKeyRoute) -> Void

    @State private var modifiers = KeyboardModifierState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var keys: [KeyboardAccessoryKey] { IDESettings.accessoryKeys(for: .web) }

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
        .frame(height: IDETheme.recommendedHitTarget + 6)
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
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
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
        switch key.action {
        case .meta:
            modifiers.meta.toggle()
        case .ctrl:
            modifiers.ctrl.toggle()
        case .alt:
            modifiers.alt.toggle()
        case .shift:
            modifiers.shift.toggle()
        default:
            // The key spends the armed modifiers, then they clear.
            let armed = modifiers
            modifiers.clearAll()
            onRoute(WebKeyRouter.route(for: key.action, modifiers: armed))
        }
    }

    /// A typed character from the software keyboard, with modifiers armed, is a chord.
    /// Called by the host when the software keyboard inserts text while armed.
    static func routeTyped(_ text: String, armed: KeyboardModifierState) -> WebKeyRoute {
        WebKeyRouter.route(forTypedText: text, modifiers: armed)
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
