import Foundation

// Compile with ios/iDE/KeyboardShortcutModels.swift. No simulator or UI required.
@main
enum KeyboardAccessoryTests {
    static func main() {
        let plain = KeyboardModifierState()
        let ctrl = KeyboardModifierState(ctrl: true)
        let alt = KeyboardModifierState(alt: true)
        let shift = KeyboardModifierState(shift: true)
        let ctrlShift = KeyboardModifierState(ctrl: true, shift: true)

        // Basic control & navigation sequences
        precondition(KeyboardANSIMapper.bytes(for: .esc, modifiers: plain) == Data([0x1B]))
        precondition(KeyboardANSIMapper.bytes(for: .tab, modifiers: plain) == Data([0x09]))
        precondition(KeyboardANSIMapper.bytes(for: .tab, modifiers: shift) == Data("\u{1B}[Z".utf8))
        precondition(KeyboardANSIMapper.bytes(for: .enter, modifiers: plain) == Data([0x0D]))
        precondition(KeyboardANSIMapper.bytes(for: .enter, modifiers: alt) == Data([0x1B, 0x0D]))

        // Arrow keys + xterm modifiers
        precondition(KeyboardANSIMapper.bytes(for: .up, modifiers: plain) == Data("\u{1B}[A".utf8))
        precondition(KeyboardANSIMapper.bytes(for: .down, modifiers: plain) == Data("\u{1B}[B".utf8))
        precondition(KeyboardANSIMapper.bytes(for: .right, modifiers: plain) == Data("\u{1B}[C".utf8))
        precondition(KeyboardANSIMapper.bytes(for: .left, modifiers: plain) == Data("\u{1B}[D".utf8))
        precondition(KeyboardANSIMapper.bytes(for: .up, modifiers: ctrl) == Data("\u{1B}[1;5A".utf8))
        precondition(KeyboardANSIMapper.bytes(for: .right, modifiers: alt) == Data("\u{1B}[1;3C".utf8))
        precondition(KeyboardANSIMapper.bytes(for: .left, modifiers: ctrlShift) == Data("\u{1B}[1;6D".utf8))

        // Sticky Ctrl + typed character
        precondition(KeyboardANSIMapper.bytes(forTypedText: "c", modifiers: ctrl) == Data([0x03]))
        precondition(KeyboardANSIMapper.bytes(forTypedText: "d", modifiers: ctrl) == Data([0x04]))
        precondition(KeyboardANSIMapper.bytes(forTypedText: "l", modifiers: ctrl) == Data([0x0C]))
        precondition(KeyboardANSIMapper.bytes(forTypedText: "z", modifiers: ctrl) == Data([0x1A]))
        precondition(KeyboardANSIMapper.bytes(forTypedText: "f", modifiers: alt) == Data("\u{1B}f".utf8))
        precondition(KeyboardANSIMapper.bytes(forTypedText: "x", modifiers: plain) == nil)

        // Direct combo actions (^C, ^D, ^L)
        let ctrlC = KeyboardAccessoryAction.controlCombo(ctrl: true, alt: false, shift: false, character: "c")
        precondition(KeyboardANSIMapper.bytes(for: ctrlC, modifiers: plain) == Data([0x03]))

        // Codable round-trip for user custom shortcuts
        let defaults = KeyboardAccessoryKey.defaults(for: .editor)
        let encoded = try! JSONEncoder().encode(defaults)
        let decoded = try! JSONDecoder().decode([KeyboardAccessoryKey].self, from: encoded)
        precondition(decoded == defaults)
        precondition(KeyboardAccessoryKey.defaults(for: .terminal).contains { $0.label == "^C" })

        print("Passed 21 keyboard accessory and ANSI mapping assertions")
    }
}
