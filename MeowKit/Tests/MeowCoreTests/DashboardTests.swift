import Foundation
import Testing
@testable import MeowCore

@Suite struct NoticeTrackerTests {
    let now = MeowTime.parse("2026-12-23T00:00:00Z")!

    func section(_ tab: DashboardTab, _ items: SectionItem...) -> [SectionResult] { [SectionResult(tab: tab, items: items)] }

    func mentionComment(_ url: String = "t#c1") -> SectionItem {
        item(url, comment: CommentMeta(source: .thread, commenter: "lee", threadURL: "t", createdAt: "2026-12-23T00:00:00Z", mentionsMe: true))
    }

    @Test func 첫_조회는_알리지_않고_새_항목만_알린다() {
        var tracker = NoticeTracker()
        #expect(tracker.diff(section(.assigned, item("a"))).isEmpty)
        #expect(tracker.diff(section(.assigned, item("a"), item("b"))) == [.assigned(item("b"))])
        #expect(tracker.diff([SectionResult(tab: .assigned, items: [item("c")], error: "x")]).isEmpty)
        #expect(tracker.diff(section(.openIssues, item("z"))).isEmpty)
    }

    @Test func 새_댓글은_비웠다_다시_나와도_한_번만() {
        var tracker = NoticeTracker()
        _ = tracker.diff(section(.newComments))
        #expect(tracker.diff(section(.newComments, item("a"))).count == 1)
        _ = tracker.diff(section(.newComments))
        #expect(tracker.diff(section(.newComments, item("a"))).isEmpty)
    }

    @Test func 멘션한_댓글은_멘션으로_한_번만() {
        var tracker = NoticeTracker()
        _ = tracker.diff(section(.newComments) + section(.mentions), now: now)
        let notices = tracker.diff(section(.newComments, mentionComment()) + section(.mentions, item("t")), now: now)
        #expect(notices == [.mentioned(item("t"))])
        // 멘션 탭에 늦게 나타나는 경우: 댓글로 먼저 알리고 멘션 탭은 생략.
        var late = NoticeTracker()
        _ = late.diff(section(.newComments) + section(.mentions), now: now)
        guard case .mentioned(let mention) = late.diff(section(.newComments, mentionComment()), now: now).first else { return #expect(Bool(false)) }
        #expect(mention.url == "t" && mention.author == "lee")
        #expect(late.diff(section(.mentions, item("t")), now: now).isEmpty)
    }

    @Test func 실시간으로_알린_것은_조회에서_다시_알리지_않는다() {
        var tracker = NoticeTracker()
        _ = tracker.diff(section(.assigned, item("a")))
        #expect(tracker.accept(.assigned(item("a"))) == false)
        #expect(tracker.accept(.assigned(item("b"))) == true)
        #expect(tracker.accept(.assigned(item("b"))) == false)
        // 검색이 늦어 한 번 안 보였다가 나타나도 생략.
        #expect(tracker.diff(section(.assigned, item("a"))).isEmpty)
        #expect(tracker.diff(section(.assigned, item("a"), item("b"))).isEmpty)
    }

    @Test func 내_PR_상태_변화() {
        var tracker = NoticeTracker()
        _ = tracker.diff(section(.myPRs, item("a", state: nil), item("b", state: "REVIEW_REQUIRED")))
        let approved = item("a", state: "APPROVED")
        #expect(tracker.accept(.myPRReviewed(item("b", state: "CHANGES_REQUESTED"), approved: false)) == true)
        #expect(tracker.diff(section(.myPRs, approved, item("b", state: "CHANGES_REQUESTED"), item("new", state: "APPROVED")))
            == [.myPRReviewed(approved, approved: true)])
        #expect(tracker.accept(.myPRReviewed(approved, approved: true)) == false)
    }
}

@Suite struct NoticeMessageTests {
    @Test func 문구() {
        var comment = item("u", repo: "o/meow", comment: CommentMeta(source: .lineReply, commenter: "kim", threadURL: "t"))
        comment.body = "**확인**\n했어요"
        #expect(NoticeMessage.messages(for: [.newComment(comment)])
            == [NoticeMessage(title: "내 댓글에 새 답글 · meow", body: "#7 · 제목\n@kim: 확인 했어요", url: "u")])
    }

    @Test func 네_건부터는_묶는다() {
        let notices: [Notice] = [.mentioned(item()), .assigned(item()), .mentioned(item())]
        #expect(NoticeMessage.messages(for: notices).count == 3)
        #expect(NoticeMessage.messages(for: notices + [.reviewRequested(pull("p"))])
            == [NoticeMessage(title: "새 알림 4건", body: "멘션 2 · 할당 이슈 1 · 리뷰 요청 1", url: nil)])
    }
}

@Suite struct RealtimeTests {
    func notice(_ event: String, _ json: String) -> Notice? {
        RealtimeEvent.notice(event: event, payload: Data(json.utf8), login: "me")
    }

    func notify(_ kind: String, target: String = "ME", actor: String = "kim", state: String = "null") -> Notice? {
        notice("notify", #"{"id":"1","kind":"\#(kind)","target_login":"\#(target)","repo_full_name":"o/r","number":3,"title":"t","url":"https://github.com/o/r/pull/3#c1","actor":"\#(actor)","excerpt":"e","review_state":\#(state)}"#)
    }

    @Test func 종류별_해석() {
        guard case .newComment(let c) = notify("line_reply") else { return #expect(Bool(false)) }
        #expect(c.comment == CommentMeta(source: .lineReply, commenter: "kim", threadURL: "https://github.com/o/r/pull/3"))
        #expect(c.kind == .pullRequest)
        guard case .myPRReviewed(let p, true) = notify("pr_review", state: #""approved""#) else { return #expect(Bool(false)) }
        #expect(p.reviewState == "APPROVED")
        guard case .mentioned = notify("mentioned") else { return #expect(Bool(false)) }
        #expect(notify("pr_review", state: #""commented""#) == nil)
        #expect(notify("모르는 종류") == nil)
        #expect(notify("mentioned", target: "you") == nil)
        #expect(notify("mentioned", actor: "claude[bot]") == nil)
        #expect(notice("notify", "{}") == nil)
    }

    @Test func 리뷰_요청() {
        let json = #"{"id":"1","requested_reviewer":"me","pr_url":"u","pr_number":3,"pr_title":"t","repo_full_name":"o/r","is_draft":true,"labels":[{"name":"a","color":"ff0000"}]}"#
        guard case .reviewRequested(let pr) = notice("review_request", json) else { return #expect(Bool(false)) }
        #expect(pr.labels == [Chip("a", .rgb(1, 0, 0))] && pr.isDraft && pr.author == "unknown")
    }

    @Test func 웹훅_경고() {
        #expect(["ok", "created", "updated", "org"].map { RepoWebhook(repo: "o/\($0)", status: $0) }.warning == nil)
        #expect([RepoWebhook(repo: "o/a", status: "no_admin"), .init(repo: "o/b", status: "ok"), .init(repo: "o/c", status: "error")].warning
            == "a: 관리자 권한이 없어 웹훅을 등록하지 못했어요\nc: 웹훅을 확인하지 못했어요")
    }

    @Test func 즐겨찾기_목록을_보낸다() async throws {
        let client = SubscriptionClient(config: SupabaseConfig(url: "https://x.supabase.co/", key: "k"), device: "mac", githubToken: "t", transport: StubTransport { request in
            #expect(request.url?.absoluteString == "https://x.supabase.co/functions/v1/meow-subscriptions")
            #expect(request.value(forHTTPHeaderField: "apikey") == "k")
            let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            #expect(body["client"] as? String == "mac")
            #expect(body["repos"] as? [String] == ["a/1"])
            return HTTPResult(status: 200, data: Data(#"{"topic":"T","repos":[{"repo":"a/1","status":"ok"}]}"#.utf8))
        })
        #expect(try await client.sync(favorites: ["a/1"]).topic == "T")
    }
}

/// 정해 둔 결과를 차례로 돌려준다. 마지막 결과는 계속 쓴다.
private actor StubLoader: DashboardLoading {
    private var results: [Result<DashboardSnapshot, GitHubError>]
    private(set) var calls = 0
    init(_ results: Result<DashboardSnapshot, GitHubError>...) { self.results = results }

    func snapshot(org: String, lastSeen: @escaping @Sendable () async -> Date) async throws -> DashboardSnapshot {
        calls += 1
        return try (results.count > 1 ? results.removeFirst() : results[0]).get()
    }
    func repoUniverse(org: String) async throws -> RepoUniverse { throw MeowError("x") }
}

@MainActor @Suite struct DashboardModelTests {
    func snapshot(_ prs: PullRequest..., items: [SectionItem] = []) -> DashboardSnapshot {
        DashboardSnapshot(viewer: Viewer(login: "me", initials: "ME", avatarURL: ""), pullRequests: prs,
                          sections: [SectionResult(tab: .openIssues, items: items)], fetchedAt: .now)
    }

    func settings(favorites: [String]? = nil, checked: [String]? = nil) -> AppSettings {
        let settings = AppSettings(defaults: freshDefaults(), secrets: MemorySecrets(), legacy: nil)
        settings.favoriteRepos = favorites
        settings.checkedRepos = checked
        return settings
    }

    func sync(_ model: DashboardModel) async {
        model.refresh()
        await model.waitForFetch()
    }

    @Test func 첫_조회에서_작업_중_레포를_즐겨찾기한다() async {
        let settings = settings()
        let model = DashboardModel(loader: StubLoader(.success(snapshot(pull("p", repo: "a/1"), items: [item("i", repo: "b/2")]))), settings: settings)
        await sync(model)
        // 조직 전체를 훑는 이슈 탭의 레포는 넣지 않는다.
        #expect(settings.favoriteRepos == ["a/1"])
        #expect(settings.checkedRepos == ["a/1"])
        #expect(model.visiblePullRequests.count == 1)
        #expect(!model.isLoading)
    }

    @Test func 알림은_체크와_상관없이_즐겨찾기_기준() async {
        let model = DashboardModel(
            loader: StubLoader(.success(snapshot()), .success(snapshot(pull("fav", repo: "a/1"), pull("other", repo: "z/9")))),
            settings: settings(favorites: ["a/1"], checked: []))
        var received: [Notice] = []
        model.onNotices = { received += $0 }
        await sync(model)
        #expect(received.isEmpty)
        await sync(model)
        #expect(received.map(\.url) == ["fav"])
        // 체크하지 않았으니 목록에는 보이지 않는다.
        #expect(model.visiblePullRequests.isEmpty)
    }

    @Test func 실패해도_목록을_유지하고_자동_조회_실패는_조용하다() async {
        let model = DashboardModel(loader: StubLoader(.failure(.unauthorized(status: 401, detail: "d")), .success(snapshot(pull("p"))), .failure(.http(status: 500, detail: "e"))),
                                   settings: settings(favorites: ["o/r"]))
        await sync(model)
        #expect(model.failure == .auth("d"))
        await sync(model)
        #expect(model.failure == nil && model.snapshot != nil)
        model.syncQuietly()
        await model.waitForFetch()
        #expect(model.failure == nil)
        await sync(model)
        #expect(model.failure == .other("e") && model.visiblePullRequests.count == 1)
    }

    @Test func 실시간_알림은_모아서_한_번_알리고_다시_조회한다() async throws {
        let loader = StubLoader(.success(snapshot()))
        let model = DashboardModel(loader: loader, settings: settings(favorites: ["o/r"]), realtimeBatch: .milliseconds(30))
        var batches: [[Notice]] = []
        model.onNotices = { batches.append($0) }
        await sync(model)
        model.receive(.assigned(item("a")))
        model.receive(.assigned(item("a")))
        model.receive(.reviewRequested(pull("p")))
        model.receive(.assigned(item("x", repo: "z/9")))
        try await Task.sleep(for: .milliseconds(200))
        #expect(batches.map { $0.map(\.url) } == [["a", "p"]])
        #expect(await loader.calls == 2)
    }

    @Test func 모두_확인은_기준_시각을_옮긴다() async {
        let settings = settings()
        let model = DashboardModel(loader: StubLoader(.success(snapshot())), settings: settings)
        let now = MeowTime.parse("2026-12-28T00:00:00Z")!
        model.markCommentsSeen(now: now)
        #expect(settings.commentsBaseline() == now)
    }
}

@MainActor @Suite struct SettingsTests {
    func folder(_ files: [String: String]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "meow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for (name, text) in files { try text.write(to: url.appending(path: name), atomically: true, encoding: .utf8) }
        return url
    }

    @Test func 예전_설정을_한_번만_옮기고_파일은_남긴다() throws {
        let dir = try folder(["token": " ghp_x\n", "supabase_url": "https://s.co", "supabase_anon": "anon", "favorite_repos": "a/1\nb\n",
                              "sidebar_repos": "", "comments_last_seen": "2026-12-20T00:00:00.123456Z"])
        let defaults = freshDefaults(), secrets = MemorySecrets(), legacy = LegacyConfig(directories: [dir])
        let settings = AppSettings(defaults: defaults, secrets: secrets, legacy: legacy)
        #expect(settings.githubToken == "ghp_x")
        #expect(settings.supabase == SupabaseConfig(url: "https://s.co", key: "anon"))
        #expect(settings.favoriteRepos == ["a/1", "b"])
        #expect(settings.checkedRepos == [])
        #expect(settings.commentsLastSeen != nil)
        #expect(FileManager.default.fileExists(atPath: dir.appending(path: "token").path))

        // 연결을 해제한 뒤 다시 켜도 파일에서 되살아나지 않는다.
        try settings.clearGitHubToken()
        #expect(AppSettings(defaults: defaults, secrets: secrets, legacy: legacy).githubToken == nil)
    }

    @Test func 키체인에_이미_있는_값이_우선이고_실패하면_다음에_다시_옮긴다() throws {
        let legacy = LegacyConfig(directories: [try folder(["token": "old"])])
        #expect(AppSettings(defaults: freshDefaults(), secrets: MemorySecrets([.githubToken: "new"]), legacy: legacy).githubToken == "new")

        let defaults = freshDefaults(), secrets = MemorySecrets()
        secrets.failsToWrite = true
        #expect(AppSettings(defaults: defaults, secrets: secrets, legacy: legacy).githubToken == nil)
        secrets.failsToWrite = false
        #expect(AppSettings(defaults: defaults, secrets: secrets, legacy: legacy).githubToken == "old")
    }

    @Test func 서버_주소는_https_만() {
        let settings = AppSettings(defaults: freshDefaults(), secrets: MemorySecrets(), legacy: nil)
        #expect(throws: MeowError.self) { try settings.saveSupabase(SupabaseConfig(url: "http://x.co", key: "k")) }
        #expect(throws: Never.self) { try settings.saveSupabase(SupabaseConfig(url: " https://x.co ", key: "k")) }
        #expect(settings.supabase?.url == "https://x.co")
    }
}
