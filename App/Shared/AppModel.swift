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

    var subtitle: String? {
        switch self {
        case .github: return nil
        case .weeklyReport:
            #if os(macOS)
            let sync = "동기화를 눌러 주세요"
            #else
            let sync = "아래로 당겨 새로고침해 주세요"
            #endif
            return "보고 메일이 오면 \(sync) · 메일에서 보고 문서 링크를 찾아 이번 주 PR 로 초안을 만들어요"
        case .attendance: return "TeamAIVN 공용 캘린더 · 사무실/재택 제외"
        case .cafeteria: return "kt대덕2연구센터 구내 식당 · 카카오톡 채널"
        }
    }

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
    var canSync = true
}

/// 앱 전체 상태.
@MainActor @Observable
final class AppModel {
    let settings: AppSettings
    let microsoft: MicrosoftAuth
    let schedule: ScheduleModel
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
        #if DEBUG
        let store: any RefreshTokenStore = SampleMicrosoft.isOn ? SampleMicrosoft() : MicrosoftKeychain(suffix: suffix)
        let transport: any HTTPTransport = SampleMicrosoft.isOn ? SampleMicrosoft() : URLSessionTransport.shared
        #else
        let store = MicrosoftKeychain(suffix: suffix), transport = URLSessionTransport.shared
        #endif
        microsoft = MicrosoftAuth(app: settings.microsoftApp, store: store, presenter: presenter, transport: transport)
        let graph = GraphClient(tokens: microsoft, transport: transport)
        let calendar = ScheduleClient(graph: graph)
        schedule = ScheduleModel(auth: microsoft) { try await calendar.week($0) }
        screen = settings.githubToken == nil ? .cafeteria : .github
        #if DEBUG
        if let start = environment["MEOW_START_SCREEN"].flatMap(Screen.init) { screen = start }
        #endif
        connect()
        microsoft.onChange = { [weak self] state in
            switch state {
            case .connected:
                if self?.screen == .attendance { self?.schedule.loadIfNeeded() }
            case .notConnected:
                self?.schedule.reset()
                Task { await calendar.reset() }
            case .connecting, .failed: break
            }
        }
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
        case .attendance: schedule.syncIfIdle()
        case .weeklyReport, .cafeteria: break // 각 화면을 옮길 때 연결한다.
        }
    }

    func waitForSync(_ screen: Screen) async {
        switch screen {
        case .github: await github?.dashboard.waitForFetch()
        case .attendance: await schedule.waitForSync()
        case .weeklyReport, .cafeteria: break
        }
    }

    /// 보여 줄 것이 없으면 nil.
    func syncState(_ screen: Screen) -> SyncState? {
        switch screen {
        case .github:
            guard let dashboard = github?.dashboard else { return nil }
            let value = dashboard.snapshot.map { MeowTime.syncLabel($0.fetchedAt) } ?? "아직 동기화 안 함"
            return SyncState(value: value, isHealthy: dashboard.failure == nil, isLoading: dashboard.isLoading)
        case .attendance:
            return syncState(schedule.lastSync, isLoading: schedule.isLoading, canSync: microsoft.isConnected)
        case .weeklyReport, .cafeteria: return nil
        }
    }

    private func syncState(_ last: (at: Date, failed: Bool)?, isLoading: Bool, canSync: Bool = true) -> SyncState {
        SyncState(label: last?.failed == true ? "마지막 동기화 · 실패" : "마지막 동기화", value: last.map { MeowTime.syncLabel($0.at) } ?? "아직 동기화 안 함",
                  isHealthy: last?.failed == false, isLoading: isLoading, canSync: canSync)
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
