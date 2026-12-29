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

/// 앱 전체 상태. GitHub 토큰이 바뀌면 대시보드를 새로 만든다.
@MainActor @Observable
final class AppModel {
    let settings: AppSettings
    private(set) var dashboard: DashboardModel?
    /// 마지막 화면은 저장하지 않는다. GitHub 로 시작하고, 토큰이 없으면 구내 식당.
    var screen: Screen

    init() {
        #if DEBUG && os(macOS)
        let settings = AppSettings(secrets: Keychain(suffix: ".dev"))
        #else
        let settings = AppSettings()
        #endif
        self.settings = settings
        screen = settings.githubToken == nil ? .cafeteria : .github
        connect()
    }

    /// 메뉴를 누를 때마다 (같은 화면을 다시 눌러도) 그 화면을 새로 받는다.
    func open(_ screen: Screen) {
        self.screen = screen
        sync(screen)
    }

    func sync(_ screen: Screen) {
        switch screen {
        case .github: dashboard?.syncIfIdle()
        case .weeklyReport, .attendance, .cafeteria: break // 각 화면을 옮길 때 연결한다.
        }
    }

    /// 앱이 앞으로 나왔을 때.
    func syncQuietly() { dashboard?.syncQuietly() }

    func saveToken(_ token: String) throws {
        try settings.saveGitHubToken(token)
        connect()
    }

    private func connect() {
        dashboard = settings.githubToken.map { DashboardModel(loader: GitHubClient(token: $0), settings: settings) }
        dashboard?.refresh()
    }
}
