import SwiftUI

/// Release scope for the private beta. A single static definition, not a user
/// toggle or remote flag: features switched off here stay in the source and in
/// stored user data, but no route can present or execute them.
enum BetaScope {
    /// lpBOT (AI assist) and language-server tools. Off for the core beta.
    static let aiAndLanguageEnabled = false
    /// Native GitLab sign-in and its provider routes. Off for the core beta;
    /// the explicit Advanced Web IDE links remain.
    static let nativeGitLabEnabled = false
}

/// App-level preferences. Deliberately a small `UserDefaults` facade rather than
/// a settings framework: six keys, no migrations, no surprises.
enum IDESettings {
    private static let hapticsKey = "ide.haptics.enabled"
    private static let codeSizeKey = "ide.editor.codeSize"
    private static let themeKey = "ide.theme"
    private static let advancedWebKey = "ide.advanced.webview"
    private static let webURLKey = "ide.advanced.webURL"
    private static let onboardingKey = "ide.onboarding.complete"
    private static let editorAccessoryKeysKey = "ide.keyboard.editorKeys"
    private static let terminalAccessoryKeysKey = "ide.keyboard.terminalKeys"
    private static let webAccessoryKeysKey = "ide.keyboard.webKeys"
    private static let accessoryToolbarEnabledKey = "ide.keyboard.toolbarEnabled"

    static var hapticsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: hapticsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: hapticsKey) }
    }

    /// The app-wide palette (Machined Obsidian by default).
    static var theme: IDEThemeName {
        get {
            IDEThemeName(rawValue: UserDefaults.standard.string(forKey: themeKey) ?? "") ?? .obsidian
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: themeKey) }
    }

    static var codeSize: Double {
        get {
            let stored = UserDefaults.standard.double(forKey: codeSizeKey)
            return stored > 0 ? stored : Double(IDETheme.codeSize)
        }
        set { UserDefaults.standard.set(newValue, forKey: codeSizeKey) }
    }

    /// App Store posture (build plan §5): the webview is never the default
    /// surface, so it stays behind this toggle.
    static var advancedWebEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: advancedWebKey) }
        set { UserDefaults.standard.set(newValue, forKey: advancedWebKey) }
    }

    static var advancedWebURL: String {
        get { UserDefaults.standard.string(forKey: webURLKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: webURLKey) }
    }

    static var onboardingComplete: Bool {
        get { UserDefaults.standard.bool(forKey: onboardingKey) }
        set { UserDefaults.standard.set(newValue, forKey: onboardingKey) }
    }

    static var keyboardToolbarEnabled: Bool {
        get { UserDefaults.standard.object(forKey: accessoryToolbarEnabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: accessoryToolbarEnabledKey) }
    }

    static func accessoryKeys(for context: KeyboardAccessoryContext) -> [KeyboardAccessoryKey] {
        let key = storageKey(for: context)
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([KeyboardAccessoryKey].self, from: data),
              !decoded.isEmpty else {
            return KeyboardAccessoryKey.defaults(for: context)
        }
        return decoded
    }

    static func setAccessoryKeys(_ keys: [KeyboardAccessoryKey], for context: KeyboardAccessoryContext) {
        let storageKey = storageKey(for: context)
        guard let data = try? JSONEncoder().encode(keys) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
        NotificationCenter.default.post(name: .ideKeyboardAccessoryChanged, object: context)
    }

    static func resetAccessoryKeys(for context: KeyboardAccessoryContext) {
        let storageKey = storageKey(for: context)
        UserDefaults.standard.removeObject(forKey: storageKey)
        NotificationCenter.default.post(name: .ideKeyboardAccessoryChanged, object: context)
    }

    private static func storageKey(for context: KeyboardAccessoryContext) -> String {
        switch context {
        case .editor: return editorAccessoryKeysKey
        case .terminal: return terminalAccessoryKeysKey
        case .web: return webAccessoryKeysKey
        }
    }
}

extension Notification.Name {
    static let ideKeyboardAccessoryChanged = Notification.Name("ide.keyboardAccessoryChanged")
}
