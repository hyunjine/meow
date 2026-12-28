import MeowCore
import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case github, weeklyReport, attendance, cafeteria

    var id: Self { self }

    /// 메뉴에 보이는 이름.
    var label: String {
        switch self {
        case .github: "GitHub"
        case .weeklyReport: "주간 보고"
        case .attendance: "출근"
        case .cafeteria: "구내 식당"
        }
    }

    /// 화면 위쪽 제목.
    var title: String { self == .weeklyReport ? "주간 업무 보고" : label }

    @ViewBuilder var icon: some View {
        switch self {
        case .github: Image(.gitHubMark)
        case .weeklyReport: Image(systemName: "text.document")
        case .attendance: Image(systemName: "calendar")
        case .cafeteria: Image(systemName: "fork.knife")
        }
    }
}

/// 제목 줄의 동기화 상태: 점 + 라벨 + 값.
struct SyncState: Equatable {
    var label = "마지막 동기화"
    var value: String
    var isHealthy = true
    var isLoading = false
}

/// 앱 전체 상태.
@MainActor @Observable
final class AppModel {
    let settings: AppSettings
    let microsoft: MicrosoftAuth
    private(set) var github: GitHubSession?
    /// 마지막 화면은 저장하지 않는다. GitHub 로 시작하고, 아이폰은 토큰이 없으면 구내 식당.
    var screen: Screen

    init() {
        let environment = ProcessInfo.processInfo.environment
        #if DEBUG && os(macOS)
        let suffix = ".dev"
        #else
        let suffix = ""
        #endif
        #if os(macOS)
        let presenter = BrowserLogin()
        #else
        let presenter = InAppLogin()
        #endif
        let settings = AppSettings(secrets: Keychain(suffix: suffix), environment: environment)
        self.settings = settings
        microsoft = MicrosoftAuth(app: settings.microsoftApp, store: MicrosoftKeychain(suffix: suffix), presenter: presenter)
        screen = settings.githubToken == nil ? .cafeteria : .github
        #if DEBUG
        if let start = environment["MEOW_START_SCREEN"].flatMap(Screen.init) { screen = start }
        #endif
        connect()
        Task { await microsoft.restore() }
    }

    /// 메뉴를 누를 때마다 (같은 화면을 다시 눌러도) 그 화면을 새로 받는다.
    func open(_ screen: Screen) {
        self.screen = screen
        sync(screen)
    }

    /// 불러오는 중이면 건너뛴다.
    func sync(_ screen: Screen) {
        switch screen {
        case .github: github?.dashboard.syncIfIdle()
        case .weeklyReport, .attendance, .cafeteria: break // 각 화면을 옮길 때 연결한다.
        }
    }

    func waitForSync(_ screen: Screen) async {
        switch screen {
        case .github: await github?.dashboard.waitForFetch()
        case .weeklyReport, .attendance, .cafeteria: break
        }
    }

    /// 보여 줄 것이 없으면 nil.
    func syncState(_ screen: Screen) -> SyncState? {
        switch screen {
        case .github:
            guard let dashboard = github?.dashboard else { return nil }
            let value = dashboard.snapshot.map { MeowTime.syncLabel($0.fetchedAt) } ?? "아직 동기화 안 함"
            return SyncState(value: value, isHealthy: dashboard.failure == nil, isLoading: dashboard.isLoading)
        case .weeklyReport, .attendance, .cafeteria: return nil
        }
    }

    /// 앱이 앞으로 나왔을 때.
    func syncQuietly() { github?.dashboard.syncQuietly() }

    func saveToken(_ token: String) throws {
        try settings.saveGitHubToken(token)
        connect()
    }

    func disconnectGitHub() throws {
        try settings.clearGitHubToken()
        connect()
    }

    func saveOrg(_ org: String) {
        settings.saveOrg(org)
        connect()
    }

    func saveSupabase(_ config: SupabaseConfig) throws {
        try settings.saveSupabase(config)
        github?.connectRealtime(settings.supabase)
    }

    func clearSupabase() throws {
        try settings.clearSupabase()
        github?.connectRealtime(nil)
    }

    private func connect() {
        github = settings.githubToken.map { GitHubSession(token: $0, settings: settings) }
    }
}
