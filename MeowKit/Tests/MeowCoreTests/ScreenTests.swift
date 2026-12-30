import Foundation
import Testing
@testable import MeowCore

@Suite struct ListItemTests {
    @Test func 리뷰_대기_PR_의_칩_순서() {
        var pr = pull("p")
        pr.ci = .fail
        pr.isDraft = true
        pr.labels = [Chip("bug", .red)]
        let row = ListItem(pr)
        #expect(row.chips.map(\.text) == ["CI · 실패", "초안", "bug"])
        #expect(row.chips.map(\.hasDot) == [true, false, false])
        #expect(row.kindChip == nil && row.showsReviews && !row.canMerge)
    }

    @Test func 멘션_새_댓글만_종류_칩이_붙고_본문만_보인다() {
        #expect(ListItem(item(), tab: .mentions).kindChip == Chip("Issue", .teal))
        #expect(ListItem(item(), tab: .newComments).discussion == nil)
        #expect(ListItem(item(), tab: .assigned).kindChip == nil)
        #expect(ListItem(item(), tab: .assigned).discussion?.isPullRequest == false)
        #expect(ListItem(item(), tab: .myPRs).canMerge)
    }

    @Test func 빨간_점은_마지막으로_본_뒤_생긴_것만() {
        var unread = UnreadTracker()
        let mentions = HomeTab.section(.mentions)
        unread.update([.reviews: ["a"], mentions: ["m"]], selected: .reviews)
        #expect(!unread.hasUnread(mentions, visible: ["m"]))
        unread.update([.reviews: ["a", "b"], mentions: ["m", "n"]], selected: .reviews)
        #expect(!unread.hasUnread(.reviews, visible: ["a", "b"]))
        #expect(unread.hasUnread(mentions, visible: ["m", "n"]))
        // 체크하지 않은 레포의 새 항목은 점을 켜지 않는다.
        #expect(!unread.hasUnread(mentions, visible: ["m"]))
        unread.open(mentions)
        #expect(!unread.hasUnread(mentions, visible: ["m", "n"]))
    }
}

@Suite struct MarkdownBlockTests {
    func text(_ block: MarkdownBlock) -> String {
        switch block {
        case .heading(let level, let t): "h\(level):\(String(t.characters))"
        case .paragraph(let t): String(t.characters)
        case .image(let url, let alt): "img:\(alt):\(url)"
        case .code(let code): "code:\(code)"
        case .quote(let blocks): "quote[\(blocks.map(text).joined(separator: "|"))]"
        case .list(let items): "list[\(items.map { "\($0.marker):\($0.blocks.map(text).joined(separator: "|"))" }.joined(separator: ";"))]"
        case .table(let header, let rows): "table[\(([header] + rows).map { $0.map { String($0.characters) }.joined(separator: ",") }.joined(separator: ";"))]"
        case .divider: "hr"
        }
    }

    @Test(arguments: [
        ("## 변경 사항\n본문 **굵게**\n\n---", ["h2:변경 사항", "본문 굵게", "hr"]),
        ("- 하나\n- 둘\n  - 안쪽", ["list[bullet:하나;bullet:둘|list[bullet:안쪽]]"]),
        ("3. 셋\n4. 넷", ["list[number(3):셋;number(4):넷]"]),
        ("- [x] 완료\n- [ ] 남음", ["list[task(true):완료;task(false):남음]"]),
        ("> 인용\n>\n> 둘째", ["quote[인용|둘째]"]),
        ("```kotlin\nval a = 1\n\nval b = 2\n```", ["code:val a = 1\n\nval b = 2"]),
        ("| a | b |\n|---|---|\n| 1 |  |\n| 3 | 4 |", ["table[a,b;1,;3,4]"]),
        ("앞 <img alt=\"그림\" src=\"https://x.dev/a.png\"> 뒤", ["앞 ", "img:그림:https://x.dev/a.png", " 뒤"]),
        ("<!-- 안내 -->", []),
    ]) func 블록(raw: String, expected: [String]) {
        #expect(MarkdownBlock.parse(raw).map(text) == expected)
    }

    @Test func 적힌_주소는_링크가_된다() {
        func links(_ raw: String) -> [String] {
            MarkdownBlock.parse(raw).flatMap { block -> [String] in
                guard case .paragraph(let text) = block else { return [] }
                return text.runs.compactMap { $0.link?.absoluteString }
            }
        }
        #expect(links("참고 https://x.dev/a?b=1.") == ["https://x.dev/a?b=1"])
        #expect(links("[문서](https://x.dev)") == ["https://x.dev"])
        #expect(links("`https://x.dev`") == [])
    }
}

@MainActor @Suite struct StoreTests {
    @Test func 댓글은_갱신됐을_때만_다시_받고_실패해도_이전_내용을_둔다() async {
        actor Calls {
            var count = 0
            func next() -> Int { count += 1; return count }
        }
        let calls = Calls()
        let store = DiscussionStore { _ in
            if await calls.next() == 2 { throw MeowError("끊김") }
            return Discussion(comments: [TimelineComment](), reviews: [ReviewNode]())
        }
        func target(_ at: String) -> DiscussionTarget { DiscussionTarget(url: "u", repoFullName: "o/r", number: 1, isPullRequest: true, updatedAt: at) }
        store.ensureLoaded(target("1"))
        await store.wait("u")
        store.ensureLoaded(target("1"))
        await store.wait("u")
        #expect(await calls.count == 1)
        store.ensureLoaded(target("2"))
        await store.wait("u")
        #expect(store.entries["u"]?.error == "끊김" && store.entries["u"]?.data != nil)
        store.ensureLoaded(target("2"))
        await store.wait("u")
        #expect(store.entries["u"]?.error == nil)
    }
}

private actor StubMerge: MergeService {
    var states: [MergeState]
    var failure: String?
    private(set) var loads = 0
    private(set) var merged: [MergeMethod] = []
    private(set) var message: MergeMessage?

    init(_ states: MergeState..., failure: String? = nil) {
        self.states = states
        self.failure = failure
    }

    func mergeState(prURL: String) async throws -> MergeState {
        loads += 1
        return states.count > 1 ? states.removeFirst() : states[0]
    }
    func merge(pullRequestID: String, method: MergeMethod, message: MergeMessage?) async throws {
        if let failure { throw MeowError(failure) }
        merged.append(method)
        self.message = message
    }
}

@MainActor @Suite struct MergeControllerTests {
    func state(_ mergeable: String = "MERGEABLE") -> MergeState {
        MergeState(id: "1", number: 1, title: "t", mergeable: mergeable, mergeStateStatus: mergeable == "UNKNOWN" ? "UNKNOWN" : "CLEAN")
    }

    private func make(_ service: StubMerge, onMerged: @escaping @MainActor () -> Void = {}) -> MergeController {
        MergeController(service: service, retryDelay: .milliseconds(1), mergedHold: .milliseconds(1), onMerged: onMerged)
    }

    @Test func 계산_중이면_다시_묻고_다섯_번에서_멈춘다() async {
        let service = StubMerge(state("UNKNOWN"), state("UNKNOWN"), state())
        let controller = make(service)
        #expect(controller.bar("u").buttonLabel == "PR 머지")
        controller.ensureLoaded("u")
        await controller.wait("u")
        #expect(controller.bar("u").isEnabled)
        let stuck = StubMerge(state("UNKNOWN"))
        let other = make(stuck)
        other.ensureLoaded("u")
        await other.wait("u")
        #expect(await stuck.loads == 6)
    }

    @Test func 머지하면_버튼을_숨기고_알린다() async {
        var done = 0
        let service = StubMerge(state())
        let controller = make(service) { done += 1 }
        controller.ensureLoaded("u")
        await controller.wait("u")
        controller.merge("u", method: .squash, message: MergeMessage(title: "제목", body: ""))
        #expect(controller.bar("u").isMerging)
        controller.merge("u", method: .squash, message: nil)
        await controller.wait("u")
        #expect(await service.merged == [.squash])
        #expect(await service.message?.title == "제목")
        #expect(controller.bar("u").isMerged && done == 1)
    }

    @Test func 실패_문구는_다음_회차에_지운다() async {
        let controller = make(StubMerge(state(), failure: "거절"))
        controller.ensureLoaded("u")
        await controller.wait("u")
        controller.merge("u", method: .rebase, message: nil)
        await controller.wait("u")
        #expect(controller.bar("u").subtitle == "거절" && controller.bar("u").isEnabled)
        controller.dashboardRefreshed()
        controller.ensureLoaded("u")
        await controller.wait("u")
        #expect(controller.bar("u").title == "머지할 수 있어요")
    }

    @Test func 고른_방식을_기억한다() async {
        let controller = make(StubMerge(state()))
        controller.ensureLoaded("u")
        await controller.wait("u")
        #expect(controller.bar("u").buttonLabel == "Merge 커밋 머지")
        controller.choose(.rebase, for: "u")
        #expect(controller.bar("u").buttonLabel == "Rebase 머지")
    }
}

@Suite struct PhoenixTests {
    @Test func 메시지_해석() {
        func read(_ text: String) -> PhoenixMessage { PhoenixMessage(text, topic: "T") }
        #expect(read(#"{"topic":"realtime:T","event":"phx_reply","ref":"1","payload":{"status":"ok","response":{}}}"#) == .joined)
        #expect(read(#"{"topic":"realtime:T","event":"phx_reply","ref":"1","payload":{"status":"error"}}"#) == .closed)
        #expect(read(#"{"topic":"phoenix","event":"phx_reply","ref":"2","payload":{"status":"ok"}}"#) == .other)
        #expect(read(#"{"topic":"realtime:T","event":"phx_close","payload":{}}"#) == .closed)
        #expect(read(#"{"topic":"realtime:T","event":"broadcast","payload":{"type":"broadcast","event":"notify","payload":{"a":1}}}"#)
            == .broadcast(event: "notify", payload: Data(#"{"a":1}"#.utf8)))
        #expect(read("x") == .other)
    }

    @Test func 연결_주소() {
        #expect(RealtimeListener.endpoint(SupabaseConfig(url: "https://x.supabase.co/", key: "k"))?.absoluteString
            == "wss://x.supabase.co/realtime/v1/websocket?apikey=k&vsn=1.0.0")
        #expect(RealtimeListener.endpoint(SupabaseConfig(url: "http://x", key: "k")) == nil)
    }
}

private actor StubSync: SubscriptionSyncing {
    private(set) var sent: [[String]] = []
    var failures: Int
    init(failures: Int = 0) { self.failures = failures }
    func sync(favorites: [String]) async throws -> MeowSubscription {
        sent.append(favorites)
        if failures > 0 { failures -= 1; throw MeowError("x") }
        return MeowSubscription(topic: "T", repos: [RepoWebhook(repo: "o/a", status: "error")])
    }
}

private struct StubListener: RealtimeListening {
    func signals(topic: String, login: String) -> AsyncStream<RealtimeSignal> {
        AsyncStream { $0.yield(.reconnected) }
    }
}

@MainActor @Suite struct RealtimeControllerTests {
    @Test func 마지막_즐겨찾기만_보내고_실패하면_다시_보낸다() async throws {
        let sync = StubSync(failures: 1)
        let controller = RealtimeController(client: sync, listener: StubListener(), settle: .milliseconds(20), firstRetry: .milliseconds(20))
        var signals = 0
        controller.onSignal = { _ in signals += 1 }
        controller.update(favorites: ["b"], login: "me")
        controller.update(favorites: ["b", "a"], login: "me")
        controller.update(favorites: ["a", "b"], login: "me")
        try await Task.sleep(for: .milliseconds(300))
        #expect(await sync.sent == [["a", "b"], ["a", "b"]])
        #expect(controller.warning == "a: 웹훅을 확인하지 못했어요")
        #expect(signals == 1)
    }
}

@Suite struct ImageLoaderTests {
    @Test func 첨부_이미지는_첫_요청에만_토큰을_붙인다() async {
        let loader = ImageLoader(token: "t", transport: StubTransport { request in
            let auth = request.value(forHTTPHeaderField: "Authorization")
            if request.url?.host() == "github.com" {
                #expect(auth == "Bearer t")
                return HTTPResult(status: 302, data: Data(), headers: ["Location": "https://s3.dev/a"])
            }
            #expect(auth == nil)
            return HTTPResult(status: 200, data: Data("ok".utf8))
        })
        #expect(await loader.data("https://github.com/user-attachments/assets/a") == Data("ok".utf8))
        #expect(await loader.data("https://x.dev/a.png") == Data("ok".utf8))
    }
}

@Suite struct PageColumnTests {
    /// (사이드바를 뺀 자리, 본문 폭). 디자인 N-01 의 표와 같다.
    @Test(arguments: [(758.0, 710.0), (958, 900), (1198, 958), (1270, 1016), (1486, 1189), (1678, 1342), (2318, 1360)])
    func widthFollowsWindow(available: Double, expected: Double) {
        #expect(Double(PageColumn.width(in: CGFloat(available))) == expected)
    }

    @Test func keepsMarginsAndNeverOverflows() {
        #expect(PageColumn.inset(in: 758) == 24)
        #expect(PageColumn.inset(in: 2318) == 479)
        #expect(PageColumn.inset(in: 30) == 15)
        for available in stride(from: 0.0, through: 4000, by: 7) {
            let width = PageColumn.width(in: available)
            #expect(width >= 0 && width <= available)
            if available >= 48 { #expect(PageColumn.inset(in: available) >= 24 - 0.5) }
        }
    }
}
