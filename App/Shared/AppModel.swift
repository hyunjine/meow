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
    let weekly: WeeklyModel
    let cafeteria: CafeteriaModel
    let cafeteriaPhotos = ImageLoader(token: nil, folder: .cachesDirectory.appending(path: "\(Bundle.main.bundleIdentifier ?? "Meow")/cafeteria"))
    var lightbox: Lightbox?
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
        #if DEBUG
        let settings = SampleMicrosoft.isOn ? SampleGitHub.settings() : AppSettings(secrets: Keychain(suffix: suffix), environment: environment)
        #else
        let settings = AppSettings(secrets: Keychain(suffix: suffix), environment: environment)
        #endif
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
        let documents = WeeklyClient(graph: graph, folder: settings.weeklyFolder) { folder in await MainActor.run { settings.weeklyFolder = folder } }
        #if DEBUG
        weekly = SampleMicrosoft.isOn
            ? WeeklyModel(auth: microsoft, documents: SampleWeeklyDocuments(), settings: settings, file: .none)
            : WeeklyModel(auth: microsoft, documents: documents, settings: settings, file: .standard())
        #else
        weekly = WeeklyModel(auth: microsoft, documents: documents, settings: settings, file: .standard())
        #endif
        let kakao = KakaoChannel()
        cafeteria = CafeteriaModel { try await kakao.week($0) }
        screen = settings.githubToken == nil ? .cafeteria : .github
        #if DEBUG
        if let start = environment["MEOW_START_SCREEN"].flatMap(Screen.init) { screen = start }
        #endif
        connect()
        microsoft.onChange = { [weak self] state in
            switch state {
            case .connected:
                if self?.screen == .attendance { self?.schedule.loadIfNeeded() }
                self?.weekly.syncIfIdle()
            case .notConnected:
                self?.schedule.reset()
                Task { await calendar.reset() }
            case .connecting, .failed: break
            }
        }
        Task { await microsoft.restore() }
        cafeteria.start()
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
        case .weeklyReport: weekly.syncIfIdle()
        case .cafeteria: cafeteria.syncIfIdle()
        }
    }

    func waitForSync(_ screen: Screen) async {
        switch screen {
        case .github: await github?.dashboard.waitForFetch()
        case .attendance: await schedule.waitForSync()
        case .weeklyReport: await weekly.waitForSync()
        case .cafeteria: await cafeteria.waitForSync()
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
        case .weeklyReport:
            let last = weekly.lastSync
            var state = syncState(last.map { ($0.at, $0.failed) }, isLoading: weekly.isSyncing, canSync: weekly.canSync)
            guard let last, !last.failed else { return state }
            guard let doc = last.doc else {
                state.label = "마지막 동기화 · 보고 메일 없음"
                state.isHealthy = false
                return state
            }
            state.label = doc.source == .mail ? "마지막 동기화 · 보고 메일" : "마지막 동기화 · 폴더"
            #if os(macOS)
            state.value += " · Week \(doc.doc.week)-\(doc.doc.nextWeek) 문서"
            #else
            state.value += " · W\(doc.doc.week)-\(doc.doc.nextWeek) 문서"
            #endif
            return state
        case .cafeteria: return syncState(cafeteria.lastSync, isLoading: cafeteria.isLoading)
        }
    }

    /// 당겨서 새로고침할 수 있는 화면인지. 저장 중처럼 잠깐 막히는 것은 여기서 가리지 않는다 (스크롤 위치가 풀린다).
    func canPull(_ screen: Screen) -> Bool {
        switch screen {
        case .github: github != nil
        case .weeklyReport: microsoft.isConnected && weekly.reportName != nil
        case .attendance: microsoft.isConnected
        case .cafeteria: true
        }
    }

    /// 회사 계정으로 받은 것을 함께 비운다. 로그인이 만료된 때에는 반영하지 않은 편집을 지키려고 비우지 않는다.
    func signOut() async {
        await microsoft.signOut()
        weekly.reset()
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
        #if os(macOS)
        github?.dashboard.onNotices = { Notifier.shared.post($0) }
        #endif
        weekly.drafts = settings.githubToken.map { token in
            #if os(macOS)
            DraftBuilder(github: GitHubClient(token: token), org: settings.org, summarize: ClaudeCLI.summarize)
            #else
            DraftBuilder(github: GitHubClient(token: token), org: settings.org) { _ in nil }
            #endif
        }
        #if DEBUG
        if SampleMicrosoft.isOn { weekly.drafts = SampleGitHub() }
        #endif
    }
}
