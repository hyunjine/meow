import MeowCore
import SwiftUI

/// GitHub 토큰 하나로 연결된 동안의 상태. 토큰이 바뀌면 통째로 새로 만든다.
@MainActor @Observable
final class GitHubSession {
    enum Segment: Hashable { case body, comments, reviews }

    let dashboard: DashboardModel
    let discussions: DiscussionStore
    let merge: MergeController
    let images: ImageLoader
    private(set) var realtime: RealtimeController?

    var tab: HomeTab = .reviews {
        didSet {
            unread.open(tab)
            selectedID = nil
            openID = nil
        }
    }
    /// 키보드로 고른 줄 (맥).
    var selectedID: String?
    var openID: String?
    var isManagingRepos = false
    var dismissedWarning: String?
    /// 항목마다 마지막에 고른 칸.
    var segments: [String: Segment] = [:]

    private var unread = UnreadTracker()
    @ObservationIgnored private var lastFetch: Date?
    @ObservationIgnored private let token: String

    init(token: String, settings: AppSettings) {
        self.token = token
        let client = GitHubClient(token: token)
        var loader: any DashboardLoading = client
        var service: any MergeService = client
        var discussion: @Sendable (DiscussionTarget) async throws -> Discussion = { try await client.discussion($0) }
        #if DEBUG
        if SampleMicrosoft.isOn {
            let sample = SampleGitHub()
            (loader, service, discussion) = (sample, sample, { try await sample.discussion($0) })
        }
        #endif
        let dashboard = DashboardModel(loader: loader, settings: settings)
        self.dashboard = dashboard
        discussions = DiscussionStore(load: discussion)
        merge = MergeController(service: service) { dashboard.refresh() }
        images = ImageLoader(token: token)
        connectRealtime(settings.supabase)
        dashboard.onUpdate = { [weak self] in self?.updated() }
        dashboard.refresh()
    }

    /// 알림 서버 설정이 바뀌면 다시 부른다.
    func connectRealtime(_ config: SupabaseConfig?) {
        #if DEBUG && (os(macOS) || targetEnvironment(simulator))
        // 개발본이 쓰던 앱의 구독 목록을 덮어쓰거나 레포에 웹훅을 만들지 않게, 켤 때만 연결한다.
        guard ProcessInfo.processInfo.environment["MEOW_REALTIME"] != nil, !SampleMicrosoft.isOn else { return }
        #endif
        realtime = config.map {
            #if os(macOS)
            let device = "mac"
            #else
            let device = "ios"
            #endif
            return RealtimeController(client: SubscriptionClient(config: $0, device: device, githubToken: token), listener: RealtimeListener(config: $0))
        }
        realtime?.onSignal = { [weak dashboard] signal in
            switch signal {
            case .notice(let notice): dashboard?.receive(notice)
            case .reconnected: dashboard?.syncQuietly()
            }
        }
        updateRealtime()
    }

    var openItem: ListItem? { openID.flatMap { id in dashboard.items(tab).first { $0.id == id } } }

    var webhookWarning: String? { realtime?.warning.flatMap { $0 == dismissedWarning ? nil : $0 } }

    func hasUnread(_ tab: HomeTab) -> Bool {
        tab != self.tab && unread.hasUnread(tab, visible: dashboard.items(tab).map(\.url))
    }

    func toggleChecked(_ repo: String) {
        dashboard.toggleChecked(repo)
        selectedID = nil
        if openItem == nil { openID = nil }
    }

    /// 열린 항목이 있으면 그 항목을, 없으면 키보드 선택을 옮긴다.
    func move(_ step: Int) {
        let ids = dashboard.items(tab).map(\.id)
        guard !ids.isEmpty else { return }
        let current = (openID ?? selectedID).flatMap(ids.firstIndex)
        let next = current.map { min(max($0 + step, 0), ids.count - 1) } ?? 0
        selectedID = ids[next]
        if openID != nil { openID = ids[next] }
    }

    #if DEBUG
    /// 개발용: `MEOW_START_TAB`(탭 번호) · `MEOW_START_ITEM`(줄 번호) · `MEOW_START_SEGMENT` 로 바로 연다.
    private func openFromEnvironment() {
        let environment = ProcessInfo.processInfo.environment
        if let index = environment["MEOW_START_TAB"].flatMap(Int.init) { tab = HomeTab.allCases[index] }
        // 맥 알림 확인: 불러온 항목으로 `MEOW_NOTICE` 건을 보낸다.
        if let count = environment["MEOW_NOTICE"].flatMap(Int.init) {
            dashboard.onNotices((dashboard.snapshot?.sections.flatMap(\.items) ?? []).prefix(count).map(Notice.assigned))
        }
        guard let index = environment["MEOW_START_ITEM"].flatMap(Int.init), let item = dashboard.items(tab).dropFirst(index).first else { return }
        openID = item.id
        segments[item.id] = ["comments": .comments, "reviews": .reviews][environment["MEOW_START_SEGMENT"] ?? ""]
    }
    #endif

    private func updated() {
        guard let snapshot = dashboard.snapshot else { return }
        if snapshot.fetchedAt != lastFetch {
            #if DEBUG
            if lastFetch == nil { openFromEnvironment() }
            #endif
            lastFetch = snapshot.fetchedAt
            merge.dashboardRefreshed()
            var urls: [HomeTab: Set<String>] = [.reviews: Set(snapshot.pullRequests.map(\.url))]
            for section in snapshot.sections where section.error == nil { urls[.section(section.tab)] = Set(section.items.map(\.url)) }
            unread.update(urls, selected: tab)
            // 목록에서 빠진 항목의 상세는 닫는다.
            if openItem == nil { openID = nil }
        }
        updateRealtime()
    }

    private func updateRealtime() {
        guard let login = dashboard.snapshot?.viewer.login else { return }
        realtime?.update(favorites: dashboard.prefs.favorites, login: login)
    }
}

extension LoadFailure {
    var title: String {
        switch self {
        case .auth: "GitHub 토큰이 만료됐거나 권한이 부족해요"
        case .rateLimited: "GitHub API 사용 한도를 초과했어요"
        case .other: "불러오는 중 문제가 발생했어요"
        }
    }

    /// GitHub 클라이언트가 남긴 원문.
    var detail: String {
        switch self {
        case .auth(let detail), .rateLimited(let detail, _, _, _), .other(let detail): detail
        }
    }

    var guide: String {
        switch self {
        case .auth: return "repo · read:org 권한 토큰을 새로 발급해 설정에서 바꿔 주세요."
        case .rateLimited(_, let remaining, let limit, let resetAt):
            guard let resetAt else { return "잠시 후 다시 시도해 주세요." }
            let quota = remaining.flatMap { left in limit.map { "남은 쿼터 \(left)/\($0) · " } } ?? ""
            return "\(quota)\(MeowTime.syncLabel(resetAt)) 이후 다시 시도해 주세요."
        case .other: return "설정에서 GitHub 토큰을 확인한 뒤 다시 시도해 보세요."
        }
    }

    var bannerTitle: String {
        if case .other = self { return "새로고침에 실패했어요 · 마지막으로 불러온 목록을 표시 중이에요" }
        return "\(title) · 마지막으로 불러온 목록을 표시 중이에요"
    }

    var bannerMessage: String {
        if case .other(let detail) = self { return detail }
        return guide
    }
}

extension HomeTab {
    var emptyText: (symbol: String, title: String, message: String) {
        switch self {
        case .reviews: ("checkmark.circle", "리뷰 요청이 없어요", "여유로운 하루 보내세요")
        case .section(.myPRs): ("arrow.triangle.pull", "열려 있는 내 PR 이 없어요", "PR 을 올리면 리뷰 · CI 현황이 여기에 표시돼요")
        case .section(.openIssues): ("smallcircle.filled.circle", "열린 이슈가 없어요", "체크한 레포에 열린 이슈가 생기면 여기에 표시돼요")
        case .section(.assigned): ("person.crop.circle.badge.checkmark", "할당된 이슈가 없어요", "새로 할당되면 여기에 표시돼요")
        case .section(.mentions): ("at", "멘션된 스레드가 없어요", "누군가 나를 멘션하면 여기에 표시돼요")
        case .section(.newComments): ("bubble", "새 댓글이 없어요", "마지막 확인 이후 내 이슈 · PR 과 참여한 스레드에 달린 댓글이 여기에 표시돼요")
        }
    }
}
