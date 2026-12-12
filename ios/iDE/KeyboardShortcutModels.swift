import Foundation

enum KeyboardAccessoryContext: String, Codable, CaseIterable, Hashable {
    case editor
    case terminal
    case web
}

struct KeyboardModifierState: Equatable, Hashable {
    var ctrl = false
    var alt = false
    var shift = false
    /// The ⌘ key. Only the on-screen bar sends it; a hardware keyboard is not used.
    var meta = false

    var hasAny: Bool { ctrl || alt || shift || meta }

    mutating func clearAll() {
        ctrl = false
        alt = false
        shift = false
        meta = false
    }
}

enum KeyboardAccessoryAction: Codable, Equatable, Hashable {
    case ctrl
    case alt
    case shift
    case meta
    case esc
    case tab
    case enter
    case up
    case down
    case left
    case right
    case snippet(String)
    case controlCombo(ctrl: Bool, alt: Bool, shift: Bool, character: String)
    /// A Mac shortcut sent to a web host as a chord: ⌘ + optional modifiers + one key.
    case commandCombo(ctrl: Bool, alt: Bool, shift: Bool, character: String)
    /// Opens the native command palette rather than sending anything to the host.
    case openPalette(quickOpen: Bool)
    case copy
    case paste
    case cut
    case undo
    case redo
    case dismissKeyboard
}

struct KeyboardAccessoryKey: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var label: String
    var systemImage: String?
    var action: KeyboardAccessoryAction

    var isModifier: Bool {
        switch action {
        case .ctrl, .alt, .shift, .meta: return true
        default: return false
        }
    }

    static let defaultEditorKeys: [KeyboardAccessoryKey] = [
        .init(id: "ed-esc", label: "Esc", systemImage: nil, action: .esc),
        .init(id: "ed-ctrl", label: "Ctrl", systemImage: nil, action: .ctrl),
        .init(id: "ed-alt", label: "Opt", systemImage: nil, action: .alt),
        .init(id: "ed-shift", label: "Shift", systemImage: "shift", action: .shift),
        .init(id: "ed-tab", label: "Tab", systemImage: "arrow.right.to.line", action: .tab),
        .init(id: "ed-enter", label: "Enter", systemImage: "return", action: .enter),
        .init(id: "ed-left", label: "Left", systemImage: "chevron.left", action: .left),
        .init(id: "ed-down", label: "Down", systemImage: "chevron.down", action: .down),
        .init(id: "ed-up", label: "Up", systemImage: "chevron.up", action: .up),
        .init(id: "ed-right", label: "Right", systemImage: "chevron.right", action: .right),
        .init(id: "ed-braces", label: "{}", systemImage: nil, action: .snippet("{}")),
        .init(id: "ed-parens", label: "()", systemImage: nil, action: .snippet("()")),
        .init(id: "ed-brackets", label: "[]", systemImage: nil, action: .snippet("[]")),
        .init(id: "ed-arrow", label: "=>", systemImage: nil, action: .snippet("=>")),
        .init(id: "ed-semi", label: ";", systemImage: nil, action: .snippet(";")),
        .init(id: "ed-undo", label: "Undo", systemImage: "arrow.uturn.backward", action: .undo),
        .init(id: "ed-redo", label: "Redo", systemImage: "arrow.uturn.forward", action: .redo),
        .init(id: "ed-hide", label: "Hide", systemImage: "keyboard.chevron.compact.down", action: .dismissKeyboard)
    ]

    static let defaultTerminalKeys: [KeyboardAccessoryKey] = [
        .init(id: "tr-esc", label: "Esc", systemImage: nil, action: .esc),
        .init(id: "tr-ctrl", label: "Ctrl", systemImage: nil, action: .ctrl),
        .init(id: "tr-alt", label: "Opt", systemImage: nil, action: .alt),
        .init(id: "tr-shift", label: "Shift", systemImage: "shift", action: .shift),
        .init(id: "tr-tab", label: "Tab", systemImage: "arrow.right.to.line", action: .tab),
        .init(id: "tr-enter", label: "Enter", systemImage: "return", action: .enter),
        .init(id: "tr-left", label: "Left", systemImage: "chevron.left", action: .left),
        .init(id: "tr-down", label: "Down", systemImage: "chevron.down", action: .down),
        .init(id: "tr-up", label: "Up", systemImage: "chevron.up", action: .up),
        .init(id: "tr-right", label: "Right", systemImage: "chevron.right", action: .right),
        .init(id: "tr-ctrlc", label: "^C", systemImage: nil, action: .controlCombo(ctrl: true, alt: false, shift: false, character: "c")),
        .init(id: "tr-ctrld", label: "^D", systemImage: nil, action: .controlCombo(ctrl: true, alt: false, shift: false, character: "d")),
        .init(id: "tr-ctrll", label: "^L", systemImage: nil, action: .controlCombo(ctrl: true, alt: false, shift: false, character: "l")),
        .init(id: "tr-pipe", label: "|", systemImage: nil, action: .snippet("|")),
        .init(id: "tr-slash", label: "/", systemImage: nil, action: .snippet("/")),
        .init(id: "tr-tilde", label: "~", systemImage: nil, action: .snippet("~")),
        .init(id: "tr-hide", label: "Hide", systemImage: "keyboard.chevron.compact.down", action: .dismissKeyboard)
    ]

    /// Web workspace keys, for the software keyboard only. Every chord is a
    /// real macOS VS Code binding; `⌘P` and `⌘⇧P` open the native palette.
    static let defaultWebKeys: [KeyboardAccessoryKey] = [
        .init(id: "wb-meta", label: "⌘", systemImage: nil, action: .meta),
        .init(id: "wb-ctrl", label: "Ctrl", systemImage: nil, action: .ctrl),
        .init(id: "wb-alt", label: "Opt", systemImage: nil, action: .alt),
        .init(id: "wb-shift", label: "Shift", systemImage: "shift", action: .shift),
        .init(id: "wb-esc", label: "Esc", systemImage: nil, action: .esc),
        .init(id: "wb-tab", label: "Tab", systemImage: "arrow.right.to.line", action: .tab),
        .init(id: "wb-copy", label: "⌘C", systemImage: "doc.on.doc", action: .copy),
        .init(id: "wb-paste", label: "⌘V", systemImage: "doc.on.clipboard", action: .paste),
        .init(id: "wb-cut", label: "⌘X", systemImage: "scissors", action: .cut),
        .init(id: "wb-undo", label: "⌘Z", systemImage: "arrow.uturn.backward", action: .undo),
        .init(id: "wb-redo", label: "⇧⌘Z", systemImage: "arrow.uturn.forward", action: .redo),
        .init(id: "wb-save", label: "⌘S", systemImage: nil, action: .commandCombo(ctrl: false, alt: false, shift: false, character: "s")),
        .init(id: "wb-find", label: "⌘F", systemImage: nil, action: .commandCombo(ctrl: false, alt: false, shift: false, character: "f")),
        .init(id: "wb-comment", label: "⌘/", systemImage: nil, action: .commandCombo(ctrl: false, alt: false, shift: false, character: "/")),
        .init(id: "wb-close", label: "⌘W", systemImage: nil, action: .commandCombo(ctrl: false, alt: false, shift: false, character: "w")),
        .init(id: "wb-terminal", label: "⌃`", systemImage: nil, action: .controlCombo(ctrl: true, alt: false, shift: false, character: "`")),
        .init(id: "wb-quick", label: "⌘P", systemImage: "magnifyingglass", action: .openPalette(quickOpen: true)),
        .init(id: "wb-commands", label: "⌘⇧P", systemImage: "command", action: .openPalette(quickOpen: false)),
        .init(id: "wb-left", label: "Left", systemImage: "chevron.left", action: .left),
        .init(id: "wb-down", label: "Down", systemImage: "chevron.down", action: .down),
        .init(id: "wb-up", label: "Up", systemImage: "chevron.up", action: .up),
        .init(id: "wb-right", label: "Right", systemImage: "chevron.right", action: .right),
        .init(id: "wb-hide", label: "Hide", systemImage: "keyboard.chevron.compact.down", action: .dismissKeyboard)
    ]

    static func defaults(for context: KeyboardAccessoryContext) -> [KeyboardAccessoryKey] {
        switch context {
        case .editor: return defaultEditorKeys
        case .terminal: return defaultTerminalKeys
        case .web: return defaultWebKeys
        }
    }
}

/// Translates accessory actions and sticky modifier + character inputs into
/// VT100 / ANSI escape sequences for SSH terminal sessions.
enum KeyboardANSIMapper {
    static func bytes(for action: KeyboardAccessoryAction, modifiers: KeyboardModifierState) -> Data? {
        switch action {
        case .ctrl, .alt, .shift, .meta, .undo, .redo, .copy, .paste, .cut, .openPalette, .dismissKeyboard:
            return nil
        case .commandCombo:
            // ⌘ has no terminal meaning; the terminal context never offers these keys.
            return nil
        case .esc:
            return Data([0x1B])
        case .tab:
            return modifiers.shift ? Data("\u{1B}[Z".utf8) : Data([0x09])
        case .enter:
            let base = Data([0x0D])
            return modifiers.alt ? Data([0x1B]) + base : base
        case .up:
            return arrowSequence(letter: "A", modifiers: modifiers)
        case .down:
            return arrowSequence(letter: "B", modifiers: modifiers)
        case .right:
            return arrowSequence(letter: "C", modifiers: modifiers)
        case .left:
            return arrowSequence(letter: "D", modifiers: modifiers)
        case .snippet(let text):
            guard !modifiers.hasAny else {
                if text.count == 1, let first = text.first {
                    return bytes(forCharacter: first, modifiers: modifiers)
                }
                return Data(text.utf8)
            }
            return Data(text.utf8)
        case .controlCombo(let ctrl, let alt, let shift, let character):
            guard let first = character.first else { return nil }
            let comboMods = KeyboardModifierState(ctrl: ctrl, alt: alt, shift: shift)
            return bytes(forCharacter: first, modifiers: comboMods)
        }
    }

    static func bytes(forTypedText text: String, modifiers: KeyboardModifierState) -> Data? {
        // ⌘ is web-only: a terminal session never sends it, so it is not a terminal modifier.
        guard modifiers.ctrl || modifiers.alt || modifiers.shift else { return nil }
        if text == "\n" || text == "\r" {
            return modifiers.alt ? Data([0x1B, 0x0D]) : Data([0x0D])
        }
        guard text.count == 1, let char = text.first else {
            return Data(text.utf8)
        }
        return bytes(forCharacter: char, modifiers: modifiers)
    }

    static func bytes(forCharacter character: Character, modifiers: KeyboardModifierState) -> Data {
        var working = String(character)
        if modifiers.shift {
            working = working.uppercased()
        }

        var payload: [UInt8]
        if modifiers.ctrl, let byte = controlByte(for: working) {
            payload = [byte]
        } else {
            payload = Array(working.utf8)
        }

        if modifiers.alt {
            return Data([0x1B] + payload)
        }
        return Data(payload)
    }

    private static func arrowSequence(letter: String, modifiers: KeyboardModifierState) -> Data {
        let code = xtermModifierParameter(modifiers)
        if code == 1 {
            return Data("\u{1B}[\(letter)".utf8)
        }
        return Data("\u{1B}[1;\(code)\(letter)".utf8)
    }

    private static func xtermModifierParameter(_ modifiers: KeyboardModifierState) -> Int {
        var mask = 0
        if modifiers.shift { mask |= 1 }
        if modifiers.alt { mask |= 2 }
        if modifiers.ctrl { mask |= 4 }
        return mask == 0 ? 1 : mask + 1
    }

    /// Maps ASCII control characters (`A`–`Z`, `[`, `\`, `]`, `^`, `_`, `@`, space)
    /// to standard 7-bit control codes (`0x00`–`0x1F`).
    private static func controlByte(for string: String) -> UInt8? {
        guard let scalar = string.unicodeScalars.first, string.unicodeScalars.count == 1 else { return nil }
        let value = scalar.value
        switch value {
        case 0x40...0x5F: // '@' .. '_'
            return UInt8(value - 0x40)
        case 0x61...0x7A: // 'a' .. 'z'
            return UInt8(value - 0x60)
        case 0x20: // space -> NUL
            return 0x00
        case 0x3F: // '?' -> DEL
            return 0x7F
        default:
            return nil
        }
    }
}
