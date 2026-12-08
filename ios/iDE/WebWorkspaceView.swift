import SwiftUI
import UIKit
import WebKit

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
    @State private var keyboardNotice: String?
    @StateObject private var keys = WebKeyController()
    @Environment(\.openURL) private var openURL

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
                .transition(.move(edge: .bottom).combined(with: .opacity))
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
            if let keyboardNotice {
                Text(keyboardNotice)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .padding(10)
                    .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.bottom, 64)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(.easeInOut(duration: 0.2)) { keyboardVisible = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeInOut(duration: 0.2)) { keyboardVisible = false }
        }
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .sheet(isPresented: $showPalette) {
            CommandPaletteSheet(
                workspace: nil,
                commands: paletteCommands,
                onSelectFile: { _ in }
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

    /// Native commands the palette offers over the page. Each sends a key chord
    /// through the bridge or runs a native action; none reads page content.
    private var paletteCommands: [CommandPaletteSheet.Command] {
        [
            .init(id: "web-quick", title: "Quick Open", subtitle: "Send ⌘P to the workspace", systemImage: "magnifyingglass", shortcut: "⌘P", accent: IDETheme.azure) {
                send(.commandCombo(ctrl: false, alt: false, shift: false, character: "p"))
            },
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
            .init(id: "web-reload", title: "Reload page", subtitle: "Reloads this web workspace", systemImage: "arrow.clockwise", shortcut: nil, accent: IDETheme.secondary) {
                isLoading = true
                reloadToken = UUID()
            }
        ]
    }

    private func send(_ action: KeyboardAccessoryAction) {
        handle(WebKeyRouter.route(for: action, modifiers: KeyboardModifierState()))
    }

    private func handle(_ route: WebKeyRoute) {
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
            keys.sendText(text, notice: { keyboardNotice = $0 })
        case .pageKey(let key, let code, let keyCode, let meta, let ctrl, let alt, let shift):
            keys.sendKey(key: key, code: code, keyCode: keyCode,
                         meta: meta, ctrl: ctrl, alt: alt, shift: shift,
                         notice: { keyboardNotice = $0 })
        }
        if case .pageKey = route {} else { keyboardNotice = nil }
    }
}

/// Owns the page reference the key bar and palette talk to. The web view registers
/// itself here when it is created, so no SwiftUI view holds WebKit directly.
@MainActor
final class WebKeyController: ObservableObject {
    weak var webView: WKWebView?

    func sendKey(key: String, code: String, keyCode: Int, meta: Bool, ctrl: Bool, alt: Bool, shift: Bool,
                 notice: @escaping (String?) -> Void) {
        guard let webView else { return }
        let script = WebKeyRouter.keyScript(key: key, code: code, keyCode: keyCode,
                                            meta: meta, ctrl: ctrl, alt: alt, shift: shift)
        webView.evaluateJavaScript(script) { result, _ in
            let handled = (result as? Bool) ?? false
            notice(handled ? nil : "Not handled by the page. Use the native editor for this action.")
        }
    }

    func sendText(_ text: String, notice: @escaping (String?) -> Void) {
        guard let webView else { return }
        webView.evaluateJavaScript(WebKeyRouter.textScript(text)) { result, _ in
            let inserted = (result as? Bool) ?? false
            notice(inserted ? nil : "No editable field in the page is focused.")
        }
    }

    func runClipboard(_ op: ClipboardOp) {
        // Copy and cut read the page selection through the bridge; paste writes
        // the native pasteboard into the focused field. Both stay out of navigator.clipboard.
        switch op {
        case .copy, .cut:
            webView?.evaluateJavaScript("window.getSelection ? window.getSelection().toString() : ''") { result, _ in
                if let text = result as? String, !text.isEmpty {
                    UIPasteboard.general.string = text
                }
            }
            if op == .cut { sendText("", notice: { _ in }) }
        case .paste:
            if let text = UIPasteboard.general.string {
                sendText(text, notice: { _ in })
            }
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
