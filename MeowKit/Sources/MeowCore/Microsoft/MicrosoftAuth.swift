import CryptoKit
import Foundation
import Observation

/// 사내 Entra 등록 앱(퍼블릭 클라이언트). 클라이언트 · 테넌트 ID 는 비밀이 아니다.
public struct MicrosoftApp: Sendable {
    public var clientID = "7e970034-cbcd-4a89-9e40-0a3dc40024db"
    public var tenantID = "2203e2d8-9b7e-4547-bc98-1be950010851"
    public init() {}

    static let scope = "User.Read Mail.Read Files.ReadWrite.All offline_access"
    var authority: String { "https://login.microsoftonline.com/\(tenantID)/oauth2/v2.0" }
}

/// 로그인 창을 띄우고 돌아온 주소를 받는 쪽. 맥은 브라우저 + 로컬 서버, 아이폰은 앱 안 로그인 창.
@MainActor
public protocol MicrosoftLoginPresenter: Sendable {
    func authorize(_ makeURL: @escaping @Sendable (_ redirectURI: String) -> URL) async throws -> LoginRedirect
}

public struct LoginRedirect: Sendable {
    public let redirectURI: String
    public let parameters: [String: String]
    public init(redirectURI: String, parameters: [String: String]) {
        self.redirectURI = redirectURI
        self.parameters = parameters
    }
}

/// 로그인이 필요한 상태 (연결 안 됨 · 만료 · 폐기).
public struct MicrosoftNotConnected: LocalizedError {
    let message: String
    public var errorDescription: String? { message }
}

public protocol TokenProvider: Sendable {
    func accessToken(refresh: Bool) async throws -> String
}

/// Authorization Code + PKCE 로그인. refresh token 은 키체인에, access token 은 메모리에만 둔다.
@MainActor @Observable
public final class MicrosoftAuth: TokenProvider {
    public enum State: Equatable, Sendable {
        case notConnected, connecting
        case connected(email: String)
        case failed(String)
    }

    public private(set) var state = State.notConnected {
        didSet { if state != oldValue { onChange(state) } }
    }

    @ObservationIgnored public var onChange: @MainActor (State) -> Void = { _ in }

    @ObservationIgnored private let app: MicrosoftApp
    @ObservationIgnored private let store: any RefreshTokenStore
    @ObservationIgnored private let presenter: any MicrosoftLoginPresenter
    @ObservationIgnored private let transport: any HTTPTransport
    @ObservationIgnored private let loginTimeout: Duration

    @ObservationIgnored private var access: (token: String, expiresAt: Date)?
    @ObservationIgnored private var refreshToken: String?
    @ObservationIgnored private var account: String?
    /// 키체인에 마지막으로 있던 값. 같은 값을 다시 쓰지 않으려고 둔다.
    @ObservationIgnored private var persisted: StoredRefreshToken?
    @ObservationIgnored private var refreshing: Task<String, any Error>?
    /// 로그아웃할 때마다 는다. 그 전에 시작한 요청의 결과를 버리는 데 쓴다.
    @ObservationIgnored private var session = 0

    public init(app: MicrosoftApp = .init(), store: any RefreshTokenStore, presenter: any MicrosoftLoginPresenter,
                transport: any HTTPTransport = URLSessionTransport.shared, loginTimeout: Duration = .seconds(300)) {
        self.app = app
        self.store = store
        self.presenter = presenter
        self.transport = transport
        self.loginTimeout = loginTimeout
    }

    public var isConnected: Bool { if case .connected = state { true } else { false } }

    /// 앱을 켤 때 저장된 계정으로 조용히 다시 연결한다.
    public func restore() async {
        guard state == .notConnected else { return }
        state = .connecting
        guard let stored = await store.load() else {
            state = .notConnected
            return
        }
        (refreshToken, account, persisted) = (stored.refreshToken, stored.account, stored)
        await connect()
    }

    public func signIn() async {
        guard state != .connecting else { return }
        state = .connecting
        let current = session
        do {
            let verifier = Self.random(), expected = Self.random()
            let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
            let result = try await withTimeout(loginTimeout) { [app, presenter] in
                try await presenter.authorize { Self.authorizeURL(app, redirect: $0, state: expected, challenge: challenge) }
            }
            let parameters = result.parameters
            if let error = parameters["error"] {
                throw MeowError("로그인 실패: \(error) \(parameters["error_description"] ?? "")".trimmed)
            }
            guard parameters["state"] == expected else { throw MeowError("로그인 응답의 state 가 맞지 않아요") }
            guard let code = parameters["code"] else { throw MeowError("로그인 응답에 code 가 없어요") }
            let token = try await request([
                "grant_type": "authorization_code", "code": code,
                "redirect_uri": result.redirectURI, "code_verifier": verifier,
            ])
            guard current == session else { return }
            apply(token)
            await connect()
        } catch is TimedOut {
            state = .failed("로그인 시간이 초과됐어요. 다시 시도해 주세요")
        } catch is CancellationError {
            state = .notConnected
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    public func signOut() async {
        session += 1
        refreshing?.cancel()
        (access, refreshToken, account, persisted, refreshing) = (nil, nil, nil, nil, nil)
        state = .notConnected
        await store.clear()
    }

    /// 만료 2분 전이면 새로 받는다. 여러 곳에서 동시에 불러도 갱신은 한 번만 한다.
    public func accessToken(refresh: Bool) async throws -> String {
        if !refresh, let access, access.expiresAt.timeIntervalSinceNow > 120 { return access.token }
        if let refreshing { return try await refreshing.value }
        let task = Task { try await refreshAccessToken() }
        refreshing = task
        defer { if refreshing == task { refreshing = nil } }
        return try await task.value
    }

    private func refreshAccessToken() async throws -> String {
        guard let refreshToken else { throw MicrosoftNotConnected(message: "Microsoft 계정이 연결되어 있지 않아요") }
        let current = session
        do {
            let token = try await request(["grant_type": "refresh_token", "refresh_token": refreshToken])
            guard current == session else { throw CancellationError() }
            apply(token)
            // 새 refresh token 을 저장하지 못해도 이번 access token 은 쓸 수 있다. 다음 갱신 때 다시 저장한다.
            if account != nil { try? await persist() }
            return token.access_token
        } catch let error as Rejected {
            guard current == session else { throw CancellationError() }
            (access, self.refreshToken, persisted) = (nil, nil, nil)
            state = .notConnected
            await store.clear()
            throw MicrosoftNotConnected(message: "Microsoft 로그인이 만료됐어요. 다시 로그인해 주세요 (\(error.detail))")
        }
    }

    private func connect() async {
        let current = session
        do {
            let token = try await accessToken(refresh: access == nil)
            var request = URLRequest(url: URL(string: "https://graph.microsoft.com/v1.0/me?$select=userPrincipalName")!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let response = try await transport.send(request)
            guard current == session else { return }
            guard response.isSuccess else { throw MeowError("내 정보 조회 실패 (HTTP \(response.status))") }
            struct Me: Decodable { let userPrincipalName: String? }
            let email = try JSONDecoder().decode(Me.self, from: response.data).userPrincipalName ?? account ?? ""
            account = email
            try await persist()
            guard current == session else { return }
            state = .connected(email: email)
        } catch is MicrosoftNotConnected {
            if current == session { state = .notConnected }
        } catch {
            if current == session { state = .failed(error.localizedDescription) }
        }
    }

    private func persist() async throws {
        guard let account, let refreshToken else { return }
        let next = StoredRefreshToken(account: account, refreshToken: refreshToken)
        guard next != persisted else { return }
        try await store.save(next)
        persisted = next
    }

    private func apply(_ token: TokenResponse) {
        access = (token.access_token, .now.addingTimeInterval(token.expires_in ?? 3600))
        if let refresh = token.refresh_token { refreshToken = refresh }
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Double?
    }

    /// 다시 로그인해야 하는 거절 (만료 · 폐기 · 비밀번호 변경).
    private struct Rejected: Error { let detail: String }

    private func request(_ fields: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "\(app.authority)/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let all = fields.merging(["client_id": app.clientID, "scope": MicrosoftApp.scope]) { $1 }
        request.httpBody = Data(all.map { "\($0.key)=\($0.value.formEncoded)" }.joined(separator: "&").utf8)
        let response = try await transport.send(request)
        guard response.isSuccess else {
            struct Failure: Decodable {
                let error: String?
                let error_description: String?
            }
            let failure = try? JSONDecoder().decode(Failure.self, from: response.data)
            let code = failure?.error ?? "http_\(response.status)"
            // 설명 첫 줄(AADSTS 코드)만 남긴다. 뒤는 상관 ID · 시각이다.
            let detail = "\(code) \(failure?.error_description?.normalizedLines.first ?? "")".trimmed
            if code == "invalid_grant" || code == "interaction_required" { throw Rejected(detail: detail) }
            throw MeowError("토큰 요청 실패: \(detail)")
        }
        return try JSONDecoder().decode(TokenResponse.self, from: response.data)
    }

    private nonisolated static func authorizeURL(_ app: MicrosoftApp, redirect: String, state: String, challenge: String) -> URL {
        let fields = [
            ("client_id", app.clientID), ("response_type", "code"), ("response_mode", "query"), ("redirect_uri", redirect),
            ("scope", MicrosoftApp.scope), ("state", state), ("code_challenge", challenge), ("code_challenge_method", "S256"),
            ("prompt", "select_account"),
        ]
        return URL(string: "\(app.authority)/authorize?" + fields.map { "\($0.0)=\($0.1.formEncoded)" }.joined(separator: "&"))!
    }

    private static func random() -> String {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }).base64URL
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension String {
    /// 쿼리 · 폼 값으로 안전하게. 예약 문자를 모두 바꾼다.
    var formEncoded: String {
        addingPercentEncoding(withAllowedCharacters: .init(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? self
    }
}

struct TimedOut: Error {}

/// 시간 안에 끝나지 않으면 `work` 를 취소하고 `TimedOut` 을 던진다.
func withTimeout<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask(operation: work)
        group.addTask {
            try await Task.sleep(for: limit)
            throw TimedOut()
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}
