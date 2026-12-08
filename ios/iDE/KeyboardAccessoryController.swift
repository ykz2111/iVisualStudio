import Combine
import Foundation

@MainActor
protocol KeyboardInputTarget: AnyObject {
    func handleAccessoryAction(_ action: KeyboardAccessoryAction, modifiers: KeyboardModifierState)
    func handleModifiedTypedText(_ text: String, modifiers: KeyboardModifierState) -> Bool
}

/// Manages sticky/one-shot modifiers (`Ctrl`, `Opt`, `Shift`), customizable key
/// ordering, and routing to the active editor or terminal responder.
@MainActor
final class KeyboardAccessoryController: ObservableObject {
    let context: KeyboardAccessoryContext

    @Published var modifiers = KeyboardModifierState()
    @Published private(set) var keys: [KeyboardAccessoryKey]

    weak var target: KeyboardInputTarget?
    var onOpenCustomizer: (() -> Void)?

    private var reloadCancellable: AnyCancellable?

    init(context: KeyboardAccessoryContext) {
        self.context = context
        self.keys = IDESettings.accessoryKeys(for: context)
        self.reloadCancellable = NotificationCenter.default
            .publisher(for: .ideKeyboardAccessoryChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.reloadKeys()
            }
    }

    func reloadKeys() {
        keys = IDESettings.accessoryKeys(for: context)
    }

    func isModifierActive(_ action: KeyboardAccessoryAction) -> Bool {
        switch action {
        case .ctrl: return modifiers.ctrl
        case .alt: return modifiers.alt
        case .shift: return modifiers.shift
        case .meta: return modifiers.meta
        default: return false
        }
    }

    func trigger(_ key: KeyboardAccessoryKey) {
        Haptics.light()
        switch key.action {
        case .ctrl:
            modifiers.ctrl.toggle()
        case .alt:
            modifiers.alt.toggle()
        case .shift:
            modifiers.shift.toggle()
        case .meta:
            modifiers.meta.toggle()
        default:
            let active = modifiers
            modifiers.clearAll()
            target?.handleAccessoryAction(key.action, modifiers: active)
        }
    }

    func interceptTypedText(_ text: String) -> Bool {
        guard modifiers.hasAny else { return false }
        let active = modifiers
        modifiers.clearAll()
        return target?.handleModifiedTypedText(text, modifiers: active) ?? false
    }
}
