import Foundation

/// GitLab.com OAuth for a native public client. Sign-in opens the GitLab
/// authorization page in a browser sheet using the authorization code flow
/// with PKCE, so no client secret is ever entered or stored. The Web IDE keeps
/// its own browser session; an API token is never copied into WebKit cookies.
struct GitLabOAuthClient {
    /// The redirect URI to register on the GitLab application, byte for byte.
    static let redirectURI = "ivede://oauth/gitlab"

    private struct Reply: Decodable {
        let accessToken: String?
        let refreshToken: String?
        let expiresIn: Int?
        let error: String?
    }

    private struct User: Decodable { let username: String }

    enum Failure: LocalizedError {
        case invalidResponse
        case denied
        case rejected(Int)

        var errorDescription: String? {
            switch self {
            case .invalidResponse: return "GitLab returned an unexpected OAuth response. Check the Application ID, redirect URI and scopes."
            case .denied: return "GitLab sign-in was declined or the application was revoked."
            case .rejected(let status): return "GitLab returned HTTP \(status). Check the Application ID, redirect URI and scopes."
            }
        }
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    /// The authorization page the browser sheet opens. The challenge is the
    /// S256 hash of the verifier held by the caller.
    func authorizationURL(clientID: String, state: String, codeChallenge: String) -> URL? {
        guard var components = URLComponents(string: "https://gitlab.com/oauth/authorize") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: "read_user"),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        return components.url
    }

    /// Validates the redirect the authorization page lands on and returns the
    /// one-time code. A state mismatch is treated as an attack, not an error
    /// to retry with.
    func authorizationCode(in callback: URL, expectedState: String) throws -> String {
        guard callback.scheme?.lowercased() == OAuthWebSignIn.callbackScheme,
              callback.host == "oauth", callback.path == "/gitlab",
              callback.user == nil, callback.password == nil,
              callback.port == nil, callback.fragment == nil,
              let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems else {
            throw Failure.invalidResponse
        }
        if let error = items.first(where: { $0.name == "error" })?.value, !error.isEmpty {
            throw error == "access_denied" ? Failure.denied : Failure.rejected(400)
        }
        guard let state = items.first(where: { $0.name == "state" })?.value, state == expectedState else {
            throw Failure.invalidResponse
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw Failure.invalidResponse
        }
        return code
    }

    /// Public-client exchange: client ID plus code verifier, no secret.
    func exchangeCode(clientID: String, code: String, verifier: String) async throws -> OAuthSessionStore.Credential {
        let (data, status) = try await post("token", fields: [
            "client_id": clientID,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "code_verifier": verifier
        ])
        let reply = try decode(Reply.self, from: data)
        switch reply.error {
        case "access_denied": throw Failure.denied
        case .some: throw Failure.rejected(status)
        case nil: break
        }
        guard (200..<300).contains(status), let credential = credential(reply, clientID: clientID) else {
            throw Failure.invalidResponse
        }
        return credential
    }

    func refresh(clientID: String, token: String) async throws -> OAuthSessionStore.Credential {
        let (data, status) = try await post("token", fields: [
            "client_id": clientID, "refresh_token": token, "grant_type": "refresh_token"
        ])
        guard (200..<300).contains(status) else { throw Failure.denied }
        guard let credential = credential(try decode(Reply.self, from: data), clientID: clientID) else {
            throw Failure.invalidResponse
        }
        return credential
    }

    func currentUser(token: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://gitlab.com/api/v4/user")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw Failure.rejected(http.statusCode) }
        return try decode(User.self, from: data).username
    }

    private func credential(_ reply: Reply, clientID: String) -> OAuthSessionStore.Credential? {
        guard let accessToken = reply.accessToken, !accessToken.isEmpty,
              let expiresIn = reply.expiresIn, expiresIn > 0 else { return nil }
        return OAuthSessionStore.Credential(accessToken: accessToken, refreshToken: reply.refreshToken,
                                             expiresIn: expiresIn, clientID: clientID)
    }

    private func post(_ path: String, fields: [String: String]) async throws -> (Data, Int) {
        var request = URLRequest(url: URL(string: "https://gitlab.com/oauth/\(path)")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let pairs = try fields.map { key, value -> String in
            guard let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) else {
                throw Failure.invalidResponse
            }
            return "\(key)=\(encoded)"
        }
        request.httpBody = Data(pairs.joined(separator: "&").utf8)
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        return (data, http.statusCode)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let reply = try? decoder.decode(type, from: data) else { throw Failure.invalidResponse }
        return reply
    }
}
