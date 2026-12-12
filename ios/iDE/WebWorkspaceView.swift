import SwiftUI
import UIKit
import WebKit
import Combine

/// S14 · Fallback webview. Deliberately not the default surface: it exists for
/// hosts with no native transport, and it labels itself as advanced.
struct WebWorkspaceView: View {
    let urlString: String

    @State private var isLoading = true
    @State private var error: String?
    @State private var reloadToken = UUID()
    @State private var externalURL: URL?
    @State private var showPalette = false
    @State private var paletteQuickOpen = false
    @State private var keyboardVisible = false
    @StateObject private var keys = WebKeyController()
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var host: String {
        URL(string: urlString)?.host ?? "remote"
    }

    var body: some View {
        ZStack {
            IDETheme.editorSurface.ignoresSafeArea()
            WebView(
                urlString: urlString,
                reloadToken: reloadToken,
                isLoading: $isLoading,
                error: $error,
                onExternalURL: { externalURL = $0 },
                controller: keys
            )
                .ignoresSafeArea(edges: .bottom)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "globe")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(IDETheme.secondary)
                Text(host)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if isLoading {
                    Text("Opening…")
                        .font(.system(size: 12))
                        .foregroundStyle(IDETheme.secondary)
                }
                Button {
                    paletteQuickOpen = false
                    showPalette = true
                    Haptics.light()
                } label: {
                    Image(systemName: "command")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                }
                .buttonStyle(.plain)
                .foregroundStyle(IDETheme.primary)
                .accessibilityLabel("Command palette")
                .accessibilityHint("Runs a native command in this web workspace")
                Button {
                    isLoading = true
                    reloadToken = UUID()
                    Haptics.light()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                }
                .buttonStyle(.plain)
                .foregroundStyle(IDETheme.primary)
                .accessibilityLabel("Reload")
            }
            .padding(.horizontal, IDETheme.pageGutter)
            .frame(height: 44)
            .background(IDETheme.chassis)
            .overlay(alignment: .bottom) { Rectangle().fill(IDETheme.elevated).frame(height: 1) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if IDESettings.keyboardToolbarEnabled && keyboardVisible {
                WebKeyBarView(controller: keys) { route in
                    handle(route)
                }
                .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if let error {
                Text(error)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(IDETheme.coral.opacity(0.08))
            }
        }
        .overlay(alignment: .bottom) {
            if let notice = keys.notice {
                Text(notice)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .padding(10)
                    .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.bottom, 64)
                    .accessibilityLabel(notice)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            updateKeyboardVisibility(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            updateKeyboardVisibility(false)
        }
        .onChange(of: keys.paletteRequest?.id) { _, _ in
            guard let request = keys.takePaletteRequest() else { return }
            paletteQuickOpen = request.quickOpen
            showPalette = true
        }
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .sheet(isPresented: $showPalette) {
            CommandPaletteSheet(
                workspace: nil,
                commands: paletteCommands,
                onSelectFile: { _ in },
                title: paletteQuickOpen ? "Quick Actions" : "Command Palette",
                searchPrompt: paletteQuickOpen ? "Search workspace actions" : "Type a command"
            )
        }
        .alert("Open externally?", isPresented: Binding(
            get: { externalURL != nil },
            set: { if !$0 { externalURL = nil } }
        )) {
            Button("Open") {
                if let externalURL { openURL(externalURL) }
                externalURL = nil
            }
            Button("Cancel", role: .cancel) { externalURL = nil }
        } message: {
            Text(externalURL?.absoluteString ?? "")
        }
    }

    /// The command sheet is native and searchable. Quick Actions is a separate
    /// compact list because remote file names are not available to the host app.
    private var paletteCommands: [CommandPaletteSheet.Command] {
        let quickOpen = CommandPaletteSheet.Command(
            id: "web-quick",
            title: "Quick Open in workspace",
            subtitle: "Sends ⌘P to the page; host support may vary",
            systemImage: "magnifyingglass",
            shortcut: "⌘P",
            accent: IDETheme.azure
        ) {
            send(.commandCombo(ctrl: false, alt: false, shift: false, character: "p"))
        }
        let reload = CommandPaletteSheet.Command(
            id: "web-reload",
            title: "Reload page",
            subtitle: "Reloads this web workspace",
            systemImage: "arrow.clockwise",
            shortcut: nil,
            accent: IDETheme.secondary
        ) {
            isLoading = true
            reloadToken = UUID()
        }
        guard !paletteQuickOpen else { return [quickOpen, reload] }
        return [
            .init(id: "web-commands", title: "Command Palette in workspace", subtitle: "Send ⌘⇧P to the workspace", systemImage: "command", shortcut: "⌘⇧P", accent: IDETheme.azure) {
                send(.commandCombo(ctrl: false, alt: false, shift: true, character: "p"))
            },
            .init(id: "web-find", title: "Find", subtitle: "Send ⌘F to the workspace", systemImage: "text.magnifyingglass", shortcut: "⌘F", accent: IDETheme.azure) {
                send(.commandCombo(ctrl: false, alt: false, shift: false, character: "f"))
            },
            .init(id: "web-save", title: "Save", subtitle: "Send ⌘S to the workspace", systemImage: "square.and.arrow.down", shortcut: "⌘S", accent: IDETheme.emerald) {
                send(.commandCombo(ctrl: false, alt: false, shift: false, character: "s"))
            },
            .init(id: "web-terminal", title: "Toggle Terminal", subtitle: "Send ⌃` to the workspace", systemImage: "terminal", shortcut: "⌃`", accent: IDETheme.emerald) {
                send(.controlCombo(ctrl: true, alt: false, shift: false, character: "`"))
            },
            reload
        ]
    }

    private func updateKeyboardVisibility(_ visible: Bool) {
        if reduceMotion {
            keyboardVisible = visible
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { keyboardVisible = visible }
        }
        if !visible { keys.clearModifiers() }
    }

    private func send(_ action: KeyboardAccessoryAction) {
        handle(WebKeyRouter.route(for: action, modifiers: KeyboardModifierState()))
    }

    private func handle(_ route: WebKeyRoute) {
        keys.reportNotice(nil)
        switch route {
        case .none:
            break
        case .palette(let quickOpen):
            paletteQuickOpen = quickOpen
            showPalette = true
        case .hideKeyboard:
            keys.resignPage()
        case .clipboard(let op):
            keys.runClipboard(op)
        case .text(let text):
            keys.sendText(text, notice: { keys.reportNotice($0) })
        case .pageKey(let key, let code, let keyCode, let meta, let ctrl, let alt, let shift):
            keys.sendKey(key: key, code: code, keyCode: keyCode,
                         meta: meta, ctrl: ctrl, alt: alt, shift: shift,
                         notice: { keys.reportNotice($0) })
        }
    }
}

struct WebPaletteRequest: Identifiable {
    let id = UUID()
    let quickOpen: Bool
}

/// Owns the page reference, sticky modifiers and native clipboard bridge. The
/// web view registers itself here so SwiftUI never holds WebKit directly.
@MainActor
final class WebKeyController: NSObject, ObservableObject, WKScriptMessageHandler {
    weak var webView: WKWebView?
    @Published private(set) var modifiers = KeyboardModifierState()
    @Published private(set) var notice: String?
    @Published private(set) var paletteRequest: WebPaletteRequest?

    func toggleModifier(_ action: KeyboardAccessoryAction) {
        var next = modifiers
        switch action {
        case .meta: next.meta.toggle()
        case .ctrl: next.ctrl.toggle()
        case .alt: next.alt.toggle()
        case .shift: next.shift.toggle()
        default: return
        }
        setModifiers(next)
    }

    func clearModifiers() {
        setModifiers(KeyboardModifierState())
    }

    func synchronizeModifiers() {
        guard let webView else { return }
        webView.evaluateJavaScript(WebKeyRouter.modifierScript(modifiers))
    }

    private func setModifiers(_ next: KeyboardModifierState) {
        modifiers = next
        synchronizeModifiers()
    }

    func reportNotice(_ message: String?) {
        notice = message
        if let message {
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }

    func takePaletteRequest() -> WebPaletteRequest? {
        defer { paletteRequest = nil }
        return paletteRequest
    }

    func sendKey(key: String, code: String, keyCode: Int, meta: Bool, ctrl: Bool, alt: Bool, shift: Bool,
                 notice: @escaping (String?) -> Void) {
        guard let webView else {
            notice("The web workspace is not ready.")
            return
        }
        let script = WebKeyRouter.keyScript(key: key, code: code, keyCode: keyCode,
                                            meta: meta, ctrl: ctrl, alt: alt, shift: shift)
        webView.evaluateJavaScript(script) { result, error in
            let handled = error == nil && (result as? Bool ?? false)
            notice(handled ? "Sent to the workspace." : "Not handled by the page. Use the native editor for this action.")
        }
    }

    func sendText(_ text: String, notice: @escaping (String?) -> Void) {
        guard let webView else {
            notice("The web workspace is not ready.")
            return
        }
        webView.evaluateJavaScript(WebKeyRouter.textScript(text)) { result, error in
            let inserted = error == nil && (result as? Bool ?? false)
            notice(inserted ? "Inserted text." : "No editable field in the page is focused.")
        }
    }

    func runClipboard(_ op: ClipboardOp) {
        switch op {
        case .copy, .cut:
            guard let webView else {
                reportNotice("The web workspace is not ready.")
                return
            }
            webView.evaluateJavaScript(WebKeyRouter.clipboardScript(op)) { [weak self] _, error in
                if error != nil { self?.reportNotice("Clipboard access failed in this workspace.") }
            }
        case .paste:
            guard let text = UIPasteboard.general.string, !text.isEmpty else {
                reportNotice("The clipboard is empty.")
                return
            }
            sendText(text, notice: { [weak self] in self?.reportNotice($0) })
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "modifiedText":
            guard let text = body["text"] as? String,
                  let raw = body["modifiers"] as? [String: Bool] else { return }
            let armed = KeyboardModifierState(
                ctrl: raw["ctrl"] ?? false,
                alt: raw["alt"] ?? false,
                shift: raw["shift"] ?? false,
                meta: raw["meta"] ?? false
            )
            guard armed.hasAny, armed == modifiers else { return }
            clearModifiers()
            switch WebKeyRouter.route(forTypedText: text, modifiers: armed) {
            case .pageKey(let key, let code, let keyCode, let meta, let ctrl, let alt, let shift):
                sendKey(key: key, code: code, keyCode: keyCode, meta: meta, ctrl: ctrl, alt: alt, shift: shift) { [weak self] in
                    self?.reportNotice($0)
                }
            case .text(let value):
                sendText(value, notice: { [weak self] in self?.reportNotice($0) })
            case .palette(let quickOpen):
                paletteRequest = WebPaletteRequest(quickOpen: quickOpen)
            case .none, .clipboard, .hideKeyboard:
                break
            }
        case "clipboardResult":
            guard let operation = body["operation"] as? String,
                  let handled = body["handled"] as? Bool else { return }
            let text = body["text"] as? String ?? ""
            guard handled, !text.isEmpty else {
                reportNotice(handled ? "Nothing selected in the workspace." : "The workspace did not handle that clipboard action.")
                return
            }
            UIPasteboard.general.string = text
            reportNotice(operation == "cut" ? "Cut to the clipboard." : "Copied to the clipboard.")
        default:
            break
        }
    }

    func resignPage() {
        webView?.evaluateJavaScript("document.activeElement && document.activeElement.blur && document.activeElement.blur();")
    }
}

private struct WebView: UIViewRepresentable {
    let urlString: String
    let reloadToken: UUID
    @Binding var isLoading: Bool
    @Binding var error: String?
    let onExternalURL: (URL) -> Void
    let controller: WebKeyController

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        // Reuse this app's own browser session for provider Web IDEs. WebKit
        // manages the cookies; OAuth API tokens are never injected into them.
        configuration.websiteDataStore = WKWebsiteDataStore.default()
        configuration.userContentController.add(controller, name: "ideKeyboard")
        let script = WKUserScript(source: WebBridgeScript.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        configuration.userContentController.addUserScript(script)
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = UIColor(IDETheme.editorSurface)
        view.scrollView.backgroundColor = UIColor(IDETheme.editorSurface)
        controller.webView = view
        if let url = URL(string: normalized) {
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.loadedToken != reloadToken else { return }
        context.coordinator.loadedToken = reloadToken
        if let url = URL(string: normalized) {
            view.load(URLRequest(url: url))
        }
    }

    /// Adds a scheme when the user typed a bare host, which is what people do.
    private var normalized: String {
        urlString.contains("://") ? urlString : "https://" + urlString
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let parent: WebView
        var loadedToken = UUID()

        init(_ parent: WebView) {
            self.parent = parent
            self.loadedToken = parent.reloadToken
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url, url.scheme?.lowercased() == "https" else {
                decisionHandler(.cancel)
                if let url = navigationAction.request.url { parent.onExternalURL(url) }
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            guard let url = navigationResponse.response.url, url.scheme?.lowercased() == "https" else {
                decisionHandler(.cancel)
                if let url = navigationResponse.response.url { parent.onExternalURL(url) }
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
            parent.error = nil
            parent.controller.synchronizeModifiers()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
            parent.error = error.localizedDescription
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
            parent.error = error.localizedDescription
        }
    }
}

/// S15 · Onboarding. Three screens, one idea each, skip always present.
struct OnboardingView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0

    private struct Page {
        let title: String
        let body: [String]
        let glyph: String
    }

    private let pages: [Page] = [
        Page(
            title: "Your code runs on your server",
            body: [
                "This app is an editor and a client, not a runtime.",
                "Files live on your device or on your host. Nothing compiles here."
            ],
            glyph: "server.rack"
        ),
        Page(
            title: "Connect something",
            body: [
                "GitHub over REST, a folder from Files, or a host over SSH.",
                "Credentials stay in the Keychain."
            ],
            glyph: "link"
        ),
        Page(
            title: "Thumbs, not cursors",
            body: [
                "The 48 pt bar sits in the bottom 35% where your thumb is.",
                "Caret keys, brackets and RUN never cost a keyboard dismissal."
            ],
            glyph: "hand.point.up.left"
        )
    ]

    var body: some View {
        ZStack {
            IDETheme.canvas.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: IDETheme.iconTileRadius, style: .continuous)
                            .fill(IDETheme.azure)
                            .frame(width: IDETheme.iconTileSize, height: IDETheme.iconTileSize)
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 18, weight: .bold, design: .monospaced))
                            .foregroundStyle(IDETheme.onAccent)
                    }
                    Text("Pocket Code")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(IDETheme.primary)
                    Spacer()
                    Button("Skip") { onFinish() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(IDETheme.secondary)
                        .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                }

                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 18) {
                    PocketIconTile(systemImage: pages[page].glyph, color: IDETheme.azure)

                    Text(pages[page].title)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(IDETheme.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(pages[page].body, id: \.self) { line in
                            Text(line)
                                .font(.body)
                                .foregroundStyle(IDETheme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .pocketCard(radius: IDETheme.groupRadius)

                Spacer(minLength: 0)

                HStack(spacing: IDETheme.minimumGap) {
                    ForEach(pages.indices, id: \.self) { index in
                        Capsule()
                            .fill(index == page ? IDETheme.azure : IDETheme.elevated)
                            .frame(width: index == page ? 20 : 8, height: 8)
                    }
                    Spacer()
                    Button {
                        Haptics.light()
                        if page == pages.count - 1 {
                            onFinish()
                        } else if reduceMotion {
                            page += 1
                        } else {
                            withAnimation(.easeInOut(duration: 0.14)) { page += 1 }
                        }
                    } label: {
                        Text(page == pages.count - 1 ? "Get Started" : "Next")
                            .font(.body.weight(.semibold))
                            .frame(width: 156, height: IDETheme.buttonHeight)
                            .background(
                                IDETheme.azure,
                                in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IDETheme.onAccent)
                }
            }
            .padding(IDETheme.pageGutter)
        }
    }
}
