import Foundation
import Testing
@testable import MeowCore

private actor MemoryTokens: RefreshTokenStore {
    private(set) var stored: StoredRefreshToken?
    init(_ token: String? = nil) { stored = token.map { StoredRefreshToken(account: "me@corp.example", refreshToken: $0) } }
    func load() -> StoredRefreshToken? { stored }
    func save(_ token: StoredRefreshToken) { stored = token }
    func clear() { stored = nil }
}

private struct Login: MicrosoftLoginPresenter {
    var respond: @Sendable (URL) async throws -> [String: String]
    func authorize(_ makeURL: @escaping @Sendable (String) -> URL) async throws -> LoginRedirect {
        LoginRedirect(redirectURI: "http://localhost:1", parameters: try await respond(makeURL("http://localhost:1")))
    }

    static let approve = Login { url in
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        return ["code": "c", "state": items.first { $0.name == "state" }!.value!]
    }
}

private func microsoft(tokenStatus: Int = 200, token: String = #"{"access_token":"a","refresh_token":"r2","expires_in":3600}"#,
                       meStatus: Int = 200) -> StubTransport {
    StubTransport { request in
        request.url!.path.hasSuffix("/token")
            ? HTTPResult(status: tokenStatus, data: Data(token.utf8))
            : HTTPResult(status: meStatus, data: Data(#"{"userPrincipalName":"me@corp.example"}"#.utf8))
    }
}

@MainActor @Suite struct MicrosoftAuthTests {
    @Test func signsInAndStoresRefreshToken() async {
        let store = MemoryTokens()
        let auth = MicrosoftAuth(store: store, presenter: Login.approve, transport: microsoft())
        await auth.signIn()
        #expect(auth.state == .connected(email: "me@corp.example"))
        #expect(await store.stored?.refreshToken == "r2")
    }

    @Test func restoresFromStoredToken() async {
        let store = MemoryTokens("r1")
        let auth = MicrosoftAuth(store: store, presenter: Login.approve, transport: microsoft())
        await auth.restore()
        #expect(auth.isConnected)
        // 바뀐 토큰을 이어서 저장한다.
        #expect(await store.stored?.refreshToken == "r2")
    }

    @Test func nothingStoredMeansNotConnected() async {
        let auth = MicrosoftAuth(store: MemoryTokens(), presenter: Login.approve, transport: microsoft())
        await auth.restore()
        #expect(auth.state == .notConnected)
    }

    @Test func expiredTokenIsForgotten() async {
        let store = MemoryTokens("old")
        let auth = MicrosoftAuth(store: store, presenter: Login.approve,
                                 transport: microsoft(tokenStatus: 400, token: #"{"error":"invalid_grant","error_description":"AADSTS700082: expired\r\nTrace"}"#))
        await auth.restore()
        #expect(auth.state == .notConnected)
        #expect(await store.stored == nil)
    }

    /// 서버 장애로 로그인을 잃으면 안 된다.
    @Test func serverErrorKeepsStoredToken() async {
        let store = MemoryTokens("r1")
        let auth = MicrosoftAuth(store: store, presenter: Login.approve, transport: microsoft(tokenStatus: 503, token: ""))
        await auth.restore()
        #expect(auth.state == .failed("토큰 요청 실패: http_503"))
        #expect(await store.stored?.refreshToken == "r1")
    }

    @Test func rejectsForgedState() async {
        let auth = MicrosoftAuth(store: MemoryTokens(), presenter: Login { _ in ["code": "c", "state": "x"] }, transport: microsoft())
        await auth.signIn()
        #expect(auth.state == .failed("로그인 응답의 state 가 맞지 않아요"))
    }

    @Test func timesOut() async {
        let auth = MicrosoftAuth(store: MemoryTokens(), presenter: Login { _ in try await Task.sleep(for: .seconds(60)); return [:] },
                                 transport: microsoft(), loginTimeout: .milliseconds(20))
        await auth.signIn()
        #expect(auth.state == .failed("로그인 시간이 초과됐어요. 다시 시도해 주세요"))
    }

    @Test func signOutClearsEverything() async {
        let store = MemoryTokens("r1")
        let auth = MicrosoftAuth(store: store, presenter: Login.approve, transport: microsoft())
        await auth.restore()
        await auth.signOut()
        #expect(auth.state == .notConnected)
        #expect(await store.stored == nil)
        await #expect(throws: MicrosoftNotConnected.self) { try await auth.accessToken(refresh: false) }
    }
}

private struct FixedToken: TokenProvider {
    func accessToken(refresh: Bool) async throws -> String { refresh ? "new" : "old" }
}

@Suite struct GraphClientTests {
    @Test func retriesOnceWithNewToken() async throws {
        struct Me: Decodable { let id: String }
        let graph = GraphClient(tokens: FixedToken(), transport: StubTransport { request in
            request.value(forHTTPHeaderField: "Authorization") == "Bearer new"
                ? HTTPResult(status: 200, data: Data(#"{"id":"1"}"#.utf8)) : HTTPResult(status: 401, data: Data())
        })
        #expect(try await graph.get("/me", as: Me.self).id == "1")
    }

    @Test func neverSendsTokenElsewhere() async {
        let graph = GraphClient(tokens: FixedToken(), transport: StubTransport { _ in HTTPResult(status: 200, data: Data("{}".utf8)) })
        await #expect(throws: MeowError.self) { try await graph.all("https://evil.example/me", of: String.self) }
    }

    @Test func downloadLinkGetsNoToken() async throws {
        let graph = GraphClient(tokens: FixedToken(), transport: StubTransport { request in
            guard request.url!.host == "graph.microsoft.com" else {
                #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
                return HTTPResult(status: 200, data: Data("docx".utf8))
            }
            return HTTPResult(status: 200, data: Data(#"{"id":"i","eTag":"v1","@microsoft.graph.downloadUrl":"https://files.example/x"}"#.utf8))
        })
        let file = try await graph.download(drive: "d", item: "i")
        #expect(file.eTag == "v1" && file.data == Data("docx".utf8))
    }

    @Test func uploadIsConditional() async throws {
        func upload(_ status: Int) async throws -> String? {
            try await GraphClient(tokens: FixedToken(), transport: StubTransport { request in
                #expect(request.value(forHTTPHeaderField: "If-Match") == "v1" && request.httpMethod == "PUT")
                return HTTPResult(status: status, data: Data(#"{"eTag":"v2"}"#.utf8))
            }).upload(drive: "d", item: "i", data: Data(), ifMatch: "v1")
        }
        #expect(try await upload(200) == "v2")
        await #expect(throws: DocumentChanged.self) { try await upload(412) }
        await #expect(throws: DocumentLocked.self) { try await upload(423) }
    }
}

#if os(macOS)
@Suite struct LoopbackServerTests {
    @Test(arguments: ["127.0.0.1", "[::1]", "localhost"]) func returnsLoginResult(host: String) async throws {
        let result = try await LoopbackServer().run { port in
            let session = URLSession(configuration: .ephemeral)
            let (_, icon) = try await session.data(from: URL(string: "http://\(host):\(port)/favicon.ico")!)
            #expect((icon as? HTTPURLResponse)?.statusCode == 404)
            let (page, _) = try await session.data(from: URL(string: "http://\(host):\(port)/?code=a%2Fb&state=s+1")!)
            #expect(String(decoding: page, as: UTF8.self).contains("Meow 로그인 처리 완료"))
        }
        #expect(result == ["code": "a/b", "state": "s 1"])
    }

    @Test func stopsWhenCancelled() async {
        let task = Task { try await LoopbackServer().run { _ in } }
        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
#endif

@MainActor @Suite struct EnvironmentSettingsTests {
    @Test func environmentComesFirst() throws {
        let defaults = freshDefaults()
        let secrets = MemorySecrets([.githubToken: "stored", .supabaseKey: "k"])
        let environment = ["GITHUB_TOKEN": "env", "MEOW_GITHUB_ORG": "Org", "MEOW_SUPABASE_URL": "https://e.example", "MEOW_SUPABASE_ANON_KEY": " "]
        let settings = AppSettings(defaults: defaults, secrets: secrets, legacy: nil, environment: environment)
        #expect(settings.githubToken == "env")
        #expect(settings.org == "Org")
        #expect(settings.supabase == SupabaseConfig(url: "https://e.example", key: "k"))
        settings.saveOrg(" ")
        #expect(settings.org == AppSettings.defaultOrg)
    }
}
