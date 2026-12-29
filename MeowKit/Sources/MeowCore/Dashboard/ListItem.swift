import Foundation

/// GitHub 화면의 탭 6개. 리뷰 대기 PR 만 조회가 따로라 `DashboardTab` 과 나뉜다.
public enum HomeTab: Hashable, CaseIterable, Sendable, Identifiable {
    case reviews
    case section(DashboardTab)

    public static let allCases: [HomeTab] = [.reviews] + DashboardTab.allCases.map(HomeTab.section)

    public var id: Self { self }

    public var label: String {
        switch self {
        case .reviews: "리뷰 대기 PR"
        case .section(let tab): tab.label
        }
    }

    /// 멘션 · 새 댓글은 이슈와 PR 이 섞여 있어 종류 칩을 붙이고, 상세는 본문만 보인다.
    public var isMixed: Bool { self == .section(.mentions) || self == .section(.newComments) }
}

/// 목록 한 줄이자 상세 한 건. PR 과 보조 탭 항목을 같은 모양으로 그린다.
public struct ListItem: Hashable, Sendable, Identifiable {
    public var id: String { url }
    public var tab: HomeTab
    public var kind: ItemKind
    public var repoFullName: String
    public var number: Int
    public var title: String
    public var author: String
    public var avatarURL: String?
    public var updatedAt: String
    /// 레포 칩 뒤에 붙는 종류 칩 (멘션 · 새 댓글 탭).
    public var kindChip: Chip?
    public var chips: [Chip]
    public var detail: String?
    public var branches: PRBranches?
    public var body: String
    public var url: String

    public var repo: String { repoShortName(repoFullName) }
    public var repoTint: Tint { .forRepo(repo) }

    /// 새 댓글은 댓글 시각, 나머지는 갱신 시각.
    public func timeLabel(now: Date = .now) -> String {
        tab == .section(.newComments) ? MeowTime.relativeAgo(updatedAt, now: now) : MeowTime.relativeUpdate(updatedAt, now: now)
    }

    /// 댓글 · 리뷰를 불러올 대상. 본문만 보이는 탭은 nil.
    public var discussion: DiscussionTarget? {
        tab.isMixed ? nil : DiscussionTarget(url: url, repoFullName: repoFullName, number: number,
                                             isPullRequest: kind == .pullRequest, updatedAt: updatedAt)
    }
    public var showsReviews: Bool { discussion?.isPullRequest == true }
    public var canMerge: Bool { tab == .section(.myPRs) }
}

extension ListItem {
    init(_ pr: PullRequest) {
        var ci = pr.ci.chip
        ci?.hasDot = true
        self.init(
            tab: .reviews, kind: .pullRequest, repoFullName: pr.repoFullName, number: pr.number, title: pr.title,
            author: pr.author, avatarURL: pr.avatarURL, updatedAt: pr.updatedAt,
            chips: [ci, pr.isDraft ? Chip("초안", .gray) : nil].compactMap { $0 } + pr.labels,
            branches: pr.branches, body: pr.body ?? "", url: pr.url)
    }

    init(_ item: SectionItem, tab: DashboardTab) {
        let home = HomeTab.section(tab)
        self.init(
            tab: home, kind: item.kind, repoFullName: item.repoFullName, number: item.number, title: item.title,
            author: item.author, avatarURL: item.avatarURL, updatedAt: item.updatedAt,
            kindChip: home.isMixed ? (item.kind == .pullRequest ? Chip("PR", .purple) : Chip("Issue", .teal)) : nil,
            chips: item.badges + item.labels, detail: item.detail,
            branches: tab == .myPRs ? item.branches : nil, body: item.body ?? "", url: item.url)
    }
}

extension DashboardModel {
    /// 체크한 레포로 거른 목록.
    public func items(_ tab: HomeTab) -> [ListItem] {
        switch tab {
        case .reviews: visiblePullRequests.map(ListItem.init)
        case .section(let tab): visibleItems(tab).map { ListItem($0, tab: tab) }
        }
    }

    /// 그 탭만 조회에 실패했을 때의 오류.
    public func error(_ tab: HomeTab) -> String? {
        guard case .section(let tab) = tab else { return nil }
        return snapshot?.section(tab)?.error
    }

    /// 즐겨찾기 옆 개수. 모든 탭을 합치되 같은 url 은 한 번만 센다.
    public func itemCount(_ repo: String) -> Int {
        guard let snapshot else { return 0 }
        let urls = snapshot.pullRequests.filter { $0.repoFullName.equalsIgnoringCase(repo) }.map(\.url)
            + snapshot.sections.flatMap { $0.items }.filter { $0.repoFullName.equalsIgnoringCase(repo) }.map(\.url)
        return Set(urls).count
    }
}

/// 탭 칩의 빨간 점. 마지막으로 본 뒤 새 항목이 생긴 탭을 가리킨다. 앱을 다시 켜면 처음부터다.
public struct UnreadTracker: Sendable {
    private var seen: [HomeTab: Set<String>] = [:]
    private var current: [HomeTab: Set<String>] = [:]

    public init() {}

    /// 실패한 탭은 `items` 에서 뺀다. 처음 본 목록은 모두 읽은 것으로 친다.
    public mutating func update(_ items: [HomeTab: Set<String>], selected: HomeTab) {
        for (tab, urls) in items {
            current[tab] = urls
            if seen[tab] == nil || tab == selected { seen[tab, default: []].formUnion(urls) }
        }
    }

    public mutating func open(_ tab: HomeTab) { seen[tab, default: []].formUnion(current[tab] ?? []) }

    /// `visible` 은 체크한 레포로 거른 뒤의 url.
    public func hasUnread(_ tab: HomeTab, visible: some Sequence<String>) -> Bool {
        guard let seen = seen[tab] else { return false }
        return visible.contains { !seen.contains($0) }
    }
}
