import Foundation
import Testing
@testable import MeowCore

@Suite struct ClientTests {
    struct Echo: Decodable { var value: Int? }

    func run(_ status: Int, _ body: String, _ headers: [String: String] = [:]) async throws -> Echo {
        let client = GitHubClient(token: "t", transport: StubTransport { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer t")
            return HTTPResult(status: status, data: Data(body.utf8), headers: headers)
        })
        return try await client.query("q")
    }

    func failure(_ status: Int, _ body: String, _ headers: [String: String] = [:]) async -> GitHubError? {
        do { _ = try await run(status, body, headers) } catch { return error as? GitHubError }
        return nil
    }

    @Test func 정상_응답() async throws {
        #expect(try await run(200, #"{"data":{"value":3}}"#).value == 3)
    }

    @Test func 권한_오류와_한도_초과를_구분한다() async {
        guard case .unauthorized = await failure(401, "x") else { return #expect(Bool(false)) }
        guard case .unauthorized = await failure(403, "no") else { return #expect(Bool(false)) }
        guard case .rateLimited(0, 5000, let reset, _) = await failure(403, "x", ["X-RateLimit-Remaining": "0", "X-RateLimit-Limit": "5000", "X-RateLimit-Reset": "100"])
        else { return #expect(Bool(false)) }
        #expect(reset == Date(timeIntervalSince1970: 100))
        guard case .rateLimited = await failure(403, "secondary Rate Limit") else { return #expect(Bool(false)) }
        guard case .http(502, _) = await failure(502, "x") else { return #expect(Bool(false)) }
    }

    @Test func 본문에_담긴_오류() async {
        guard case .rateLimited = await failure(200, #"{"errors":[{"type":"RATE_LIMITED","message":"m"}]}"#) else { return #expect(Bool(false)) }
        guard case .unauthorized = await failure(200, #"{"errors":[{"type":"INSUFFICIENT_SCOPES","message":"m"}]}"#) else { return #expect(Bool(false)) }
        #expect(await failure(200, #"{"data":{"value":"모양이 다름"},"errors":[{"message":"막혔어요"}]}"#) == .graphQL(message: "막혔어요"))
    }

    @Test func 토큰은_github_첨부_주소에만_붙인다() {
        #expect(GitHubAttachment.needsToken("https://github.com/user-attachments/assets/8a27"))
        #expect(GitHubAttachment.needsToken("https://github.com/Team-AIVN/meow/assets/1/8a"))
        for url in ["https://github.com/Team-AIVN/meow/pull/3", "https://github.com/user-attachments", "https://evil.com/user-attachments/assets/abc",
                    "https://github.com.evil.com/user-attachments/assets/abc", "https://github.com@evil.com/user-attachments/assets/abc",
                    "http://github.com/user-attachments/assets/abc", "https://user-images.githubusercontent.com/1/a.png", "not a url", ""] {
            #expect(!GitHubAttachment.needsToken(url), "\(url)")
        }
    }

    @Test func 리디렉션_주소() {
        let base = "https://github.com/user-attachments/assets/abc"
        #expect(GitHubAttachment.redirect(from: base, location: "https://s3.dev/a?b=c&d=1")?.absoluteString == "https://s3.dev/a?b=c&d=1")
        #expect(GitHubAttachment.redirect(from: base, location: "/login")?.absoluteString == "https://github.com/login")
        #expect(GitHubAttachment.redirect(from: base, location: " ") == nil)
        #expect(GitHubAttachment.redirect(from: base, location: nil) == nil)
    }
}

@Suite struct NewCommentTests {
    let since = MeowTime.parse("2026-12-20T00:00:00Z")!

    func line(_ login: String, _ day: Int, published: Int? = nil, type: String = "User", body: String = "b") -> ThreadComment {
        ThreadComment(author: Actor(login: login, __typename: type), body: body, createdAt: "2026-12-\(day)T00:00:00Z",
                      submittedAt: "2026-12-\(published ?? day)T00:00:00Z", url: "\(login)-\(day)")
    }

    func picked(_ thread: CommentThread) -> [String] {
        thread.newComments(for: "me", since: since).map { "\($0.source) \($0.comment.url)" }
    }

    @Test func 내_줄_댓글_뒤의_답글만() {
        #expect(picked(CommentThread(item: thread(), lineThreads: [[line("me", 21), line("a", 22)]])) == ["lineReply a-22"])
        #expect(picked(CommentThread(item: thread(), lineThreads: [[line("me", 21), line("a", 22), line("me", 23)], [line("b", 22)]])) == [])
        // 먼저 쓰기 시작했지만 리뷰 제출로 나중에 공개된 답글.
        #expect(picked(CommentThread(item: thread(), lineThreads: [[line("me", 22), line("a", 21, published: 23)]])) == ["lineReply a-21"])
    }

    @Test func 내_PR_은_줄_댓글_전부_claude_와_지난_것은_뺀다() {
        let mine = CommentThread(item: thread(author: "Me"), lineThreads: [[line("b", 19), line("claude", 21, type: "Bot"), line("b", 22), line("me", 23)]])
        #expect(picked(mine) == ["lineComment b-22"])
    }

    @Test func 내_PR_의_댓글과_본문_있는_리뷰() {
        let mine = CommentThread(item: thread(author: "me"), comments: [line("a", 21), line("me", 22)], reviews: [line("b", 22), line("c", 23, body: " ")])
        #expect(picked(mine) == ["myPR a-21", "prReview b-22"])
        #expect(picked(CommentThread(item: thread("Issue", author: "me"), comments: [line("a", 21)])) == ["myIssue a-21"])
    }

    @Test func 참여한_스레드는_내_마지막_참여_이후만() {
        #expect(picked(CommentThread(item: thread(), comments: [line("a", 21), line("a", 23)], reviews: [line("me", 22)])) == ["thread a-23"])
        #expect(picked(CommentThread(item: thread(), comments: [line("a", 21)])) == ["thread a-21"])
    }

    @Test func 항목에는_댓글_쓴_사람이_보인다() {
        let threads = CommentThreads(viewer: Actor(login: "me"), own: Nodes([CommentThread(item: thread(author: "me"), comments: [line("kim", 21, body: "@me 확인")])]), joined: Nodes())
        let items = newCommentItems(threads, since: since)
        #expect(items.count == 1)
        #expect(items[0].author == "kim")
        #expect(items[0].url == "kim-21")
        #expect(items[0].comment?.mentionsMe == true)
        #expect(items[0].comment?.threadURL == "https://github.com/o/r/pull/1")
        #expect(items[0].badges == [Chip("내 PR", .blue)])
    }

    @Test(arguments: [("@me 봐 주세요", true), ("(@ME)", true), ("@me-too", false), ("a@me.com", false), ("@me/team", false),
                      ("`@me`", false), ("```\n@me\n```", false), ("> @me", false), ("인용\r\n> @me\r\n끝", false), ("줄\n@me", true)])
    func 멘션(body: String, expected: Bool) {
        #expect(mentions(body, login: "me") == expected)
    }

    @Test func claude_봇() {
        #expect(isClaudeBot(login: "claude"))
        #expect(isClaudeBot(login: "Claude[bot]"))
        #expect(isClaudeBot(login: "claude-code", typename: "Bot"))
        #expect(!isClaudeBot(login: "claude-kim", typename: "User"))
        #expect(!isClaudeBot(login: "dependabot[bot]", typename: "Bot"))
        #expect(!isClaudeBot(login: nil))
    }
}

@Suite struct DiscussionTests {
    func code(_ login: String, _ at: String, line: Int? = 12) -> CodeComment {
        CodeComment(author: Actor(login: login), body: "code", createdAt: at, path: "src/A.kt", line: line, originalLine: 7,
                    diffHunk: "@@ -1,4 +1,5 @@\n a\n-b\n+c\n d", url: "rc-\(login)")
    }

    func review(_ login: String, _ state: String, _ at: String?, body: String = "", comments: [CodeComment] = []) -> ReviewNode {
        ReviewNode(author: Actor(login: login), state: state, body: body, submittedAt: at, url: "r-\(login)", comments: Nodes(comments))
    }

    @Test func 타임라인과_코드_댓글을_오래된_순으로_섞는다() {
        let d = Discussion(
            comments: [TimelineComment(author: Actor(login: "b"), createdAt: "2026-10-02T00:00:00Z"), TimelineComment(createdAt: "2026-10-01T00:00:00Z")],
            reviews: [review("r", "COMMENTED", "2026-10-03T00:00:00Z", comments: [code("r", "2026-10-01T12:00:00Z", line: nil)])])
        #expect(d.comments.map(\.author) == ["ghost", "r", "b"])
        #expect(d.comments[1].code == Discussion.Code(path: "src/A.kt", line: 7, snippet: ["-b", "+c", " d"]))
        #expect(d.comments[0].code == nil)
        #expect(d.reviews.isEmpty)
    }

    @Test func 의견은_본문이_있을_때만_작성_중인_리뷰는_숨긴다() {
        let d = Discussion(comments: [], reviews: [
            review("c", "COMMENTED", "2026-10-03T00:00:00Z", body: "ok"), review("e", "COMMENTED", "2026-10-01T00:00:00Z", body: "  "),
            review("a", "APPROVED", "2026-10-02T00:00:00Z"), review("ch", "CHANGES_REQUESTED", "2026-10-01T06:00:00Z"),
            review("d", "DISMISSED", "2026-10-01T07:00:00Z", body: "old"),
            review("p", "PENDING", nil, body: "draft", comments: [code("p", "2026-10-01T00:00:00Z")]),
        ])
        #expect(d.reviews.map(\.author) == ["ch", "a", "c"])
        #expect(d.reviews.map(\.verdict) == [.changesRequested, .approved, .commented])
        #expect(d.comments.isEmpty)
    }

    @Test func diff_끝줄() {
        #expect(Discussion.diffTail(nil) == [])
        #expect(Discussion.diffTail("@@ -0,0 +1 @@\n+x\n") == ["+x"])
        #expect(Discussion.diffTail("@@ h @@\n1\n2\n3\n4") == ["2", "3", "4"])
    }
}

@Suite struct SectionTests {
    @Test func 이슈_탭은_이슈만_최근_갱신순() {
        let items = openIssueItems([
            thread("Issue", number: 1, updatedAt: "2026-10-01T00:00:00Z"), thread(number: 2, updatedAt: "2026-10-03T00:00:00Z"),
            thread("Issue", number: 3, repo: "hyunjine/side", updatedAt: "2026-10-02T00:00:00Z"),
        ])
        #expect(items.map(\.number) == [3, 1])
        #expect(items[0].repo == "side")
        #expect(items[0].labels.map(\.text) == ["bug"])
    }

    @Test func 내_PR_은_변경_요청_미해결_나머지_순() {
        func pr(_ n: Int, _ decision: String?, unresolved: Int = 0, at: String = "2026-10-01T00:00:00Z") -> MyPRNode {
            var node = thread(number: n, updatedAt: at)
            node.reviewDecision = decision
            node.isDraft = n == 1
            return MyPRNode(node: node, unresolved: unresolved, commentCount: 2)
        }
        let items = MyPRNode.items([pr(1, nil), pr(2, "APPROVED", at: "2026-10-05T00:00:00Z"), pr(3, nil, unresolved: 1), pr(4, "CHANGES_REQUESTED")])
        #expect(items.map(\.number) == [4, 3, 2, 1])
        #expect(items[1].detail == "미해결 스레드 1 · 댓글 2")
        #expect(items[2].badges == [Chip("승인", .green)])
        #expect(items[3].badges == [Chip("초안", .gray)])
    }

    @Test func 응답_해석은_빠진_값과_null_을_견딘다() throws {
        let json = #"""
        {"search":{"issueCount":2,"nodes":[null,{"__typename":"PullRequest","number":5,"title":"t","body":"","url":"u","updatedAt":"x","author":null,
        "repository":{"nameWithOwner":"o/r"},"labels":{"nodes":[]},"isDraft":true,"reviewDecision":"APPROVED",
        "commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"SUCCESS"}}}]},"reviewThreads":{"nodes":[{"isResolved":false},{"isResolved":true}]},
        "comments":{"totalCount":4},"latestOpinionatedReviews":{"nodes":[{"state":"APPROVED"}]}}]}}
        """#
        let items = MyPRNode.items(try JSONDecoder().decode(SearchData<MyPRNode>.self, from: Data(json.utf8)).search.items)
        #expect(items.count == 1)
        #expect(items[0].author == "unknown")
        #expect(items[0].badges.map(\.text) == ["승인 1", "CI · 통과", "초안"])
        #expect(items[0].detail == "미해결 스레드 1 · 댓글 4")
    }

    @Test func 실패한_탭은_연달아_실패해도_직전_목록을_유지한다() {
        let good = [SectionResult(tab: .mentions, items: [item()])]
        let once = [SectionResult(tab: .mentions, error: "a")].keepingPrevious(good)
        let twice = [SectionResult(tab: .mentions, error: "b")].keepingPrevious(once)
        #expect(twice == [SectionResult(tab: .mentions, items: [item()], error: "b")])
    }
}
