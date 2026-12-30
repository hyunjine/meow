import MeowCore
import SwiftUI

struct GitHubScreen: View {
    let session: GitHubSession
    @Environment(\.pageInset) private var inset

    var body: some View {
        Group {
            if session.dashboard.snapshot != nil {
                VStack(spacing: 14) {
                    banners
                    HomeContent(session: session)
                }
                .padding(.horizontal, inset)
                .padding(.top, 16)
            } else if let failure = session.dashboard.failure, !session.dashboard.isLoading {
                SettingsOpener { open in LoadFailureView(failure: failure, retry: session.dashboard.refresh, openSettings: open) }
            } else {
                LoadingLabel(text: "PR 목록을 불러오는 중…")
            }
        }
        .onKeys(handle)
    }

    @ViewBuilder private var banners: some View {
        if let failure = session.dashboard.failure {
            Banner(kind: .error, title: failure.bannerTitle, message: failure.bannerMessage, retry: session.dashboard.refresh)
        }
        if let warning = session.webhookWarning {
            Banner(kind: .warning, title: "일부 레포는 실시간 알림이 오지 않아요", message: warning)
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command {
            if event.keyCode == Key.r {
                session.dashboard.syncIfIdle()
                return true
            }
            guard session.openID == nil, !session.isManagingRepos, let index = Key.digits.firstIndex(of: event.keyCode) else { return false }
            session.tab = HomeTab.allCases[index]
            return true
        }
        guard event.isPlain, !event.isTyping, session.openID == nil, !session.isManagingRepos else { return false }
        switch event.keyCode {
        case Key.down, Key.j: session.move(1)
        case Key.up, Key.k: session.move(-1)
        case Key.enter, Key.space:
            guard let id = session.selectedID else { return false }
            session.openID = id
        default: return false
        }
        return true
    }
}

private struct SettingsOpener<Content: View>: View {
    @Environment(\.openSettings) private var openSettings
    @ViewBuilder let content: (@escaping () -> Void) -> Content
    var body: some View { content { openSettings() } }
}

private struct HomeContent: View {
    let session: GitHubSession
    @State private var width: CGFloat = 1000

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            // 좁으면 카드만 숨긴다. 체크 상태는 그대로 적용된다.
            if width >= 760 { FavoritesCard(session: session).frame(width: Metric.sideListWidth) }
            VStack(alignment: .leading, spacing: 14) {
                FlowLayout(spacing: 6) {
                    ForEach(HomeTab.allCases) { TabChip(session: session, tab: $0) }
                    if session.tab == .section(.newComments) {
                        Button("모두 확인") { session.dashboard.markCommentsSeen() }.buttonStyle(.borderless).fontWeight(.semibold).frame(height: 34)
                    }
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        TimelineView(.everyMinute) { _ in
                            ItemList(session: session, tab: session.tab, spacing: 8) { item in
                                Button { session.openID = item.id } label: { ItemRow(item: item, isSelected: session.selectedID == item.id) }
                                    .buttonStyle(.tap(in: .rect(cornerRadius: 10), cover: Cover.row))
                                    .id(item.id)
                            }
                            .padding(.bottom, Metric.pageMargin)
                        }
                    }
                    .onChange(of: session.selectedID) { _, id in if let id { proxy.scrollTo(id) } }
                }
                // 스크롤은 탭마다 따로 둔다.
                .id(session.tab)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .environment(\.emptyStateShift, emptyShift)
    }

    /// 즐겨찾기 카드가 차지한 폭의 절반. 안내가 카드와 겹칠 만큼 좁으면 덜 당긴다.
    private var emptyShift: CGFloat {
        guard width >= 760 else { return 0 }
        let side = Metric.sideListWidth + 20
        return min(side / 2, max((width - side - 440) / 2, 0))
    }
}

private struct TabChip: View {
    let session: GitHubSession
    let tab: HomeTab

    var body: some View {
        let selected = session.tab == tab
        Button { session.tab = tab } label: {
            HStack(spacing: 6) {
                Text(tab.label)
                Text("\(session.dashboard.items(tab).count)").fixedSize()
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? .white : .blue)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(selected ? .white.opacity(0.25) : .blue.opacity(0.14), in: .capsule)
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(selected ? .white : .primary)
            .padding(.leading, 12).padding(.trailing, 6)
            .frame(height: 34)
            .background(selected ? AnyShapeStyle(.blue) : AnyShapeStyle(.primary.opacity(0.05)), in: .capsule)
            .overlay(alignment: .topTrailing) {
                if session.hasUnread(tab) {
                    Circle().fill(.red).frame(width: 9, height: 9).overlay { Circle().stroke(.white, lineWidth: 1) }
                        .offset(x: 1, y: -2).accessibilityLabel("새 항목")
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.tap(in: .capsule))
        .accessibilityLabel("\(tab.label), \(session.dashboard.items(tab).count)개\(session.hasUnread(tab) ? ", 새 항목 있음" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ItemRow: View {
    let item: ListItem
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Avatar(login: item.author, tint: item.repoTint, size: 28)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    ItemHeadChips(item: item)
                    ItemMeta(item: item)
                }
                Text(item.title).font(Metric.rowTitle).lineLimit(2).multilineTextAlignment(.leading)
                if let branches = item.branches {
                    Text(branches.label).font(Metric.code).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !item.chips.isEmpty {
                FlowLayout(alignment: .trailing, maxWidth: 340) { ForEach(item.chips, id: \.self) { ChipView($0) } }.layoutPriority(1)
            }
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(isSelected ? Color.blue.opacity(0.06) : .white, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(isSelected ? .blue : .hairline, lineWidth: isSelected ? 1.5 : 1) }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct FavoritesCard: View {
    let session: GitHubSession
    @Environment(\.openURL) private var openURL
    @State private var dragging: String?
    @State private var dragOffset: CGFloat = 0
    @State private var order: [String]?
    private static let step: CGFloat = 40

    var body: some View {
        let prefs = session.dashboard.prefs
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("즐겨찾기")
                if !prefs.favorites.isEmpty { Text("\(prefs.checkedFavorites.count)/\(prefs.favorites.count)") }
                Spacer()
                Button("관리") { session.isManagingRepos = true }.buttonStyle(.tap(in: .rect)).foregroundStyle(.blue).fontWeight(.semibold)
            }
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(height: 32)
            if prefs.favorites.isEmpty {
                Text("관리에서 레포를 즐겨찾기해 보세요").font(.system(size: 14)).foregroundStyle(.secondary).padding(10)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(order ?? prefs.favorites, id: \.self) { repo in row(repo, checked: prefs.checked.contains(repo)) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: CGFloat(prefs.favorites.count) * Self.step - 4)
            }
        }
        .padding(10)
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.hairline) }
        .padding(.bottom, Metric.pageMargin)
    }

    private func row(_ repo: String, checked: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: checked ? "checkmark.square.fill" : "square").font(.system(size: 17)).foregroundStyle(checked ? Color.blue : .secondary)
            Text(repoShortName(repo)).lineLimit(1).truncationMode(.middle).foregroundStyle(checked ? .primary : .secondary)
            Spacer(minLength: 0)
            Button { open(repo) } label: {
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 22, height: 22).contentShape(.rect)
            }
            .buttonStyle(.tap(in: .rect(cornerRadius: 5)))
            .help("GitHub 에서 \(repoShortName(repo)) 열기")
            Text("\(session.dashboard.itemCount(repo))").font(.system(size: 14, weight: .semibold)).foregroundStyle(checked ? Color.blue : .secondary)
                .frame(minWidth: 14, alignment: .trailing)
        }
        .font(.system(size: 15, weight: .medium))
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(dragging == repo ? .white : checked ? .blue.opacity(0.08) : .clear, in: .rect(cornerRadius: 6))
        .shadow(color: .black.opacity(dragging == repo ? 0.2 : 0), radius: 6, y: 2)
        .contentShape(.rect)
        .offset(y: dragging == repo ? dragOffset : 0)
        .zIndex(dragging == repo ? 1 : 0)
        .onTapGesture { session.toggleChecked(repo) }
        .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { drag(repo, $0.translation.height) }.onEnded { _ in drop(repo) })
        .pointerStyle(.link)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(repoShortName(repo)), \(session.dashboard.itemCount(repo))개")
        .accessibilityValue(checked ? "체크됨" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { session.toggleChecked(repo) }
        .accessibilityAction(named: "GitHub 에서 열기") { open(repo) }
    }

    private func open(_ repo: String) {
        if let url = URL(string: "https://github.com/\(repo)") { openURL(url) }
    }

    /// 이웃 줄의 절반을 넘으면 자리를 바꾼다. 놓을 때 저장한다.
    private func drag(_ repo: String, _ translation: CGFloat) {
        let favorites = session.dashboard.prefs.favorites
        guard let start = favorites.firstIndex(of: repo) else { return }
        dragging = repo
        let target = min(max(start + Int((translation / Self.step).rounded()), 0), favorites.count - 1)
        var next = favorites
        next.move(fromOffsets: [start], toOffset: target > start ? target + 1 : target)
        if next != order { withAnimation(.snappy(duration: 0.15)) { order = next } }
        dragOffset = translation - CGFloat(target - start) * Self.step
    }

    private func drop(_ repo: String) {
        if let index = order?.firstIndex(of: repo) { session.dashboard.moveFavorite(repo, to: index) }
        withAnimation(.snappy(duration: 0.15)) { (dragging, dragOffset, order) = (nil, 0, nil) }
    }
}
