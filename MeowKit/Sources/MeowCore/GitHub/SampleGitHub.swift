#if DEBUG
import Foundation

/// 개발용 예시 GitHub. 네트워크를 쓰지 않아 실제 레포가 화면에 나오지 않는다.
public struct SampleGitHub: DashboardLoading, MergeService, DraftBuilding {
    private static let owner = "meow-lab"
    private static let me = "nabi"
    private static let featLabel = Chip("Feat", .blue), fixLabel = Chip("Fix", .orange), docsLabel = Chip("Docs", .gray)

    public init() {}

    /// 쓰던 설정을 건드리지 않는 메모리 전용 설정.
    @MainActor public static func settings() -> AppSettings {
        let name = "com.aivn.meow.sample"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defaults.set(owner, forKey: AppSettings.Key.org)
        defaults.set(["cat-ios", "cat-android", "cat-api", "design-system", "docs"].map { "\(owner)/\($0)" }, forKey: AppSettings.Key.favorites)
        defaults.set(["cat-ios", "cat-android", "cat-api"].map { "\(owner)/\($0)" }, forKey: AppSettings.Key.checked)
        defaults.set("김나비", forKey: AppSettings.Key.reportName)
        return AppSettings(defaults: defaults, secrets: Secrets(), legacy: nil)
    }

    private struct Secrets: SecretStore {
        func read(_ key: SecretKey) -> String? { key == .githubToken ? "sample" : nil }
        func write(_ value: String, for key: SecretKey) {}
        func delete(_ key: SecretKey) {}
    }

    // MARK: 대시보드

    public func snapshot(org: String, lastSeen: @escaping @Sendable () async -> Date) async throws -> DashboardSnapshot {
        let reviews = [
            pull("cat-ios", 128, "feat: 프로필 사진 자르기 화면 추가", "dubu", hours: 1, .pass, [Self.featLabel], "feat/#120-photo-crop"),
            pull("cat-api", 342, "fix: 알림 재시도가 두 번 발송되는 문제 수정", "mango", hours: 3, .fail, [Self.fixLabel], "fix/#338-duplicate-push"),
            pull("cat-android", 87, "feat: 위젯에 오늘 일정 표시", "choco", hours: 5, .pending, [Self.featLabel], "feat/#80-today-widget", isDraft: true),
            pull("cat-ios", 125, "refactor: 네트워크 계층을 async/await 로 정리", "dubu", hours: 26, .pass, [], "refactor/#119-async"),
        ]
        var mine = item(.pullRequest, "cat-ios", 131, "feat: 검색 결과에 최근 검색어 표시", Self.me, hours: 2, [Self.featLabel])
        mine.badges = [Chip("승인 1", .green), Chip("CI · 통과", .green)]
        mine.detail = "미해결 스레드 0 · 댓글 2"
        mine.reviewState = "APPROVED"
        mine.branches = PRBranches(head: "feat/#121-recent-search", base: "develop")
        mine.body = """
        ## 변경 사항
        - 검색창을 누르면 **최근 검색어** 5개를 보여 줘요
        - 검색어마다 지우기 버튼을 두고, 한 번에 모두 지울 수도 있어요
        - 기록은 기기에만 저장해요

        ## 확인
        - [x] 단위 테스트 추가
        - [x] 다크 모드 확인
        - [ ] 작은 화면에서 한 번 더 확인

        > closes #121
        """
        var draft = item(.pullRequest, "cat-android", 90, "fix: 화면 회전 시 입력이 사라지는 문제 수정", Self.me, hours: 20, [Self.fixLabel])
        draft.badges = [Chip("리뷰 대기", .orange), Chip("CI · 진행 중", .orange)]
        draft.branches = PRBranches(head: "fix/#84-rotation", base: "develop")
        let issues = [
            item(.issue, "cat-ios", 133, "오프라인에서도 최근 목록 보여 주기", "mango", hours: 4, [Self.featLabel]),
            item(.issue, "cat-api", 345, "이미지 업로드 용량 제한 안내 문구 다듬기", "choco", hours: 9, [Self.docsLabel]),
            item(.issue, "cat-android", 91, "알림 채널 이름이 영어로 나와요", Self.me, hours: 30, [Self.fixLabel]),
        ]
        var comment = issues[2]
        comment.author = "choco"
        comment.badges = [CommentSource.myIssue.chip]
        comment.detail = "저도 같은 증상이에요. 언어 설정과 관계없이 나와요."
        return DashboardSnapshot(
            viewer: Viewer(login: Self.me, initials: "NA", avatarURL: ""), pullRequests: reviews,
            sections: [
                SectionResult(tab: .myPRs, items: [mine, draft]), SectionResult(tab: .openIssues, items: issues),
                SectionResult(tab: .assigned, items: [issues[0], issues[2]]), SectionResult(tab: .mentions, items: [issues[1]]),
                SectionResult(tab: .newComments, items: [comment]),
            ],
            fetchedAt: .now)
    }

    public func repoUniverse(org: String) async throws -> RepoUniverse {
        RepoUniverse(org: org, orgRepos: ["cat-android", "cat-api", "cat-ios", "design-system", "docs", "infra"].map { "\(org)/\($0)" },
                     login: Self.me, personalRepos: ["\(Self.me)/dotfiles", "\(Self.me)/til"])
    }

    public func discussion(_ target: DiscussionTarget) async throws -> Discussion {
        let comments = [("dubu", "최근 검색어를 5개로 정한 이유가 있나요?", 6.0), (Self.me, "작은 화면에서 키보드에 가리지 않는 최대 개수예요.", 5)]
        return Discussion(
            comments: comments.enumerated().map { index, comment in
                Discussion.Comment(author: comment.0, body: comment.1, createdAt: ago(comment.2), url: "\(target.url)#c\(index)")
            },
            reviews: target.isPullRequest
                ? [Discussion.Review(author: "dubu", verdict: .approved, body: "깔끔해요 👍", submittedAt: ago(2), url: "\(target.url)#r")] : [])
    }

    // MARK: 머지

    public func mergeState(prURL: String) async throws -> MergeState {
        MergeState(id: "sample", number: 131, title: "feat: 검색 결과에 최근 검색어 표시", mergeable: "MERGEABLE", mergeStateStatus: "CLEAN",
                   reviewDecision: "APPROVED", latestOpinionatedReviews: Nodes([ReviewStateNode(state: "APPROVED")]),
                   commits: Nodes([CommitEdge(commit: .init(statusCheckRollup: .init(state: "SUCCESS")))]))
    }

    public func merge(pullRequestID: String, method: MergeMethod, message: MergeMessage?) async throws { try await Task.sleep(for: .seconds(1)) }

    // MARK: 주간 보고 초안

    public func mergedPRs(_ period: DateRange) async throws -> [DraftItem] { [] }
    public func planItems() async throws -> [DraftItem] { [] }
    public func draft(_ kind: DraftKind, period: DateRange, items: [DraftItem], refresh: Bool) async -> WeeklyDraft {
        let lines = switch kind {
        case .result: ["• cat-ios", "- 검색 화면 최근 검색어 표시", "- 프로필 사진 자르기 화면 리뷰", "• cat-api", "- 알림 중복 발송 수정"]
        case .plan: ["• cat-ios", "- 오프라인 최근 목록 지원", "• cat-android", "- 알림 채널 이름 한국어 적용"]
        }
        return WeeklyDraft(lines: lines, isSummarized: true)
    }

    // MARK: 만들기

    private func ago(_ hours: Double) -> String { MeowTime.iso(.now.addingTimeInterval(-hours * 3600)) }

    private func pull(_ repo: String, _ number: Int, _ title: String, _ author: String, hours: Double, _ ci: CIStatus,
                      _ labels: [Chip], _ branch: String, isDraft: Bool = false) -> PullRequest {
        PullRequest(repoFullName: "\(Self.owner)/\(repo)", number: number, title: title, author: author, updatedAt: ago(hours), isDraft: isDraft,
                    ci: ci, labels: labels, url: "https://example.com/\(repo)/pull/\(number)", branches: PRBranches(head: branch, base: "develop"))
    }

    private func item(_ kind: ItemKind, _ repo: String, _ number: Int, _ title: String, _ author: String, hours: Double, _ labels: [Chip]) -> SectionItem {
        SectionItem(kind: kind, repoFullName: "\(Self.owner)/\(repo)", number: number, title: title, author: author, updatedAt: ago(hours),
                    labels: labels, url: "https://example.com/\(repo)/\(kind == .issue ? "issues" : "pull")/\(number)")
    }
}
#endif
