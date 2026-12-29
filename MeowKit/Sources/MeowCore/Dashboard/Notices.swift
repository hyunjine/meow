import Foundation

/// 알림 한 건의 원인.
public enum Notice: Equatable, Sendable {
    case reviewRequested(PullRequest)
    case mentioned(SectionItem)
    case newComment(SectionItem)
    case assigned(SectionItem)
    /// 내 PR 의 리뷰 상태가 승인 또는 변경 요청으로 바뀜.
    case myPRReviewed(SectionItem, approved: Bool)

    private var item: SectionItem? {
        switch self {
        case .reviewRequested: nil
        case .mentioned(let item), .newComment(let item), .assigned(let item), .myPRReviewed(let item, _): item
        }
    }

    public var repoFullName: String {
        if case .reviewRequested(let pr) = self { return pr.repoFullName }
        return item?.repoFullName ?? ""
    }

    /// 알림을 누르면 열 주소.
    public var url: String {
        if case .reviewRequested(let pr) = self { return pr.url }
        return item?.url ?? ""
    }
}

/// 보조 탭 결과를 직전 조회와 비교해 알림거리를 뽑는다. 탭마다 첫 정상 결과는 기준값(알림 없음)이고, 실패한 탭은 비교하지 않는다.
/// 나를 멘션한 새 댓글은 새 댓글 대신 멘션으로 한 번만 알린다.
struct NoticeTracker {
    /// 멘션 알림 시각과 댓글 작성 시각을 비교할 때 허용하는 시계 차이.
    private static let mentionSlack: TimeInterval = 120
    /// 멘션 알림을 기억하는 기간. 검색에 늦게 나타나는 댓글까지 덮는다.
    private static let mentionMemory: TimeInterval = 86_400

    /// 새 댓글 탭은 '모두 확인' 으로 비워졌다 다시 나타날 수 있어 한 번이라도 본 url 을 쌓아 둔다.
    private var seen: [DashboardTab: Set<String>] = [:]
    private var reviewStates: [String: String?]?
    /// 실시간으로 먼저 알린 url. 조회에 나타나면 알림을 생략하고 지운다. 검색이 늦어 몇 번 안 보일 수 있어 `seen` 과 따로 둔다.
    private var realtimeURLs: [DashboardTab: Set<String>] = [:]
    private var realtimeReviewStates: [String: String] = [:]
    /// 스레드 url → 마지막 멘션 알림 시각.
    private var mentionedAt: [String: Date] = [:]

    mutating func diff(_ sections: [SectionResult], now: Date = .now) -> [Notice] {
        mentionedAt = mentionedAt.filter { $0.value >= now.addingTimeInterval(-Self.mentionMemory) }
        var notices: [Notice] = []
        // 멘션 탭이 새 댓글 탭보다 앞이라(선언 순서), 같은 조회의 새 댓글이 같은 멘션을 다시 알리지 않는다.
        for tab in DashboardTab.allCases {
            guard let result = sections.first(where: { $0.tab == tab }), result.error == nil else { continue }
            switch tab {
            case .openIssues: continue
            case .myPRs:
                notices += diffMyPRs(result.items)
                continue
            case .assigned, .mentions, .newComments: break
            }
            let current = Set(result.items.map(\.url))
            let previous = seen[tab]
            seen[tab] = tab == .newComments ? current.union(previous ?? []) : current
            if let previous {
                let announced = realtimeURLs[tab] ?? []
                for item in result.items where !previous.contains(item.url) && !announced.contains(item.url) {
                    switch tab {
                    case .mentions:
                        mentionedAt[item.url] = now
                        notices.append(.mentioned(item))
                    case .newComments:
                        if let notice = commentNotice(item, now: now) { notices.append(notice) }
                    default:
                        notices.append(.assigned(item))
                    }
                }
            }
            realtimeURLs[tab]?.subtract(current)
        }
        return notices
    }

    private mutating func commentNotice(_ item: SectionItem, now: Date) -> Notice? {
        guard let meta = item.comment, meta.mentionsMe else { return .newComment(item) }
        let created = meta.createdAt.flatMap(MeowTime.parse) ?? now
        if let at = mentionedAt[meta.threadURL], at >= created.addingTimeInterval(-Self.mentionSlack) { return nil }
        mentionedAt[meta.threadURL] = now
        realtimeURLs[.mentions, default: []].insert(meta.threadURL)
        // 멘션 알림은 스레드 url · 멘션한 사람 기준 (실시간 멘션과 같은 모양).
        var mention = item
        mention.url = meta.threadURL
        mention.author = meta.commenter
        mention.comment = nil
        return .mentioned(mention)
    }

    /// 실시간으로 온 알림을 알릴지. 이미 조회했거나 알린 것이면 false, true 면 기록해 이후 `diff` 가 다시 알리지 않는다.
    mutating func accept(_ notice: Notice, now: Date = .now) -> Bool {
        let tab: DashboardTab
        switch notice {
        case .reviewRequested: return true
        case .mentioned: tab = .mentions
        case .newComment: tab = .newComments
        case .assigned: tab = .assigned
        case .myPRReviewed(let item, _):
            guard let state = item.reviewState else { return true }
            if let known = reviewStates?[item.url], known == state { return false }
            if realtimeReviewStates[item.url] == state { return false }
            realtimeReviewStates[item.url] = state
            return true
        }
        if seen[tab]?.contains(notice.url) == true { return false }
        guard realtimeURLs[tab, default: []].insert(notice.url).inserted else { return false }
        if tab == .mentions { mentionedAt[notice.url] = now }
        return true
    }

    /// 처음 나타난 PR 은 알리지 않고, 있던 PR 이 승인 · 변경 요청으로 바뀐 경우만 알린다.
    private mutating func diffMyPRs(_ items: [SectionItem]) -> [Notice] {
        let previous = reviewStates
        reviewStates = Dictionary(items.map { ($0.url, $0.reviewState) }, uniquingKeysWith: { $1 })
        var notices: [Notice] = []
        for item in items {
            let announced = realtimeReviewStates[item.url]
            if announced == item.reviewState { realtimeReviewStates[item.url] = nil }
            guard let previous, let before = previous[item.url], let state = item.reviewState,
                  state != before, state != announced else { continue }
            if state == "APPROVED" { notices.append(.myPRReviewed(item, approved: true)) }
            if state == "CHANGES_REQUESTED" { notices.append(.myPRReviewed(item, approved: false)) }
        }
        return notices
    }
}

/// 시스템 알림 한 건의 문구.
public struct NoticeMessage: Equatable, Sendable {
    public var title: String
    public var body: String
    public var url: String?

    /// 한 번에 이 수 이상이면 한 건으로 묶는다.
    private static let groupThreshold = 4

    public static func messages(for notices: [Notice]) -> [NoticeMessage] {
        guard notices.count >= groupThreshold else { return notices.map(NoticeMessage.init) }
        // 종류별 개수를 처음 나온 순서대로. 예) 리뷰 요청 2 · 멘션 1
        let kinds = notices.map(\.kind)
        let summary = kinds.uniqued().map { kind in "\(kind) \(kinds.count { $0 == kind })" }.joined(separator: " · ")
        return [NoticeMessage(title: "새 알림 \(notices.count)건", body: summary, url: nil)]
    }

    init(title: String, body: String, url: String?) {
        self.title = title.truncated(to: 100)
        self.body = body.truncated(to: 200)
        self.url = url
    }

    init(_ notice: Notice) {
        let title: String, body: String
        switch notice {
        case .reviewRequested(let pr):
            title = "새 PR 리뷰 요청 · \(pr.repo)"
            body = "#\(pr.number) · \(pr.title) — @\(pr.author)"
        case .mentioned(let item):
            title = "나를 멘션했어요 · \(item.repo)"
            body = "#\(item.number) · \(item.title) — @\(item.author)"
        case .newComment(let item):
            let heading = switch item.comment?.source ?? .myIssue {
            case .myIssue: "내 이슈에 새 댓글"
            case .myPR: "내 PR 에 새 댓글"
            case .prReview: "내 PR 리뷰 의견"
            case .thread: "참여한 스레드에 새 댓글"
            case .lineComment: "내 PR 코드에 새 댓글"
            case .lineReply: "내 댓글에 새 답글"
            }
            title = "\(heading) · \(item.repo)"
            let preview = item.body.map { GitHubMarkdown.plainText($0).split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            let line = ["@\(item.author)", preview?.nonBlank.map { $0.count > 60 ? $0.prefix(60) + "…" : $0 }].compactMap { $0 }
            body = "#\(item.number) · \(item.title)\n" + line.joined(separator: ": ")
        case .assigned(let item):
            title = "새로 할당된 이슈 · \(item.repo)"
            body = "#\(item.number) · \(item.title)"
        case .myPRReviewed(let item, let approved):
            title = "\(approved ? "내 PR 승인됨" : "내 PR 변경 요청") · \(item.repo)"
            body = "#\(item.number) · \(item.title)"
        }
        self.init(title: title, body: body, url: notice.url)
    }
}

private extension Notice {
    var kind: String {
        switch self {
        case .reviewRequested: "리뷰 요청"
        case .mentioned: "멘션"
        case .assigned: "할당 이슈"
        case .myPRReviewed(_, let approved): approved ? "내 PR 승인" : "내 PR 변경 요청"
        case .newComment(let item):
            switch item.comment?.source ?? .myIssue {
            case .myIssue: "내 이슈 댓글"
            case .myPR: "내 PR 댓글"
            case .prReview: "리뷰 의견"
            case .thread: "참여 스레드 댓글"
            case .lineComment: "코드 줄 댓글"
            case .lineReply: "내 댓글 답글"
            }
        }
    }
}
