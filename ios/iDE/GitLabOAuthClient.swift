import Foundation

/// GitLab.com OAuth device authorization for a native public client. The Web IDE
/// has its own browser session; an API token is never copied into WebKit cookies.
struct GitLabOAuthClient {
    struct DeviceCode: Decodable {
        let deviceCode: String
        let userCode: String
        let verificationUri: URL
        let expiresIn: Int
        let interval: Int
    }

    private struct Reply: Decodable {
        let accessToken: String?
        let refreshToken: String?
        let expiresIn: Int?
        let error: String?
    }

    private struct User: Decodable { let username: String }

    enum Failure: LocalizedError {
        case invalidResponse
        case expired
        case denied
        case rejected(Int)

        var errorDescription: String? {
            switch self {
            case .invalidResponse: return "GitLab returned an unexpected OAuth response. Check the Application ID and scopes."
            case .expired: return "The GitLab sign-in code expired. Start sign-in again."
            case .denied: return "GitLab sign-in was declined or the application was revoked."
            case .rejected(let status): return "GitLab returned HTTP \(status). Check the Application ID and scopes."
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

    func beginSignIn(clientID: String) async throws -> DeviceCode {
        let (data, status) = try await post("authorize_device", fields: ["client_id": clientID, "scope": "read_user"])
        guard (200..<300).contains(status),
              let code = try? decode(DeviceCode.self, from: data),
              code.verificationUri.scheme == "https", code.verificationUri.host == "gitlab.com",
              code.verificationUri.path == "/oauth/device", code.verificationUri.user == nil,
              code.verificationUri.password == nil, code.verificationUri.port == nil,
              code.verificationUri.query == nil, code.verificationUri.fragment == nil,
              !code.deviceCode.isEmpty, !code.userCode.isEmpty,
              (1...900).contains(code.expiresIn), (1...900).contains(code.interval) else {
            throw (200..<300).contains(status) ? Failure.invalidResponse : Failure.rejected(status)
        }
        return code
    }

    func accessToken(clientID: String, code: DeviceCode) async throws -> OAuthSessionStore.Credential {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(code.expiresIn))
        var interval = code.interval
        while clock.now < deadline {
            try await clock.sleep(until: min(clock.now.advanced(by: .seconds(interval)), deadline))
            try Task.checkCancellation()
            guard clock.now < deadline else { break }
            let (data, status) = try await post("token", fields: [
                "client_id": clientID,
                "device_code": code.deviceCode,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code"
            ])
            let reply = try decode(Reply.self, from: data)
            switch reply.error {
            case "authorization_pending": continue
            case "slow_down": interval += 5
            case "expired_token": throw Failure.expired
            case "access_denied": throw Failure.denied
            case .some: throw Failure.rejected(status)
            case nil:
                guard (200..<300).contains(status), let token = credential(reply, clientID: clientID) else {
                    throw Failure.invalidResponse
                }
                return token
            }
        }
        throw Failure.expired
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
