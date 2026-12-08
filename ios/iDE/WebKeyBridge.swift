import Foundation

/// What the web host should receive for one on-screen key, and what the app
/// does itself. Pure logic so the mapping is testable without a WKWebView.
enum WebKeyRoute: Equatable {
    /// Dispatch a keyboard event to the focused element of the host page.
    case pageKey(key: String, code: String, keyCode: Int, meta: Bool, ctrl: Bool, alt: Bool, shift: Bool)
    /// Insert literal text (symbols and snippets) through the page.
    case text(String)
    /// Read or write the native pasteboard instead of the page.
    case clipboard(ClipboardOp)
    /// Present the native command palette.
    case palette(quickOpen: Bool)
    /// Dismiss the software keyboard.
    case hideKeyboard
    /// Armed modifiers only; nothing is sent yet.
    case none
}

enum ClipboardOp: Equatable { case copy, paste, cut }

enum WebKeyRouter {
    /// Maps one accessory action, with the modifiers armed when it was tapped,
    /// to the route the app takes. ⌘P and ⌘⇧P never reach the page.
    static func route(for action: KeyboardAccessoryAction, modifiers: KeyboardModifierState) -> WebKeyRoute {
        switch action {
        case .ctrl, .alt, .shift, .meta:
            return .none
        case .openPalette(let quickOpen):
            return .palette(quickOpen: quickOpen)
        case .copy:
            return .clipboard(.copy)
        case .paste:
            return .clipboard(.paste)
        case .cut:
            return .clipboard(.cut)
        case .dismissKeyboard:
            return .hideKeyboard
        case .undo:
            return pageKey("z", code: "KeyZ", keyCode: 90, modifiers: KeyboardModifierState(meta: true))
        case .redo:
            return pageKey("z", code: "KeyZ", keyCode: 90, modifiers: KeyboardModifierState(meta: true, shift: true))
        case .esc:
            return pageKey("Escape", code: "Escape", keyCode: 27, modifiers: modifiers)
        case .tab:
            return pageKey("Tab", code: "Tab", keyCode: 9, modifiers: modifiers)
        case .enter:
            return pageKey("Enter", code: "Enter", keyCode: 13, modifiers: modifiers)
        case .up:
            return pageKey("ArrowUp", code: "ArrowUp", keyCode: 38, modifiers: modifiers)
        case .down:
            return pageKey("ArrowDown", code: "ArrowDown", keyCode: 40, modifiers: modifiers)
        case .left:
            return pageKey("ArrowLeft", code: "ArrowLeft", keyCode: 37, modifiers: modifiers)
        case .right:
            return pageKey("ArrowRight", code: "ArrowRight", keyCode: 39, modifiers: modifiers)
        case .snippet(let text):
            // A snippet with a modifier armed is a chord on its single character.
            if modifiers.hasAny, text.count == 1, let character = text.first {
                return chord(String(character), modifiers: modifiers)
            }
            return .text(text)
        case .controlCombo(let ctrl, let alt, let shift, let character):
            return chord(character, modifiers: KeyboardModifierState(ctrl: ctrl, alt: alt, shift: shift))
        case .commandCombo(let ctrl, let alt, let shift, let character):
            return chord(character, modifiers: KeyboardModifierState(ctrl: ctrl, alt: alt, shift: shift, meta: true))
        }
    }

    /// A character typed on the software keyboard while a modifier is armed.
    static func route(forTypedText text: String, modifiers: KeyboardModifierState) -> WebKeyRoute {
        guard modifiers.hasAny, text.count == 1, let character = text.first else {
            return modifiers.hasAny ? .text(text) : .none
        }
        return chord(String(character), modifiers: modifiers)
    }

    private static func pageKey(_ key: String, code: String, keyCode: Int, modifiers: KeyboardModifierState) -> WebKeyRoute {
        .pageKey(key: key, code: code, keyCode: keyCode, meta: modifiers.meta,
                 ctrl: modifiers.ctrl, alt: modifiers.alt, shift: modifiers.shift)
    }

    /// A single character with modifiers. Letters use their KeyboardEvent code and
    /// the upper-case key when shift is held, so the page sees the chord as typed.
    private static func chord(_ character: String, modifiers: KeyboardModifierState) -> WebKeyRoute {
        let lower = character.lowercased()
        let key = modifiers.shift ? character.uppercased() : lower
        let code = keyCode(for: lower)
        return .pageKey(key: key, code: code.name, keyCode: code.value,
                        meta: modifiers.meta, ctrl: modifiers.ctrl, alt: modifiers.alt, shift: modifiers.shift)
    }

    private static func keyCode(for character: String) -> (name: String, value: Int) {
        switch character {
        case "a"..."z":
            let scalar = character.unicodeScalars.first!.value
            return ("Key\(character.uppercased())", Int(scalar) - 32)
        case "0"..."9":
            let scalar = character.unicodeScalars.first!.value
            return ("Digit\(character)", Int(scalar))
        case "/": return ("Slash", 191)
        case "`": return ("Backquote", 192)
        case ";": return ("Semicolon", 186)
        case "=": return ("Equal", 187)
        case ",": return ("Comma", 188)
        case ".": return ("Period", 190)
        case "-": return ("Minus", 189)
        case "[": return ("BracketLeft", 219)
        case "]": return ("BracketRight", 221)
        case "\\": return ("Backslash", 220)
        case "'": return ("Quote", 222)
        case " ": return ("Space", 32)
        default: return ("Unidentified", 0)
        }
    }

    /// The script the bridge runs for one `pageKey` route. Returns a boolean:
    /// true when the page called `preventDefault`, so the host handled the key.
    /// The key payload is JSON-encoded, never interpolated as raw script text.
    static func keyScript(key: String, code: String, keyCode: Int, meta: Bool, ctrl: Bool, alt: Bool, shift: Bool) -> String {
        let payload: [String: Any] = [
            "key": key, "code": code, "keyCode": keyCode,
            "metaKey": meta, "ctrlKey": ctrl, "altKey": alt, "shiftKey": shift
        ]
        let json = (try? JSONSerialization.data(withJSONObject: payload)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return "window.__ideSendKey && window.__ideSendKey(\(json));"
    }

    /// Inserts literal text through the page's focused editable element.
    static func textScript(_ text: String) -> String {
        let encoded = (try? JSONSerialization.data(withJSONObject: [text], options: [])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return "window.__ideInsertText && window.__ideInsertText(\(encoded)[0]);"
    }
}

/// The page-side bridge. Injected once per page load. It only dispatches events
/// and inserts text; it never reads page content and never touches the network.
enum WebBridgeScript {
    static let source = """
    (function () {
      if (window.__ideBridgeInstalled) { return; }
      window.__ideBridgeInstalled = true;
      window.__ideSendKey = function (spec) {
        var target = document.activeElement || document.body;
        var init = {
          key: spec.key, code: spec.code, keyCode: spec.keyCode, which: spec.keyCode,
          metaKey: !!spec.metaKey, ctrlKey: !!spec.ctrlKey,
          altKey: !!spec.altKey, shiftKey: !!spec.shiftKey,
          bubbles: true, cancelable: true, composed: true
        };
        var down = new KeyboardEvent('keydown', init);
        var handled = !target.dispatchEvent(down);
        target.dispatchEvent(new KeyboardEvent('keyup', init));
        return handled;
      };
      window.__ideInsertText = function (text) {
        var target = document.activeElement;
        if (!target) { return false; }
        if (target.isContentEditable || target.tagName === 'TEXTAREA' || target.tagName === 'INPUT') {
          return document.execCommand('insertText', false, text);
        }
        return false;
      };
    })();
    """
}
