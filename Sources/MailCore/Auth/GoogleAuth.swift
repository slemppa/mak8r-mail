import Foundation

public struct OAuthConfig: Sendable, Equatable {
    public var clientID: String
    public var clientSecret: String

    public init(clientID: String, clientSecret: String) {
        self.clientID = clientID
        self.clientSecret = clientSecret
    }

    /// Reads credentials injected into Info.plist by `make app`, falling back to environment variables.
    public static func fromBundle(_ bundle: Bundle = .main, environment: [String: String] = ProcessInfo.processInfo.environment) -> OAuthConfig? {
        func value(_ plistKey: String, _ envKey: String) -> String? {
            let v = (bundle.object(forInfoDictionaryKey: plistKey) as? String) ?? environment[envKey]
            guard let v, !v.isEmpty, !v.hasPrefix("__") else { return environment[envKey] }
            return v
        }
        guard let id = value("GoogleClientID", "MAK8R_GOOGLE_CLIENT_ID"),
              let secret = value("GoogleClientSecret", "MAK8R_GOOGLE_CLIENT_SECRET") else { return nil }
        return OAuthConfig(clientID: id, clientSecret: secret)
    }
}

public enum AuthError: Error, Equatable, Sendable {
    case notSignedIn
    case invalidGrant
    case stateMismatch
    case denied(String)
    case badResponse
}

public protocol AccessTokenProvider: Sendable {
    func accessToken() async throws -> String
    func refreshAfterUnauthorized() async throws -> String
}

public actor GoogleAuth: AccessTokenProvider {
    public static let scope = "https://www.googleapis.com/auth/gmail.modify"
    static let authEndpoint = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!

    private let config: OAuthConfig
    private let store: TokenStore
    private let transport: HTTPTransport
    private let now: @Sendable () -> Date
    private var tokens: TokenSet?
    private var refreshTask: Task<TokenSet, Error>?

    public init(config: OAuthConfig, store: TokenStore, transport: HTTPTransport, now: @escaping @Sendable () -> Date = Date.init) {
        self.config = config
        self.store = store
        self.transport = transport
        self.now = now
        self.tokens = store.load()
    }

    public var isSignedIn: Bool { tokens != nil }

    /// Tokens after a sign-in, for moving them into the account's own store.
    public func currentTokens() -> TokenSet? { tokens }

    public func authorizationURL(redirectURI: String, state: String, challenge: String) -> URL {
        var c = URLComponents(url: Self.authEndpoint, resolvingAgainstBaseURL: false)!
        c.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scope),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "state", value: state),
        ]
        return c.url!
    }

    /// Runs the full desktop flow: loopback listener, browser consent, code exchange.
    public func signIn(open: @Sendable (URL) async -> Void) async throws {
        let receiver = LoopbackReceiver()
        let port = try await receiver.start()
        defer { receiver.stop() }
        let verifier = PKCE.makeVerifier()
        let state = UUID().uuidString
        let redirectURI = "http://127.0.0.1:\(port)"
        await open(authorizationURL(redirectURI: redirectURI, state: state, challenge: PKCE.challenge(for: verifier)))
        let params = try await withTaskCancellationHandler {
            try await receiver.waitForCallback()
        } onCancel: {
            receiver.stop()
        }
        guard params["state"] == state else { throw AuthError.stateMismatch }
        if let error = params["error"] { throw AuthError.denied(error) }
        guard let code = params["code"] else { throw AuthError.badResponse }
        try await exchange(code: code, verifier: verifier, redirectURI: redirectURI)
    }

    public func exchange(code: String, verifier: String, redirectURI: String) async throws {
        let response = try await tokenRequest([
            ("grant_type", "authorization_code"),
            ("code", code),
            ("code_verifier", verifier),
            ("redirect_uri", redirectURI),
            ("client_id", config.clientID),
            ("client_secret", config.clientSecret),
        ])
        guard let refresh = response.refresh_token else { throw AuthError.badResponse }
        let set = TokenSet(accessToken: response.access_token, refreshToken: refresh,
                           expiresAt: now().addingTimeInterval(TimeInterval(response.expires_in ?? 3600)))
        tokens = set
        store.save(set)
    }

    public func accessToken() async throws -> String {
        guard let tokens else { throw AuthError.notSignedIn }
        if tokens.expiresAt.timeIntervalSince(now()) > 60 { return tokens.accessToken }
        return try await refreshed().accessToken
    }

    public func refreshAfterUnauthorized() async throws -> String {
        guard tokens != nil else { throw AuthError.notSignedIn }
        return try await refreshed().accessToken
    }

    public func signOut() {
        refreshTask?.cancel()
        refreshTask = nil
        tokens = nil
        store.clear()
    }

    private func refreshed() async throws -> TokenSet {
        if let refreshTask { return try await refreshTask.value }
        guard let current = tokens else { throw AuthError.notSignedIn }
        let task = Task { try await self.performRefresh(current) }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    private func performRefresh(_ current: TokenSet) async throws -> TokenSet {
        do {
            let response = try await tokenRequest([
                ("grant_type", "refresh_token"),
                ("refresh_token", current.refreshToken),
                ("client_id", config.clientID),
                ("client_secret", config.clientSecret),
            ])
            let set = TokenSet(accessToken: response.access_token,
                               refreshToken: response.refresh_token ?? current.refreshToken,
                               expiresAt: now().addingTimeInterval(TimeInterval(response.expires_in ?? 3600)))
            tokens = set
            store.save(set)
            return set
        } catch AuthError.invalidGrant {
            tokens = nil
            store.clear()
            throw AuthError.invalidGrant
        }
    }

    private struct TokenResponse: Decodable {
        var access_token: String
        var refresh_token: String?
        var expires_in: Int?
    }

    private struct ErrorResponse: Decodable {
        var error: String
    }

    private func tokenRequest(_ fields: [(String, String)]) async throws -> TokenResponse {
        var request = URLRequest(url: Self.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = FormEncoding.encode(fields)
        let (data, response) = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            if let e = try? JSONDecoder().decode(ErrorResponse.self, from: data), e.error == "invalid_grant" {
                throw AuthError.invalidGrant
            }
            throw AuthError.badResponse
        }
        guard let decoded = try? JSONDecoder().decode(TokenResponse.self, from: data) else { throw AuthError.badResponse }
        return decoded
    }
}
