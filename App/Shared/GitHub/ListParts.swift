import MeowCore
import SwiftUI

/// 레포 칩 앞에 종류 칩을 붙인 머리줄.
struct ItemHeadChips: View {
    let item: ListItem
    var body: some View {
        if let kind = item.kindChip { ChipView(kind) }
        ChipView(Chip(item.repo, item.repoTint), maxWidth: 220)
    }
}

struct ItemMeta: View {
    let item: ListItem
    var showsAuthor = false

    var body: some View {
        Text(text).font(Metric.meta).foregroundStyle(.secondary).lineLimit(1)
    }

    private var text: String {
        ["#\(item.number)", showsAuthor ? "@\(item.author)" : nil, item.timeLabel().isEmpty ? nil : item.timeLabel(),
         showsAuthor ? nil : item.detail].compactMap { $0 }.joined(separator: " · ")
    }
}

extension EnvironmentValues {
    /// 빈 상태 안내를 왼쪽으로 당기는 거리. 맥은 즐겨찾기 카드 옆이 아니라 본문 전체의 가운데에 둔다.
    @Entry var emptyStateShift: CGFloat = 0
}

/// 탭 하나의 내용: 오류 · 빈 상태 · 목록.
struct ItemList<Row: View>: View {
    @Environment(\.emptyStateShift) private var shift
    let session: GitHubSession
    let tab: HomeTab
    var spacing: CGFloat
    @ViewBuilder let row: (ListItem) -> Row

    var body: some View {
        let items = session.dashboard.items(tab)
        let error = session.dashboard.error(tab)
        if session.dashboard.prefs.checkedFavorites.isEmpty {
            #if os(macOS)
            empty("checklist", "즐겨찾기에서 레포를 체크해 주세요", "체크한 즐겨찾기 레포의 항목만 여기에 보여요")
            #else
            empty("checklist", "위 즐겨찾기 칩에서 레포를 골라 주세요", "체크한 즐겨찾기 레포의 항목만 여기에 보여요")
            #endif
        } else if items.isEmpty {
            if let error {
                ContentUnavailableView {
                    Label("불러오지 못했어요", systemImage: "exclamationmark.triangle")
                } description: { Text(error) } actions: {
                    Button("다시 시도") { session.dashboard.refresh() }.buttonStyle(.borderedProminent)
                }
                .textSelection(.enabled)
                .offset(x: -shift)
            } else {
                empty(tab.emptyText.symbol, tab.emptyText.title, tab.emptyText.message)
            }
        } else {
            LazyVStack(alignment: .leading, spacing: spacing) {
                if let error {
                    HStack(alignment: .firstTextBaseline) {
                        Text("불러오지 못했어요 · \(error)").foregroundStyle(.red).lineLimit(2).textSelection(.enabled)
                        Button("다시 시도") { session.dashboard.refresh() }.buttonStyle(.borderless).fontWeight(.semibold)
                    }
                    .font(Metric.meta)
                }
                ForEach(items) { row($0) }
            }
        }
    }

    private func empty(_ symbol: String, _ title: String, _ message: String) -> some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message)).textSelection(.enabled).frame(maxWidth: .infinity).offset(x: -shift)
    }
}

/// 첫 조회가 실패해 보여 줄 목록이 없을 때.
struct LoadFailureView: View {
    let failure: LoadFailure
    let retry: () -> Void
    let openSettings: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(failure.title, systemImage: "exclamationmark.triangle")
        } description: {
            Text("\(failure.detail)\n\n\(failure.guide)")
        } actions: {
            #if os(macOS)
            if case .auth = failure {
                Button("설정 열기", action: openSettings).buttonStyle(.borderedProminent)
            } else {
                Button("다시 시도", action: retry).buttonStyle(.borderedProminent)
            }
            #else
            Button("다시 시도", action: retry).buttonStyle(.borderedProminent)
            Button("설정에서 토큰 바꾸기", action: openSettings)
            #endif
        }
        .textSelection(.enabled)
    }
}

/// 레포 즐겨찾기 화면의 목록 고르기. 두 플랫폼이 같은 규칙을 쓴다.
struct RepoCatalog {
    enum Scope: Hashable { case favorites, all, org, personal }

    let dashboard: DashboardModel
    let org: String

    var scopes: [Scope] { dashboard.universe == nil ? [.favorites, .all, .org] : [.favorites, .all, .org, .personal] }

    func label(_ scope: Scope) -> String {
        switch scope {
        case .favorites: "즐겨찾기"
        case .all: "전체"
        case .org: org
        case .personal: dashboard.universe?.login ?? ""
        }
    }

    /// 아직 못 받았으면 nil.
    func repos(_ scope: Scope, matching query: String = "") -> [String]? {
        let favorites = dashboard.prefs.favorites
        let list: [String]
        switch (scope, dashboard.universe) {
        case (.favorites, _): list = favorites
        case (_, nil): return nil
        case (.org, let universe?): list = universe.orgRepos
        case (.personal, let universe?): list = universe.personalRepos
        case (.all, let universe?):
            let known = universe.orgRepos + universe.personalRepos
            let lowered = Set(known.map { $0.lowercased() })
            list = known + favorites.filter { !lowered.contains($0.lowercased()) }
        }
        let query = query.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? list : list.filter { repoShortName($0).localizedCaseInsensitiveContains(query) }
    }

    func title(_ scope: Scope) -> String {
        guard let count = repos(scope)?.count else { return label(scope) }
        return "\(label(scope)) \(count)"
    }

    func isFavorite(_ repo: String) -> Bool { dashboard.prefs.favorites.contains { $0.caseInsensitiveCompare(repo) == .orderedSame } }

    func ownerChip(_ repo: String) -> Chip {
        let owner = repoOwner(repo)
        return Chip(owner, owner.caseInsensitiveCompare(org) == .orderedSame ? .blue : .purple)
    }
}
