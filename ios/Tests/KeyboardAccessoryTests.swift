import Foundation

// Compile with KeyboardShortcutModels.swift and WebKeyBridge.swift; no simulator or UI required.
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

        // ⌘ is web-only: it never becomes terminal bytes, and it does not
        // suppress a typed character in the terminal.
        let meta = KeyboardModifierState(meta: true)
        precondition(meta.hasAny)
        precondition(KeyboardANSIMapper.bytes(for: .meta, modifiers: plain) == nil)
        precondition(KeyboardANSIMapper.bytes(for: .undo, modifiers: meta) == nil)
        precondition(KeyboardANSIMapper.bytes(for: .commandCombo(ctrl: false, alt: false, shift: false, character: "s"), modifiers: plain) == nil)
        precondition(KeyboardANSIMapper.bytes(forTypedText: "c", modifiers: meta) == nil)

        // Web context: defaults exist, round-trip, and carry the palette keys.
        let web = KeyboardAccessoryKey.defaults(for: .web)
        precondition(web.contains { $0.action == .meta })
        precondition(web.contains { $0.action == .openPalette(quickOpen: true) })
        precondition(web.contains { $0.action == .openPalette(quickOpen: false) })
        let webEncoded = try! JSONEncoder().encode(web)
        precondition(try! JSONDecoder().decode([KeyboardAccessoryKey].self, from: webEncoded) == web)

        // Web router: ⌘P and ⌘⇧P stay in the app; clipboard stays native.
        precondition(WebKeyRouter.route(for: .openPalette(quickOpen: true), modifiers: plain) == .palette(quickOpen: true))
        precondition(WebKeyRouter.route(for: .openPalette(quickOpen: false), modifiers: plain) == .palette(quickOpen: false))
        precondition(WebKeyRouter.route(for: .copy, modifiers: plain) == .clipboard(.copy))
        precondition(WebKeyRouter.route(for: .paste, modifiers: plain) == .clipboard(.paste))
        precondition(WebKeyRouter.route(for: .cut, modifiers: plain) == .clipboard(.cut))
        precondition(WebKeyRouter.route(for: .dismissKeyboard, modifiers: plain) == .hideKeyboard)
        precondition(WebKeyRouter.route(for: .meta, modifiers: plain) == .none)

        // ⌘S reaches the page with meta held and the right key code.
        precondition(WebKeyRouter.route(for: .commandCombo(ctrl: false, alt: false, shift: false, character: "s"), modifiers: plain)
            == .pageKey(key: "s", code: "KeyS", keyCode: 83, meta: true, ctrl: false, alt: false, shift: false))
        // ⇧⌘Z is an upper-case key with shift and meta.
        precondition(WebKeyRouter.route(for: .redo, modifiers: plain)
            == .pageKey(key: "Z", code: "KeyZ", keyCode: 90, meta: true, ctrl: false, alt: false, shift: true))
        // ⌃` keeps its control flag and backquote code.
        precondition(WebKeyRouter.route(for: .controlCombo(ctrl: true, alt: false, shift: false, character: "`"), modifiers: plain)
            == .pageKey(key: "`", code: "Backquote", keyCode: 192, meta: false, ctrl: true, alt: false, shift: false))
        // A symbol snippet with no modifier inserts text rather than a chord.
        precondition(WebKeyRouter.route(for: .snippet("{"), modifiers: plain) == .text("{"))
        // A typed letter with ⌘ armed is a chord, not text.
        precondition(WebKeyRouter.route(forTypedText: "k", modifiers: meta)
            == .pageKey(key: "k", code: "KeyK", keyCode: 75, meta: true, ctrl: false, alt: false, shift: false))
        precondition(WebKeyRouter.route(forTypedText: "p", modifiers: meta) == .palette(quickOpen: true))
        precondition(WebKeyRouter.route(forTypedText: "p", modifiers: KeyboardModifierState(shift: true, meta: true))
            == .palette(quickOpen: false))
        precondition(WebKeyRouter.route(forTypedText: "k", modifiers: plain) == .none)

        // The injected script is JSON-encoded, so a quote in the key cannot break out.
        let script = WebKeyRouter.keyScript(key: "\"", code: "Quote", keyCode: 222, meta: true, ctrl: false, alt: false, shift: false)
        precondition(script.contains("\\\""))
        precondition(script.hasPrefix("window.__ideSendKey && window.__ideSendKey("))
        let modifierScript = WebKeyRouter.modifierScript(meta)
        precondition(modifierScript.contains("window.__ideSetModifiers"))
        precondition(modifierScript.contains("\"meta\":true"))
        precondition(WebKeyRouter.clipboardScript(.cut).contains("window.__ideClipboard(\"cut\")"))
        precondition(WebBridgeScript.source.contains("beforeinput"))
        precondition(WebBridgeScript.source.contains("clipboardResult"))

        // Codable round-trip for user custom shortcuts
        let defaults = KeyboardAccessoryKey.defaults(for: .editor)
        let encoded = try! JSONEncoder().encode(defaults)
        let decoded = try! JSONDecoder().decode([KeyboardAccessoryKey].self, from: encoded)
        precondition(decoded == defaults)
        precondition(KeyboardAccessoryKey.defaults(for: .terminal).contains { $0.label == "^C" })

        print("Passed keyboard accessory, web routing, and bridge assertions")
    }
}
