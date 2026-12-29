import Foundation
import Observation

public struct SupabaseConfig: Equatable, Sendable {
    public var url: String
    public var key: String
    public init(url: String, key: String) {
        self.url = url
        self.key = key
    }
}

/// 앱 설정. 토큰 · 키는 키체인에, 조직 · 주소 · 목록은 UserDefaults 에 둔다. 환경변수가 있으면 그 값이 먼저다.
@MainActor @Observable
public final class AppSettings {
    public static let defaultOrg = "Team-AIVN"

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let secrets: any SecretStore

    /// 값이 바뀌면 화면이 새 토큰으로 대시보드를 다시 만든다.
    public private(set) var githubToken: String?
    public private(set) var supabase: SupabaseConfig?
    public private(set) var org: String

    public init(defaults: UserDefaults = .standard, secrets: any SecretStore = Keychain(), legacy: LegacyConfig? = .standard,
                environment: [String: String] = [:]) {
        self.defaults = defaults
        self.secrets = secrets
        legacy?.importOnce(into: defaults, secrets: secrets)
        org = environment["MEOW_GITHUB_ORG"]?.nonBlank ?? defaults.string(forKey: Key.org)?.nonBlank ?? Self.defaultOrg
        githubToken = environment["GITHUB_TOKEN"]?.nonBlank ?? secrets.read(.githubToken)
        if let url = environment["MEOW_SUPABASE_URL"]?.nonBlank ?? defaults.string(forKey: Key.supabaseURL),
           let key = environment["MEOW_SUPABASE_ANON_KEY"]?.nonBlank ?? secrets.read(.supabaseKey) {
            supabase = SupabaseConfig(url: url, key: key)
        }
    }

    public func saveGitHubToken(_ token: String) throws {
        try secrets.write(token.trimmed, for: .githubToken)
        githubToken = token.trimmed
    }

    /// 비우면 기본 조직으로 돌아간다.
    public func saveOrg(_ org: String) {
        self.org = org.nonBlank ?? Self.defaultOrg
        defaults.set(self.org, forKey: Key.org)
    }

    public func clearGitHubToken() throws {
        try secrets.delete(.githubToken)
        githubToken = nil
    }

    public func saveSupabase(_ config: SupabaseConfig) throws {
        var config = SupabaseConfig(url: config.url.trimmed, key: config.key.trimmed)
        while config.url.hasSuffix("/") { config.url.removeLast() }
        guard let url = URLComponents(string: config.url), url.scheme == "https", url.host?.isEmpty == false else {
            throw MeowError("URL 은 https:// 로 시작해야 해요")
        }
        guard !config.key.isEmpty else { throw MeowError("anon key 를 넣어 주세요") }
        try secrets.write(config.key, for: .supabaseKey)
        defaults.set(config.url, forKey: Key.supabaseURL)
        supabase = config
    }

    public func clearSupabase() throws {
        try secrets.delete(.supabaseKey)
        defaults.removeObject(forKey: Key.supabaseURL)
        supabase = nil
    }

    /// 주간회의 표에서 내 행을 찾는 이름.
    var reportName: String? {
        get { defaults.string(forKey: Key.reportName)?.nonBlank }
        set { defaults.set(newValue, forKey: Key.reportName) }
    }

    /// 찾아 둔 주간회의 폴더.
    public var weeklyFolder: String? {
        get { defaults.string(forKey: Key.weeklyFolder) }
        set { defaults.set(newValue, forKey: Key.weeklyFolder) }
    }

    public var microsoftApp: MicrosoftApp {
        var app = MicrosoftApp()
        if let id = defaults.string(forKey: Key.msClientID)?.nonBlank { app.clientID = id }
        if let id = defaults.string(forKey: Key.msTenantID)?.nonBlank { app.tenantID = id }
        return app
    }

    /// 저장한 적이 없으면 nil (빈 목록과 다르다).
    var favoriteRepos: [String]? {
        get { defaults.stringArray(forKey: Key.favorites) }
        set { defaults.set(newValue, forKey: Key.favorites) }
    }

    var checkedRepos: [String]? {
        get { defaults.stringArray(forKey: Key.checked) }
        set { defaults.set(newValue, forKey: Key.checked) }
    }

    var commentsLastSeen: Date? {
        get { defaults.string(forKey: Key.commentsLastSeen).flatMap(MeowTime.parse) }
        set { defaults.set(newValue.map(MeowTime.iso), forKey: Key.commentsLastSeen) }
    }

    /// 새 댓글 기준 시각. '모두 확인' 을 누른 적이 없으면 최근 7일.
    func commentsBaseline() -> Date { commentsLastSeen ?? .now.addingTimeInterval(-7 * 86_400) }

    enum Key {
        static let org = "org"
        static let supabaseURL = "supabaseURL"
        static let favorites = "favoriteRepos"
        static let checked = "checkedRepos"
        static let commentsLastSeen = "commentsLastSeen"
        static let reportName = "reportName"
        static let weeklyFolder = "weeklyFolder"
        static let msClientID = "msClientID"
        static let msTenantID = "msTenantID"
        static let legacyImported = "legacyConfigImported"
    }
}
