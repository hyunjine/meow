import Foundation
import Observation

public struct Viewer: Equatable, Sendable {
    public var login: String
    public var initials: String
    public var avatarURL: String
}

public struct DashboardSnapshot: Equatable, Sendable {
    public var viewer: Viewer
    public var pullRequests: [PullRequest]
    public var sections: [SectionResult]
    public var fetchedAt: Date

    public func section(_ tab: DashboardTab) -> SectionResult? { sections.first { $0.tab == tab } }

    /// 항목이 하나라도 있는 레포. 첫 실행 즐겨찾기로 쓴다.
    var workingRepos: [String] {
        (pullRequests.map(\.repoFullName)
            + sections.filter(\.tab.seedsFavorites).flatMap { $0.items.map(\.repoFullName) }).uniqued()
    }
}

/// 즐겨찾기 관리에 보일 레포 전체 (`owner/name`).
public struct RepoUniverse: Equatable, Sendable {
    public var org: String
    public var orgRepos: [String]
    public var login: String
    public var personalRepos: [String]
}

public protocol DashboardLoading: Sendable {
    func snapshot(org: String, lastSeen: @escaping @Sendable () async -> Date) async throws -> DashboardSnapshot
    func repoUniverse(org: String) async throws -> RepoUniverse
}

extension GitHubClient: DashboardLoading {
    public func snapshot(org: String, lastSeen: @escaping @Sendable () async -> Date) async throws -> DashboardSnapshot {
        async let reviews = reviewRequests(org: org)
        let sections = try await withThrowingTaskGroup(of: SectionResult.self) { group in
            for tab in DashboardTab.allCases {
                group.addTask {
                    do {
                        return SectionResult(tab: tab, items: try await section(tab, org: org, lastSeen: lastSeen))
                    } catch {
                        // 취소는 탭 오류로 보이지 않게 그대로 올린다.
                        try Task.checkCancellation()
                        return SectionResult(tab: tab, error: error.localizedDescription)
                    }
                }
            }
            return try await group.reduce(into: [SectionResult]()) { $0.append($1) }
        }
        let data = try await reviews
        return DashboardSnapshot(
            viewer: Viewer(login: data.viewer.login, initials: initials(name: data.viewer.name, login: data.viewer.login),
                           avatarURL: data.viewer.avatarUrl),
            pullRequests: data.search.items.map { $0.pullRequest() },
            sections: DashboardTab.allCases.compactMap { tab in sections.first { $0.tab == tab } },
            fetchedAt: .now)
    }

    /// 한쪽이라도 실패하면 전체를 실패로 본다 (직전 목록 유지).
    public func repoUniverse(org: String) async throws -> RepoUniverse {
        async let orgRepos = orgRepos(org)
        let viewer = try await viewerRepos()
        return try await RepoUniverse(org: org, orgRepos: orgRepos, login: viewer.login, personalRepos: viewer.repos)
    }
}

/// 오류 화면이 원인별로 다르게 안내하기 위한 분류.
public enum LoadFailure: Equatable, Sendable {
    case auth(String)
    case rateLimited(String, remaining: Int?, limit: Int?, resetAt: Date?)
    case other(String)

    init(_ error: any Error) {
        self = switch error as? GitHubError {
        case .unauthorized(_, let detail): .auth(detail)
        case .rateLimited(let remaining, let limit, let resetAt, let detail):
            .rateLimited(detail, remaining: remaining, limit: limit, resetAt: resetAt)
        default: .other(error.localizedDescription)
        }
    }
}

/// GitHub 화면 상태. 조회 · 즐겨찾기 · 알림 판단을 맡는다.
@MainActor @Observable
public final class DashboardModel {
    public private(set) var snapshot: DashboardSnapshot?
    /// 목록이 없으면 오류 화면, 있으면 목록 위 배너로 보인다.
    public private(set) var failure: LoadFailure?
    public private(set) var isLoading = false
    public private(set) var prefs: RepoPrefs
    /// 아직 못 받았거나 실패했으면 nil.
    public private(set) var universe: RepoUniverse?

    @ObservationIgnored public var onNotices: ([Notice]) -> Void = { _ in }
    /// 새로 받았거나 즐겨찾기가 바뀐 뒤.
    @ObservationIgnored public var onUpdate: () -> Void = {}

    @ObservationIgnored private let loader: any DashboardLoading
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let realtimeBatch: Duration
    @ObservationIgnored private var favoritesSeeded: Bool
    @ObservationIgnored private var fetchTask: Task<Void, Never>?
    @ObservationIgnored private var universeTask: Task<Void, Never>?
    @ObservationIgnored private var realtimeTask: Task<Void, Never>?
    @ObservationIgnored private var pendingRealtime: [Notice] = []
    @ObservationIgnored private var seenReviews: Set<String>?
    @ObservationIgnored private var tracker = NoticeTracker()

    /// - Parameter realtimeBatch: 실시간 알림을 모아 한 번에 알리기까지의 시간.
    public init(loader: any DashboardLoading, settings: AppSettings, realtimeBatch: Duration = .seconds(2)) {
        self.loader = loader
        self.settings = settings
        self.realtimeBatch = realtimeBatch
        let restored = RepoPrefs.restore(favorites: settings.favoriteRepos, checked: settings.checkedRepos, org: settings.org)
        favoritesSeeded = restored != nil
        prefs = restored ?? RepoPrefs()
        if restored != nil { savePrefs() }
    }

    isolated deinit {
        fetchTask?.cancel()
        universeTask?.cancel()
        realtimeTask?.cancel()
    }

    /// 동기화 버튼 · 당겨서 새로고침. 진행 중인 조회는 버리고 새로 받는다.
    public func refresh() {
        fetch(quiet: false)
        universeTask?.cancel()
        universeTask = Task { [loader, org = settings.org, weak self] in
            // 실패해도 대시보드에는 영향 없이 직전 목록을 유지한다.
            if let loaded = try? await loader.repoUniverse(org: org), !Task.isCancelled { self?.universe = loaded }
        }
    }

    /// 탭을 누를 때 (같은 탭을 다시 눌러도). 불러오는 중이면 건너뛴다.
    public func syncIfIdle() {
        if fetchTask == nil { refresh() }
    }

    /// 앱이 앞으로 나오거나 실시간 연결이 다시 붙었을 때. 실패해도 배너를 띄우지 않는다.
    public func syncQuietly() {
        if fetchTask == nil { fetch(quiet: true) }
    }

    /// 진행 중인 조회가 끝날 때까지 기다린다 (당겨서 새로고침 표시용).
    public func waitForFetch() async { await fetchTask?.value }

    public func toggleFavorite(_ repo: String) {
        prefs.toggleFavorite(repo)
        favoritesSeeded = true
        savePrefs()
        onUpdate()
    }

    public func toggleChecked(_ repo: String) {
        prefs.toggleChecked(repo)
        savePrefs()
    }

    public func moveFavorite(_ repo: String, to index: Int) {
        prefs.moveFavorite(repo, to: index)
        savePrefs()
    }

    /// 새 댓글 탭의 '모두 확인'. 다음 조회 전까지 탭을 비워 둔다.
    public func markCommentsSeen(now: Date = .now) {
        settings.commentsLastSeen = now
        if let index = snapshot?.sections.firstIndex(where: { $0.tab == .newComments }) {
            snapshot?.sections[index].items = []
        }
    }

    public var visiblePullRequests: [PullRequest] {
        (snapshot?.pullRequests ?? []).only(repos: prefs.checkedFavorites, repoOf: \.repoFullName)
    }

    public func visibleItems(_ tab: DashboardTab) -> [SectionItem] {
        (snapshot?.section(tab)?.items ?? []).only(repos: prefs.checkedFavorites, repoOf: \.repoFullName)
    }

    /// 웹훅으로 온 알림 하나. 즐겨찾기 레포가 아니거나 이미 알린 것이면 무시한다.
    /// 리뷰 하나에 코드 줄 댓글이 여러 개일 수 있어 잠깐 모아 한 번에 알리고, 목록에도 보이도록 다시 조회한다.
    public func receive(_ notice: Notice) {
        guard !favoritesOnly([notice]).isEmpty else { return }
        if case .reviewRequested(let pr) = notice {
            // 첫 조회 전이면 그 조회가 기준값을 새로 잡으므로 기록해 둘 필요가 없다.
            if let seenReviews, seenReviews.contains(pr.url) { return }
            seenReviews?.insert(pr.url)
        } else if !tracker.accept(notice) {
            return
        }
        pendingRealtime.append(notice)
        guard realtimeTask == nil else { return }
        realtimeTask = Task { [weak self] in
            while let self, !self.pendingRealtime.isEmpty {
                try? await Task.sleep(for: self.realtimeBatch)
                if Task.isCancelled { return }
                let batch = self.pendingRealtime
                self.pendingRealtime = []
                self.onNotices(batch)
                // 진행 중인 조회는 이 알림보다 먼저 시작했을 수 있어, 끝나기를 기다렸다 새로 받는다.
                await self.waitForFetch()
                self.syncQuietly()
            }
            self?.realtimeTask = nil
        }
    }

    private func fetch(quiet: Bool) {
        fetchTask?.cancel()
        isLoading = true
        let settings = settings
        fetchTask = Task { [loader, org = settings.org, weak self] in
            let result: Result<DashboardSnapshot, any Error>
            do {
                result = .success(try await loader.snapshot(org: org) { await settings.commentsBaseline() })
            } catch {
                result = .failure(error)
            }
            // 새 조회로 바뀌었으면 상태는 그쪽이 정리한다.
            guard let self, !Task.isCancelled else { return }
            self.finish(result, quiet: quiet)
        }
    }

    private func finish(_ result: Result<DashboardSnapshot, any Error>, quiet: Bool) {
        fetchTask = nil
        isLoading = false
        switch result {
        case .success(var loaded):
            loaded.sections = loaded.sections.keepingPrevious(snapshot?.sections ?? [])
            // 기준값은 전체 레포로 갱신하고 알림만 거른다 (나중에 즐겨찾기해도 지난 항목이 몰려 울리지 않게).
            let notices = favoritesOnly(reviewNotices(loaded) + tracker.diff(loaded.sections))
            if !favoritesSeeded {
                favoritesSeeded = true
                prefs = .seeded(loaded.workingRepos)
                savePrefs()
            }
            snapshot = loaded
            failure = nil
            onUpdate()
            if !notices.isEmpty { onNotices(notices) }
        case .failure(let error):
            // 목록이 있으면 그대로 두고, 자동 조회 실패는 조용히 넘긴다.
            if snapshot == nil || !quiet { failure = LoadFailure(error) }
        }
    }

    private func reviewNotices(_ snapshot: DashboardSnapshot) -> [Notice] {
        defer { seenReviews = Set(snapshot.pullRequests.map(\.url)) }
        guard let seenReviews else { return [] }
        return snapshot.pullRequests.filter { !seenReviews.contains($0.url) }.map(Notice.reviewRequested)
    }

    private func favoritesOnly(_ notices: [Notice]) -> [Notice] {
        notices.only(repos: prefs.favorites, repoOf: \.repoFullName)
    }

    private func savePrefs() {
        settings.favoriteRepos = prefs.favorites
        settings.checkedRepos = prefs.checkedFavorites
    }
}
