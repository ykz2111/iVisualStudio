import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// GitHub OAuth Device Flow and the authenticated Codespaces list.
struct CodespacesClient {
    static let tokenAccount = "github.codespaces.oauth"

    struct DeviceCode: Decodable {
        fileprivate let deviceCode: String
        let userCode: String
        let verificationUri: URL
        fileprivate let expiresIn: Int
        fileprivate let interval: Int
    }

    struct Codespace: Decodable, Identifiable {
        let id: Int64
        let name: String
        let displayName: String?
        let state: String
        let webUrl: URL

        var title: String { displayName.flatMap { $0.isEmpty ? nil : $0 } ?? name }

        var editorURL: URL? {
            guard let host = webUrl.host?.lowercased(),
                  webUrl.scheme == "https",
                  webUrl.user == nil,
                  webUrl.password == nil,
                  webUrl.port == nil,
                  host == "github.com" || host.hasSuffix(".github.dev") else { return nil }
            return webUrl
        }
    }

    enum Failure: LocalizedError {
        case invalidClient
        case expired
        case denied
        case unauthorized
        case unexpectedResponse
        case requestFailed(Int)

        var errorDescription: String? {
            switch self {
            case .invalidClient:
                return "Check the GitHub OAuth App client ID and enable device flow in its settings."
            case .expired:
                return "The sign-in code expired. Start sign-in again to get a new code."
            case .denied:
                return "Codespaces sign-in was declined."
            case .unauthorized:
                return "GitHub no longer accepts this session. Sign in again in Connections."
            case .unexpectedResponse:
                return "GitHub returned an unexpected response for Codespaces."
            case .requestFailed(403):
                return "GitHub denied this Codespaces request. Check access to Codespaces and organization policy, then try again."
            case .requestFailed(let status):
                return "GitHub returned HTTP \(status) for Codespaces."
            }
        }
    }

    private struct OAuthReply: Decodable {
        let error: String?
        let accessToken: String?
        let refreshToken: String?
        let expiresIn: Int?
        let interval: Int?
    }

    private struct User: Decodable { let login: String }
    private struct Page: Decodable { let codespaces: [Codespace] }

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
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()

    /// `repo` for the REST Git token, `codespace` for the Codespaces list. One
    /// OAuth App with device flow enabled backs both sign-ins.
    static let gitScope = "repo offline_access"
    static let codespacesScope = "codespace offline_access"

    func beginSignIn(clientID: String, scope: String = codespacesScope) async throws -> DeviceCode {
        let data = try await oauth("device/code", fields: [
            "client_id": clientID,
            "scope": scope
        ])
        if let reply = try? decode(OAuthReply.self, data: data), let error = reply.error {
            throw oauthFailure(error)
        }
        let code = try decode(DeviceCode.self, data: data)
        guard !code.deviceCode.isEmpty, !code.userCode.isEmpty, (1...900).contains(code.expiresIn),
              (1...900).contains(code.interval),
              code.verificationUri.absoluteString == "https://github.com/login/device" else {
            throw Failure.unexpectedResponse
        }
        return code
    }

    func accessToken(clientID: String, code: DeviceCode) async throws -> OAuthSessionStore.Credential {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(code.expiresIn))
        var interval = code.interval
        while clock.now < deadline {
            let nextPoll = clock.now.advanced(by: .seconds(interval))
            try await clock.sleep(until: min(nextPoll, deadline))
            try Task.checkCancellation()
            guard clock.now < deadline else { break }
            let data = try await oauth("oauth/access_token", fields: [
                "client_id": clientID,
                "device_code": code.deviceCode,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code"
            ])
            let reply = try decode(OAuthReply.self, data: data)
            switch reply.error {
            case "authorization_pending":
                continue
            case "slow_down":
                interval = max(interval + 5, min(reply.interval ?? 0, 900))
            case let error?:
                throw oauthFailure(error)
            case nil:
                return try credential(from: reply, clientID: clientID)
            }
        }
        throw Failure.expired
    }

    func refresh(clientID: String, token: String) async throws -> OAuthSessionStore.Credential {
        let data = try await oauth("oauth/access_token", fields: [
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": token
        ])
        let reply = try decode(OAuthReply.self, data: data)
        if reply.error != nil { throw Failure.unauthorized }
        return try credential(from: reply, clientID: clientID)
    }

    private func credential(from reply: OAuthReply, clientID: String) throws -> OAuthSessionStore.Credential {
        guard let token = reply.accessToken, !token.isEmpty,
              reply.expiresIn.map({ $0 > 0 }) ?? true else {
            throw Failure.unexpectedResponse
        }
        return OAuthSessionStore.Credential(accessToken: token, refreshToken: reply.refreshToken,
                                             expiresIn: reply.expiresIn, clientID: clientID)
    }

    func login(token: String) async throws -> String {
        let (data, _) = try await api(URL(string: "https://api.github.com/user")!, token: token)
        return try decode(User.self, data: data).login
    }

    func list(token: String) async throws -> [Codespace] {
        var next = URL(string: "https://api.github.com/user/codespaces?per_page=100")
        var visited = Set<URL>()
        var seen = Set<Int64>()
        var codespaces: [Codespace] = []
        while let url = next {
            try Task.checkCancellation()
            guard visited.insert(url).inserted else { throw Failure.unexpectedResponse }
            let (data, response) = try await api(url, token: token)
            let page = try decode(Page.self, data: data)
            codespaces.append(contentsOf: page.codespaces.filter { seen.insert($0.id).inserted })
            next = try nextPage(response.value(forHTTPHeaderField: "Link"))
        }
        return codespaces
    }

    private func nextPage(_ links: String?) throws -> URL? {
        guard let links else { return nil }
        for field in links.split(separator: ",") {
            let parts = field.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.dropFirst().contains("rel=\"next\"") else { continue }
            guard let target = parts.first, target.hasPrefix("<"), target.hasSuffix(">"),
                  let url = URL(string: String(target.dropFirst().dropLast())),
                  url.scheme == "https", url.host == "api.github.com", url.path == "/user/codespaces",
                  url.user == nil, url.password == nil, url.port == nil, url.fragment == nil else {
                throw Failure.unexpectedResponse
            }
            return url
        }
        return nil
    }

    private func oauth(_ path: String, fields: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://github.com/login/\(path)")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // Encode the documented parameters in the POST body so the device code
        // is not included in the URL or in URLSession error descriptions.
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let pairs = try fields.map { key, value in
            guard let encoded = value.addingPercentEncoding(withAllowedCharacters: unreserved) else {
                throw Failure.unexpectedResponse
            }
            return "\(key)=\(encoded)"
        }
        request.httpBody = Data(pairs.joined(separator: "&").utf8)
        let (data, response) = try await send(request)
        if !(200..<300).contains(response.statusCode) {
            if let reply = try? decode(OAuthReply.self, data: data), let error = reply.error {
                if error == "authorization_pending" || error == "slow_down" { return data }
                throw oauthFailure(error)
            }
            throw Failure.requestFailed(response.statusCode)
        }
        return data
    }

    private func api(_ url: URL, token: String) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        let (data, response) = try await send(request)
        guard response.statusCode != 401 else { throw Failure.unauthorized }
        guard (200..<300).contains(response.statusCode) else { throw Failure.requestFailed(response.statusCode) }
        return (data, response)
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await Self.session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw Failure.unexpectedResponse }
        return (data, response)
    }

    private func decode<T: Decodable>(_ type: T.Type, data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw Failure.unexpectedResponse
        }
    }

    private func oauthFailure(_ error: String) -> Failure {
        switch error {
        case "incorrect_client_credentials", "device_flow_disabled": return .invalidClient
        case "expired_token", "token_expired": return .expired
        case "access_denied": return .denied
        case "bad_refresh_token": return .unauthorized
        default: return .unexpectedResponse
        }
    }
}
