import SwiftUI
import WebKit

struct ArchitectureReviewView: View {
    private var reportURL: URL? {
        Bundle.main.url(forResource: "architecture-review-20261206", withExtension: "html")
    }

    var body: some View {
        Group {
            if let reportURL {
                ArchitectureReviewWebView(reportURL: reportURL)
            } else {
                PocketEmptyStateCard(
                    title: "Review unavailable",
                    systemImage: "doc.text.magnifyingglass",
                    description: "The architecture review is missing from this app build."
                )
                .padding(IDETheme.pageGutter)
            }
        }
        .background(IDETheme.canvas)
        .navigationTitle("Architecture review")
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
    }
}

private struct ArchitectureReviewWebView: UIViewRepresentable {
    let reportURL: URL

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(IDETheme.canvas)
        webView.scrollView.backgroundColor = UIColor(IDETheme.canvas)
        webView.loadFileURL(reportURL, allowingReadAccessTo: reportURL.deletingLastPathComponent())
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
