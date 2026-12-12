import AuthenticationServices
import CryptoKit
import Security
import UIKit

/// Browser-based OAuth sign-in. Tapping a sign-in button opens the provider's
/// authorization page in a secure in-app browser sheet; the provider redirects
/// back to the app's callback scheme and the sheet closes itself. The session
/// reuses its own cookie store, so an account that confirmed once only has to
/// click Authorize on later sign-ins.
enum OAuthWebSignIn {
    /// Callback scheme the providers redirect to. Register
    /// `ivede://oauth/gitlab` as the GitLab application's redirect URI.
    static let callbackScheme = "ivede"

    @MainActor
    private final class Current {
        static let shared = Current()
        var session: ASWebAuthenticationSession?
        var anchor: Anchor?
    }

    /// Supplies the window that hosts the browser sheet. A dedicated object
    /// (kept alive alongside the session) rather than the window itself, so
    /// the presentation stays valid across SDKs.
    @MainActor
    private final class Anchor: NSObject, ASWebAuthenticationPresentationContextProviding {
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let window = scenes.first(where: { $0.activationState == .foregroundActive })?.keyWindow
                ?? scenes.first?.keyWindow
            return window ?? ASPresentationAnchor()
        }
    }

    enum Failure: LocalizedError {
        case aborted

        var errorDescription: String? {
            "The browser sign-in session ended without a redirect."
        }
    }

    /// Ends an open browser sign-in sheet, for example when the surrounding
    /// sign-in task is cancelled.
    static func cancelCurrent() {
        Task { @MainActor in
            Current.shared.session?.cancel()
            Current.shared.session = nil
            Current.shared.anchor = nil
        }
    }

    /// Opens the authorization page and returns the redirect the provider
    /// landed on. Throws `CancellationError` when the user closes the sheet.
    @MainActor
    static func open(_ url: URL, callbackScheme: String = OAuthWebSignIn.callbackScheme) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                Task { @MainActor in
                    Current.shared.session = nil
                    Current.shared.anchor = nil
                }
                if let callback {
                    continuation.resume(returning: callback)
                } else if let authError = error as? ASWebAuthenticationSessionError,
                          authError.code == .canceledLogin {
                    continuation.resume(throwing: CancellationError())
                } else {
                    continuation.resume(throwing: error ?? Failure.aborted)
                }
            }
            let anchor = Anchor()
            // Reuse the provider's earlier confirmation, so a repeat sign-in is
            // a single Authorize click, while the store stays inside this app.
            session.prefersEphemeralWebBrowserSession = false
            Current.shared.session?.cancel()
            session.presentationContextProvider = anchor
            Current.shared.session = session
            Current.shared.anchor = anchor
            session.start()
        }
    }

    /// PKCE pair: a 43-character verifier and its S256 challenge, both
    /// URL-safe base64 without padding, per RFC 7636.
    static func pkce() -> (verifier: String, challenge: String) {
        let verifier = randomBase64URL(byteCount: 32)
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return (verifier, base64URL(Array(digest)))
    }

    /// Unpredictable CSRF state bound to this sign-in attempt only.
    static func state() -> String {
        randomBase64URL(byteCount: 16)
    }

    private static func randomBase64URL(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255) }
        }
        return base64URL(bytes)
    }

    private static func base64URL(_ bytes: [UInt8]) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
