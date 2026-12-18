import AuthenticationServices
import CryptoKit
import Foundation
import Network
import Security
import SwiftUI

struct ChatGPTCredentials: Codable {
    var accessToken: String
    var refreshToken: String
    var idToken: String
    var accountId: String
    var email: String?
    var expiresAt: Date
}

enum ChatGPTAuthError: LocalizedError {
    case signedOut
    case cancelled
    case portInUse
    case stateMismatch
    case server(String)
    case expired

    var errorDescription: String? {
        switch self {
        case .signedOut: "Sign in with ChatGPT in Settings first."
        case .cancelled: "Sign-in was cancelled."
        case .portInUse: "Couldn't start the sign-in callback. Try again, or use a code instead."
        case .stateMismatch: "Sign-in response didn't match. Try again."
        case .server(let message): message
        case .expired: "Your ChatGPT session expired. Sign in again."
        }
    }
}

enum OpenAIAuth {
    static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    static let authorizeURL = URL(string: "https://auth.openai.com/oauth/authorize")!
    static let tokenURL = URL(string: "https://auth.openai.com/oauth/token")!
    static let userCodeURL = URL(string: "https://auth.openai.com/api/accounts/deviceauth/usercode")!
    static let deviceTokenURL = URL(string: "https://auth.openai.com/api/accounts/deviceauth/token")!
    static let deviceRedirect = "https://auth.openai.com/deviceauth/callback"
    static let deviceVerificationURL = URL(string: "https://auth.openai.com/codex/device")!
    static let callbackPort: UInt16 = 1455
    static let callbackPath = "/auth/callback"
    static var redirectURI: String { "http://localhost:\(callbackPort)\(callbackPath)" }
    static let scope = "openid profile email offline_access"
}

struct DeviceCode: Equatable {
    let deviceAuthID: String
    let userCode: String
    let interval: Duration
}

@Observable
final class ChatGPTAccount {
    private(set) var credentials: ChatGPTCredentials?
    var isSigningIn = false
    var lastError: String?

    private static let keychainAccount = "chatgpt-credentials"
    private var refreshTask: Task<ChatGPTCredentials, Error>?

    init() {
        if let data = Keychain.read(Self.keychainAccount) {
            credentials = try? JSONDecoder().decode(ChatGPTCredentials.self, from: data)
        }
    }

    var isSignedIn: Bool { credentials != nil }
    var displayName: String { credentials?.email ?? "ChatGPT account" }

    func signOut() {
        credentials = nil
        Keychain.delete(Self.keychainAccount)
    }

    func signInWithBrowser(using session: WebAuthenticationSession) async {
        guard !isSigningIn else { return }
        isSigningIn = true
        lastError = nil
        defer { isSigningIn = false }

        let verifier = PKCE.verifier()
        let state = PKCE.verifier()
        let server = OAuthCallbackServer(port: OpenAIAuth.callbackPort, path: OpenAIAuth.callbackPath)
        do {
            try await server.start()
        } catch {
            lastError = ChatGPTAuthError.portInUse.localizedDescription
            return
        }
        defer { server.stop() }

        var components = URLComponents(url: OpenAIAuth.authorizeURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: OpenAIAuth.clientID),
            .init(name: "redirect_uri", value: OpenAIAuth.redirectURI),
            .init(name: "scope", value: OpenAIAuth.scope),
            .init(name: "code_challenge", value: PKCE.challenge(for: verifier)),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state),
            .init(name: "id_token_add_organizations", value: "true"),
            .init(name: "codex_cli_simplified_flow", value: "true"),
            .init(name: "originator", value: "codex_cli_rs"),
        ]

        _ = try? await session.authenticate(
            using: components.url!,
            callback: .customScheme("eats"),
            preferredBrowserSession: .shared,
            additionalHeaderFields: [:]
        )

        guard let result = server.result else {
            lastError = nil
            return
        }
        guard result.state == state else {
            lastError = ChatGPTAuthError.stateMismatch.localizedDescription
            return
        }
        do {
            let tokens = try await exchange(form: [
                "grant_type": "authorization_code",
                "client_id": OpenAIAuth.clientID,
                "code": result.code,
                "redirect_uri": OpenAIAuth.redirectURI,
                "code_verifier": verifier,
            ])
            store(tokens)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func requestDeviceCode() async throws -> DeviceCode {
        var request = URLRequest(url: OpenAIAuth.userCodeURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["client_id": OpenAIAuth.clientID])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = json["device_auth_id"] as? String,
              let code = (json["user_code"] ?? json["usercode"]) as? String
        else {
            throw ChatGPTAuthError.server("ChatGPT didn't return a sign-in code. Device code sign-in may need to be enabled in ChatGPT security settings.")
        }
        let seconds = (json["interval"] as? Double) ?? Double(json["interval"] as? String ?? "") ?? 5
        return DeviceCode(deviceAuthID: id, userCode: code, interval: .seconds(max(seconds, 2)))
    }

    func completeDeviceCode(_ device: DeviceCode) async throws {
        isSigningIn = true
        defer { isSigningIn = false }
        let deadline = ContinuousClock.now + .seconds(15 * 60)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            var request = URLRequest(url: OpenAIAuth.deviceTokenURL)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "device_auth_id": device.deviceAuthID, "user_code": device.userCode,
            ])
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 403 || status == 404 {
                try await Task.sleep(for: device.interval)
                continue
            }
            guard status == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let code = json["authorization_code"] as? String,
                  let verifier = json["code_verifier"] as? String
            else { throw ChatGPTAuthError.server("ChatGPT sign-in failed (HTTP \(status)).") }
            let tokens = try await exchange(form: [
                "grant_type": "authorization_code",
                "client_id": OpenAIAuth.clientID,
                "code": code,
                "code_verifier": verifier,
                "redirect_uri": OpenAIAuth.deviceRedirect,
            ])
            store(tokens)
            return
        }
        throw ChatGPTAuthError.expired
    }

    func validCredentials() async throws -> ChatGPTCredentials {
        guard let current = credentials else { throw ChatGPTAuthError.signedOut }
        if current.expiresAt.timeIntervalSinceNow > 120 { return current }
        return try await refresh()
    }

    func refresh() async throws -> ChatGPTCredentials {
        if let refreshTask { return try await refreshTask.value }
        guard let current = credentials else { throw ChatGPTAuthError.signedOut }
        let task = Task { () throws -> ChatGPTCredentials in
            var request = URLRequest(url: OpenAIAuth.tokenURL)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "client_id": OpenAIAuth.clientID,
                "grant_type": "refresh_token",
                "refresh_token": current.refreshToken,
                "scope": "openid profile email",
            ])
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 400 || status == 401 {
                signOut()
                throw ChatGPTAuthError.expired
            }
            guard status == 200, let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw ChatGPTAuthError.server("Couldn't refresh ChatGPT session (HTTP \(status)).")
            }
            return store(json, previous: current)
        }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    private func exchange(form: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: OpenAIAuth.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = body.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
            .data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ChatGPTAuthError.server("ChatGPT sign-in failed (HTTP \(status)).")
        }
        return json
    }

    @discardableResult
    private func store(_ json: [String: Any], previous: ChatGPTCredentials? = nil) -> ChatGPTCredentials {
        let access = json["access_token"] as? String ?? previous?.accessToken ?? ""
        let idToken = json["id_token"] as? String ?? previous?.idToken ?? ""
        let refresh = json["refresh_token"] as? String ?? previous?.refreshToken ?? ""
        let expiresIn = json["expires_in"] as? Double ?? 3600
        let claims = JWT.claims(idToken) ?? [:]
        let accessClaims = JWT.claims(access) ?? [:]
        let accountID = JWT.accountID(claims) ?? JWT.accountID(accessClaims) ?? previous?.accountId ?? ""
        let email = claims["email"] as? String
            ?? (accessClaims["https://api.openai.com/profile"] as? [String: Any])?["email"] as? String
            ?? previous?.email
        let creds = ChatGPTCredentials(
            accessToken: access, refreshToken: refresh, idToken: idToken,
            accountId: accountID, email: email, expiresAt: .now.addingTimeInterval(expiresIn)
        )
        credentials = creds
        if let data = try? JSONEncoder().encode(creds) {
            Keychain.write(data, account: Self.keychainAccount)
        }
        return creds
    }
}

enum PKCE {
    static func verifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URL
    }

    static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
    }
}

enum JWT {
    static func claims(_ token: String) -> [String: Any]? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base.count % 4 != 0 { base += "=" }
        guard let data = Data(base64Encoded: base) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func accountID(_ claims: [String: Any]) -> String? {
        if let id = claims["chatgpt_account_id"] as? String, !id.isEmpty { return id }
        if let ns = claims["https://api.openai.com/auth"] as? [String: Any],
           let id = ns["chatgpt_account_id"] as? String, !id.isEmpty { return id }
        if let orgs = claims["organizations"] as? [[String: Any]], let id = orgs.first?["id"] as? String { return id }
        return nil
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

final class OAuthCallbackServer {
    struct Result { let code: String; let state: String }

    private let port: UInt16
    private let path: String
    private var listener: NWListener?
    private(set) var result: Result?
    private let queue = DispatchQueue(label: "eats.oauth-callback")

    init(port: UInt16, path: String) {
        self.port = port
        self.path = path
    }

    func start() async throws {
        let listener = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.handle(connection) }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let gate = ResumeOnce(continuation)
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: gate.resume(.success(()))
                case .failed(let error): gate.resume(.failure(error))
                case .cancelled: gate.resume(.failure(ChatGPTAuthError.cancelled))
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            Task { @MainActor in self?.respond(to: request, on: connection) }
        }
    }

    private func respond(to request: String, on connection: NWConnection) {
        let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        let components = URLComponents(string: "http://localhost\(target)")
        var body = "Not found"
        var status = "404 Not Found"
        if components?.path == path {
            let items = components?.queryItems ?? []
            let code = items.first { $0.name == "code" }?.value
            let state = items.first { $0.name == "state" }?.value ?? ""
            if let code {
                result = Result(code: code, state: state)
                body = Self.page("Signed in", "You can return to Eats.")
            } else {
                let reason = items.first { $0.name == "error_description" }?.value ?? "Sign-in failed."
                body = Self.page("Sign-in failed", reason)
            }
            status = "200 OK"
        }
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func page(_ title: String, _ message: String) -> String {
        let safe = message.replacingOccurrences(of: "<", with: "&lt;")
        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="refresh" content="0;url=eats://auth-complete">
        <style>body{font:17px -apple-system;display:grid;place-items:center;height:90vh;color:#3a2415;text-align:center}</style>
        </head><body><div><h2>\(title)</h2><p>\(safe)</p></div>
        <script>location.href='eats://auth-complete'</script></body></html>
        """
    }
}

nonisolated final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?

    init(_ continuation: CheckedContinuation<Void, Error>) {
        self.continuation = continuation
    }

    func resume(_ result: Result<Void, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}

enum Keychain {
    private static let service = "com.brycecole.eats"

    static func read(_ account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func write(_ data: Data, account: String) {
        delete(account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
