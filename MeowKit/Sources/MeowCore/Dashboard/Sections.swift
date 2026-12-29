import Foundation

/// 리뷰 대기 PR 옆에 붙는 탭. 선언 순서가 곧 탭 순서다.
public enum DashboardTab: String, CaseIterable, Sendable, Identifiable {
    case myPRs, openIssues, assigned, mentions, newComments

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .myPRs: "내 PR 현황"
        case .openIssues: "이슈"
        case .assigned: "할당 이슈"
        case .mentions: "멘션"
        case .newComments: "새 댓글"
        }
    }

    /// 상세에서 댓글 · 리뷰 탭을 보여 줄지.
    public var showsDiscussion: Bool {
        switch self {
        case .myPRs, .openIssues, .assigned: true
        case .mentions, .newComments: false
        }
    }

    /// 첫 실행 즐겨찾기를 채울 때 '작업 중' 레포로 칠지. 조직 전체를 훑는 이슈 탭은 뺀다.
    var seedsFavorites: Bool { self != .openIssues }
}

/// 탭 하나의 조회 결과. 한 탭이 실패해도 나머지는 그대로 보인다.
public struct SectionResult: Equatable, Sendable {
    public var tab: DashboardTab
    public var items: [SectionItem] = []
    public var error: String?
}

extension [SectionResult] {
    /// 이번에 실패한 탭은 직전 목록을 유지하고 오류만 붙인다.
    func keepingPrevious(_ previous: [SectionResult]) -> [SectionResult] {
        map { result in
            guard result.error != nil, var prior = previous.first(where: { $0.tab == result.tab && !$0.items.isEmpty }) else { return result }
            prior.error = result.error
            return prior
        }
    }
}

extension GitHubClient {
    func section(_ tab: DashboardTab, org: String, lastSeen: @Sendable () async -> Date) async throws -> [SectionItem] {
        let scope = dashboardScope(org)
        switch tab {
        case .myPRs:
            let nodes: Nodes<MyPRNode> = try await search(
                "\(scope) author:@me is:pr is:open", pullRequestFields: MyPRNode.fields)
            return MyPRNode.items(nodes.items)
        case .openIssues:
            // 레포 필터가 조회 뒤에 걸리므로 검색 한도까지 넉넉히 받는다.
            return openIssueItems(try await search("\(scope) is:issue is:open sort:updated-desc", first: 100).items)
        case .assigned:
            return newestFirst(try await search("\(scope) assignee:@me is:issue is:open").items)
        case .mentions:
            return newestFirst(try await search("\(scope) mentions:@me is:open").items)
        case .newComments:
            let sinceDate = String(MeowTime.iso(await lastSeen()).prefix(10))
            let threads = try await commentThreads(org: org, sinceDate: sinceDate)
            // 조회하는 동안 '모두 확인' 을 눌렀을 수 있으니 기준 시각은 응답 뒤에 다시 읽는다.
            return newCommentItems(threads, since: await lastSeen())
        }
    }
}

private func newestFirst(_ nodes: [ThreadNode]) -> [SectionItem] {
    nodes.map { $0.sectionItem() }.sorted { $0.updatedAt > $1.updatedAt }
}

/// 검색 결과에 PR 이 섞여 와도 이슈만 남긴다.
func openIssueItems(_ nodes: [ThreadNode]) -> [SectionItem] {
    newestFirst(nodes.filter { $0.__typename == "Issue" })
}

func newCommentItems(_ threads: CommentThreads, since: Date) -> [SectionItem] {
    (threads.own.items + threads.joined.items)
        .uniqued(by: \.item.url)
        .flatMap { thread in
            thread.newComments(for: threads.viewer.login, since: since).map { picked in
                let commenter = picked.comment.author?.login ?? "ghost"
                var item = thread.item.sectionItem(
                    badges: [picked.source.chip],
                    detail: "@\(commenter) 님의 \(picked.source == .prReview ? "리뷰 의견" : "댓글")")
                item.author = commenter
                item.avatarURL = picked.comment.author?.avatarUrl
                item.updatedAt = MeowTime.iso(picked.date)
                item.body = picked.comment.body
                item.url = picked.comment.url
                item.comment = CommentMeta(source: picked.source, commenter: commenter, threadURL: thread.item.url,
                                           createdAt: item.updatedAt, mentionsMe: picked.mentionsMe)
                return item
            }
        }
        .uniqued(by: \.url)
        .sorted { $0.updatedAt > $1.updatedAt }
        .prefix(30).map { $0 }
}

/// 내 PR + 미해결 스레드 · 댓글 수.
struct MyPRNode: Decodable, Sendable {
    static let fields = Fields.pullRequest + """
     isDraft reviewDecision \(Fields.ci)
     reviewThreads(first: 50) { nodes { isResolved } }
     comments { totalCount }
     latestOpinionatedReviews(first: 20) { nodes { state } }
    """

    var node: ThreadNode
    var unresolved: Int
    var commentCount: Int

    private enum Keys: String, CodingKey { case reviewThreads, comments }

    init(node: ThreadNode, unresolved: Int = 0, commentCount: Int = 0) {
        self.node = node
        self.unresolved = unresolved
        self.commentCount = commentCount
    }

    init(from decoder: any Decoder) throws {
        node = try ThreadNode(from: decoder)
        let c = try decoder.container(keyedBy: Keys.self)
        unresolved = try c.decodeIfPresent(Nodes<ReviewThreadNode>.self, forKey: .reviewThreads)?.items.count { !$0.isResolved } ?? 0
        commentCount = try c.decodeIfPresent(TotalCount.self, forKey: .comments)?.totalCount ?? 0
    }

    /// 변경 요청 → 미해결 스레드 있음 → 나머지, 그 안에서 최근 갱신순.
    static func items(_ nodes: [MyPRNode]) -> [SectionItem] {
        nodes.sorted { ($0.priority, $1.node.updatedAt) < ($1.priority, $0.node.updatedAt) }.map { pr in
            var item = pr.node.sectionItem(badges: pr.badges, detail: "미해결 스레드 \(pr.unresolved) · 댓글 \(pr.commentCount)")
            item.reviewState = pr.node.reviewDecision
            return item
        }
    }

    private var priority: Int {
        node.reviewDecision == "CHANGES_REQUESTED" ? 0 : unresolved > 0 ? 1 : 2
    }

    private var badges: [Chip] {
        var chips: [Chip] = []
        switch node.reviewDecision {
        case "CHANGES_REQUESTED": chips.append(Chip("변경 요청", .red))
        case "APPROVED": chips.append(Chip(node.approvalCount > 0 ? "승인 \(node.approvalCount)" : "승인", .green))
        case "REVIEW_REQUIRED": chips.append(Chip("리뷰 대기", .gray))
        default: break
        }
        if let ci = node.ci.chip { chips.append(ci) }
        if node.isDraft == true { chips.append(Chip("초안", .gray)) }
        return chips
    }
}
