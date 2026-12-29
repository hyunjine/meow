import MeowCore
import SwiftUI

/// 데이터 연결을 확인하는 임시 목록. 디자인(G-01 ~)대로 옮길 때 바꾼다.
struct GitHubScreen: View {
    let app: AppModel

    var body: some View {
        if let dashboard = app.dashboard {
            List {
                SyncStatus(dashboard: dashboard)
                if let message = dashboard.failure?.message { Text(message).foregroundStyle(.red) }
                Section("리뷰 대기 PR \(dashboard.visiblePullRequests.count)") {
                    ForEach(dashboard.visiblePullRequests) { row($0.title, "\($0.repo) #\($0.number) · \($0.author)") }
                }
                ForEach(DashboardTab.allCases) { tab in
                    let items = dashboard.visibleItems(tab)
                    Section("\(tab.label) \(items.count)") {
                        if let error = dashboard.snapshot?.section(tab)?.error { Text(error).foregroundStyle(.red) }
                        ForEach(items) { row($0.title, "\($0.repo) #\($0.number) · \($0.author)") }
                    }
                }
            }
            .refreshable {
                dashboard.syncIfIdle()
                await dashboard.waitForFetch()
            }
        } else {
            ContentUnavailableView("GitHub 토큰이 없어요", systemImage: "key", description: Text("설정에서 토큰을 넣어 주세요"))
        }
    }

    private func row(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).lineLimit(2)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private extension LoadFailure {
    var message: String {
        switch self {
        case .auth(let detail), .rateLimited(let detail, _, _, _), .other(let detail): detail
        }
    }
}

struct ScreenContent: View {
    let app: AppModel
    let screen: Screen

    var body: some View {
        switch screen {
        case .github: GitHubScreen(app: app)
        case .weeklyReport, .attendance, .cafeteria:
            ContentUnavailableView { Label { Text("아직 옮기는 중이에요") } icon: { screen.icon } }
        }
    }
}

/// 토큰만 넣는 임시 설정. 설정 화면을 옮길 때 바꾼다.
struct TokenForm: View {
    let app: AppModel
    @State private var token = ""
    @State private var error: String?

    var body: some View {
        Form {
            Section("GitHub") {
                LabeledContent("상태", value: app.settings.githubToken == nil ? "연결 안 됨" : "연결됨")
                SecureField("토큰", text: $token)
                Button("저장") {
                    do {
                        try app.saveToken(token)
                        token = ""
                        error = nil
                    } catch { self.error = error.localizedDescription }
                }
                .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
    }
}
