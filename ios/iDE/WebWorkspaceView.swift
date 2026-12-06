import SwiftUI
import WebKit

/// S14 · Fallback webview. Deliberately not the default surface: it exists for
/// hosts with no native transport, and it labels itself as advanced.
struct WebWorkspaceView: View {
    let urlString: String

    @State private var isLoading = true
    @State private var error: String?
    @State private var reloadToken = UUID()
    @State private var externalURL: URL?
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
                onExternalURL: { externalURL = $0 }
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
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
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
}

private struct WebView: UIViewRepresentable {
    let urlString: String
    let reloadToken: UUID
    @Binding var isLoading: Bool
    @Binding var error: String?
    let onExternalURL: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        // Reuse this app's own browser session for provider Web IDEs. WebKit
        // manages the cookies; OAuth API tokens are never injected into them.
        configuration.websiteDataStore = WKWebsiteDataStore.default()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = UIColor(IDETheme.editorSurface)
        view.scrollView.backgroundColor = UIColor(IDETheme.editorSurface)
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
