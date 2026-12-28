import MeowCore
import SwiftUI

/// 설정 화면의 입력값과 저장 동작. 맥 · 아이폰이 함께 쓴다.
@MainActor @Observable
final class SettingsEditor {
    var token = ""
    private(set) var tokenError: String?
    private(set) var isChecking = false
    var org: String
    var supabaseURL: String
    var supabaseKey = ""
    private(set) var supabaseError: String?

    /// 토큰을 저장하거나 지운 뒤.
    @ObservationIgnored var onGitHubChange: () -> Void = {}
    @ObservationIgnored private let app: AppModel

    init(app: AppModel) {
        self.app = app
        org = app.settings.org
        supabaseURL = app.settings.supabase?.url ?? ""
    }

    var hasToken: Bool { app.settings.githubToken != nil }

    var gitHubStatus: String {
        guard hasToken else { return "연결 안 됨" }
        return app.github?.dashboard.snapshot.map { "연결됨 · @\($0.viewer.login)" } ?? "토큰 저장됨"
    }

    var tokenPlaceholder: String { hasToken ? "새 토큰으로 바꾸기 (ghp_… / github_pat_…)" : "ghp_… 또는 github_pat_…" }
    var canSaveToken: Bool { !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isChecking }

    func saveToken() {
        guard canSaveToken else { return }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        isChecking = true
        tokenError = nil
        Task {
            defer { isChecking = false }
            do {
                _ = try await GitHubClient(token: token).viewerLogin()
            } catch GitHubError.unauthorized(let status, _) {
                tokenError = "토큰이 올바르지 않거나 권한이 부족해요 (HTTP \(status))"
                return
            } catch {
                tokenError = "확인하지 못했어요: \(error.localizedDescription)"
                return
            }
            do {
                try app.saveToken(token)
                self.token = ""
                onGitHubChange()
            } catch { tokenError = error.localizedDescription }
        }
    }

    var canSaveOrg: Bool {
        let org = org.trimmingCharacters(in: .whitespacesAndNewlines)
        return !org.isEmpty && org != app.settings.org
    }

    func saveOrg() {
        guard canSaveOrg else { return }
        app.saveOrg(org.trimmingCharacters(in: .whitespacesAndNewlines))
        org = app.settings.org
    }

    var supabase: SupabaseConfig? { app.settings.supabase }
    var supabaseStatus: String { supabase.map { "켜짐 · \($0.url)" } ?? "꺼짐 (설정 없음)" }
    var keyPlaceholder: String { supabase == nil ? "anon key" : "anon key (저장됨 · 바꿀 때만 입력)" }
    var canSaveSupabase: Bool { !supabaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func saveSupabase() {
        guard canSaveSupabase else { return }
        let key = supabaseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try app.saveSupabase(SupabaseConfig(url: supabaseURL, key: key.isEmpty ? supabase?.key ?? "" : key))
            supabaseURL = supabase?.url ?? ""
            supabaseKey = ""
            supabaseError = nil
        } catch { supabaseError = error.localizedDescription }
    }

    // MARK: 확인창

    var disconnectGitHub: Confirmation {
        #if os(macOS)
        let device = "이 맥"
        #else
        let device = "이 아이폰"
        #endif
        return Confirmation(title: "GitHub 연결 해제", message: "\(device)에 저장된 토큰을 지워요.\n다시 쓰려면 토큰을 새로 넣어야 해요.", action: "연결 해제") { [self] in
            do {
                try app.disconnectGitHub()
                tokenError = nil
                onGitHubChange()
            } catch { tokenError = error.localizedDescription }
        }
    }

    var clearSupabase: Confirmation {
        Confirmation(title: "실시간 알림 지우기", message: "저장된 URL 과 키를 지우고 실시간 반영을 꺼요. 지울까요?", action: "지우기") { [self] in
            do {
                try app.clearSupabase()
                (supabaseURL, supabaseKey, supabaseError) = ("", "", nil)
            } catch { supabaseError = error.localizedDescription }
        }
    }

    // MARK: 안내 문구

    static let classicScopes = "필요 권한 — Classic: repo, read:org"
    var fineGrainedScopes: String {
        "Fine-grained: \(app.settings.org) 조직 · 모든 저장소, Pull requests · Contents 읽기/쓰기(머지), Issues · Metadata 읽기, 조직 Members 읽기"
    }
    static let newTokenURL = URL(string: "https://github.com/settings/tokens/new?scopes=repo,read:org&description=Meow")!
    static let microsoftGuide = "주간 보고(메일 · OneDrive 문서)와 출근(TeamAIVN 공용 캘린더)에 써요. 회사 계정으로 로그인해 주세요."
}

extension AppModel {
    var signOutConfirmation: Confirmation {
        Confirmation(title: "Microsoft 로그아웃", message: "주간 보고와 출근을 함께 쓸 수 없게 돼요. 로그아웃할까요?", action: "로그아웃") { [self] in
            Task { await microsoft.signOut() }
        }
    }

    func signIn() { Task { await microsoft.signIn() } }
}
