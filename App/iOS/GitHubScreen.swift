import MeowCore
import SwiftUI

struct GitHubScreen: View {
    let app: AppModel
    let openSettings: () -> Void

    var body: some View {
        Group {
            if let session = app.github {
                if session.dashboard.snapshot != nil {
                    HomeList(app: app, session: session)
                } else if let failure = session.dashboard.failure, !session.dashboard.isLoading {
                    ScrollView {
                        LoadFailureView(failure: failure, retry: session.dashboard.refresh, openSettings: openSettings)
                            .containerRelativeFrame(.vertical)
                    }
                    .refreshable { await sync(session) }
                } else {
                    LoadingLabel(text: "PR 목록을 불러오는 중…").frame(maxHeight: .infinity)
                }
            } else {
                ContentUnavailableView {
                    Label("GitHub 계정이 연결되지 않았어요", systemImage: "person.crop.circle.badge.questionmark")
                } description: {
                    Text("Personal Access Token 을 넣으면 리뷰 요청 · 내 PR 을 볼 수 있어요")
                } actions: {
                    Button("GitHub 연결하기", action: openSettings).buttonStyle(.borderedProminent)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    private func sync(_ session: GitHubSession) async {
        session.dashboard.syncIfIdle()
        await session.dashboard.waitForFetch()
    }
}

private struct HomeList: View {
    let app: AppModel
    @Bindable var session: GitHubSession
    @State private var position = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @State private var offsets: [HomeTab: CGFloat] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let state = app.syncState(.github) { SyncStatusLine(state: state).padding(.horizontal, Metric.pageMargin) }
                banners.padding(.horizontal, Metric.pageMargin)
                FavoriteChips(session: session)
                TabChips(session: session)
                if session.tab == .section(.newComments) {
                    Button("모두 확인") { session.dashboard.markCommentsSeen() }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, Metric.pageMargin)
                }
                TimelineView(.everyMinute) { _ in
                    ItemList(session: session, tab: session.tab, spacing: 10) { item in
                        Button { session.openID = item.id } label: { ItemCard(item: item) }.buttonStyle(.tap(in: .rect(cornerRadius: 22), cover: Cover.row))
                    }
                }
                .padding(.horizontal, Metric.pageMargin)
            }
            .padding(.vertical, 8)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { offset = $1 }
        .refreshable {
            session.dashboard.syncIfIdle()
            await session.dashboard.waitForFetch()
        }
        // 스크롤은 탭마다 기억한다.
        .onChange(of: session.tab) { old, new in
            offsets[old] = offset
            position.scrollTo(y: offsets[new] ?? 0)
        }
        .sheet(item: Binding(get: { session.openItem }, set: { session.openID = $0?.id })) { DetailSheet(session: session, item: $0) }
        .sheet(isPresented: $session.isManagingRepos) { RepoManager(catalog: RepoCatalog(dashboard: session.dashboard, org: app.settings.org)) }
    }

    @ViewBuilder private var banners: some View {
        if let failure = session.dashboard.failure {
            Banner(kind: .error, title: failure.bannerTitle, message: failure.bannerMessage, retry: session.dashboard.refresh)
        }
        if let warning = session.webhookWarning {
            Banner(kind: .warning, title: "일부 레포는 실시간 알림이 오지 않아요", message: warning, close: { session.dismissedWarning = warning })
        }
    }
}

private struct FavoriteChips: View {
    let session: GitHubSession

    var body: some View {
        let prefs = session.dashboard.prefs
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Button { session.isManagingRepos = true } label: {
                    Text(prefs.favorites.isEmpty ? "＋ 레포 즐겨찾기" : "관리 \(prefs.checkedFavorites.count)/\(prefs.favorites.count)")
                        .foregroundStyle(.blue)
                        .chip(border: .blue.opacity(0.5), fill: .clear)
                }
                ForEach(prefs.favorites, id: \.self) { repo in
                    let checked = prefs.checked.contains(repo)
                    let count = session.dashboard.itemCount(repo)
                    Button { session.toggleChecked(repo) } label: {
                        HStack(spacing: 5) {
                            if checked { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.blue) }
                            Text(repoShortName(repo)).foregroundStyle(checked ? .primary : .secondary)
                            if count > 0 { Text("\(count)").foregroundStyle(checked ? Color.blue : .secondary).fontWeight(.semibold) }
                        }
                        .chip(border: checked ? .blue.opacity(0.5) : .hairline, fill: checked ? .blue.opacity(0.12) : .white)
                    }
                    .accessibilityLabel("\(repoShortName(repo)), \(count)개")
                    .accessibilityAddTraits(checked ? .isSelected : [])
                }
            }
            .font(.subheadline)
            .buttonStyle(.tap(in: .capsule))
            .padding(.horizontal, Metric.pageMargin)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .padding(.vertical, -6)
    }
}

private extension View {
    func chip(border: Color, fill: Color) -> some View {
        padding(.horizontal, 12).frame(height: 32)
            .background(fill, in: .capsule)
            .overlay { Capsule().strokeBorder(border) }
            .contentShape(.rect.inset(by: -6))
    }
}

/// 한 줄 가로 스크롤. 화면 밖 칩에 새 항목이 있으면 그쪽 끝에 빨간 점을 둔다.
private struct TabChips: View {
    let session: GitHubSession
    @State private var frames: [HomeTab: CGRect] = [:]
    @State private var width: CGFloat = 0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(HomeTab.allCases) { tab in
                        chip(tab)
                            .id(tab)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("tabs")) } action: { frames[tab] = $0 }
                    }
                }
                .padding(.horizontal, Metric.pageMargin)
                .padding(.vertical, 5)
            }
            .coordinateSpace(.named("tabs"))
            .scrollIndicators(.hidden)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .topLeading) { if hidden({ $0.maxX < 24 }) { UnreadDot().padding(.leading, 8) } }
            .overlay(alignment: .topTrailing) { if hidden({ $0.maxX > width }) { UnreadDot().padding(.trailing, 8) } }
            .onChange(of: session.tab) { _, tab in withAnimation { proxy.scrollTo(tab, anchor: nil) } }
        }
        .padding(.vertical, -5)
    }

    private func hidden(_ isHidden: (CGRect) -> Bool) -> Bool {
        HomeTab.allCases.contains { tab in session.hasUnread(tab) && frames[tab].map(isHidden) == true }
    }

    private func chip(_ tab: HomeTab) -> some View {
        let selected = session.tab == tab
        return Button { session.tab = tab } label: {
            HStack(spacing: 6) {
                Text(tab.label).fontWeight(.semibold)
                Text("\(session.dashboard.items(tab).count)").fixedSize()
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(selected ? .white : .blue)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(selected ? .white.opacity(0.25) : .blue.opacity(0.14), in: .capsule)
            }
            .font(.subheadline)
            .foregroundStyle(selected ? .white : .primary)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(selected ? .blue : .white, in: .capsule)
            .overlay(alignment: .topTrailing) { if session.hasUnread(tab) { UnreadDot().offset(x: 1, y: -2) } }
            .contentShape(.rect.inset(by: -5))
        }
        .buttonStyle(.tap(in: .capsule))
        .accessibilityLabel("\(tab.label), \(session.dashboard.items(tab).count)개\(session.hasUnread(tab) ? ", 새 항목 있음" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct UnreadDot: View {
    var body: some View {
        Circle().fill(.red).frame(width: 9, height: 9).overlay { Circle().stroke(.white, lineWidth: 1) }.accessibilityLabel("가려진 탭에 새 항목 있음")
    }
}

private struct ItemCard: View {
    let item: ListItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Avatar(login: item.author, tint: item.repoTint, size: 32)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) { ItemHeadChips(item: item) }
                    ItemMeta(item: item)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(.tertiary)
            }
            Text(item.title).font(Metric.rowTitle).lineLimit(2).multilineTextAlignment(.leading)
            if let branches = item.branches {
                Text(branches.label).font(Metric.code).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            if !item.chips.isEmpty { FlowLayout { ForEach(item.chips, id: \.self) { ChipView($0) } } }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: .rect(cornerRadius: 22))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 상세

private struct DetailSheet: View {
    let session: GitHubSession
    let item: ListItem
    @State private var draft: MergeDraft?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ChipView(Chip(item.repo, item.repoTint), maxWidth: 220)
                    ItemMeta(item: item, showsAuthor: true)
                }
                DetailContent(session: session, item: item)
            }
            .padding(.horizontal, Metric.pageMargin)
            .padding(.top, 8)
            .safeAreaInset(edge: .bottom) {
                if item.canMerge {
                    MergeBar(session: session, item: item) { draft = MergeDraft(item: item, controller: session.merge) }
                        .padding(.horizontal, Metric.pageMargin)
                        .background(.background)
                }
            }
            .titleCapsule("\(item.kind == .pullRequest ? "PR" : "Issue") #\(item.number)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("닫기", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("원본 보기") { if let url = URL(string: item.url) { openURL(url) } }
                }
            }
        }
        .environment(\.imageLoader, session.images)
        .presentationDragIndicator(.visible)
        .sheet(item: $draft) { MergeSheet(draft: $0) }
    }
}

extension MergeDraft: Identifiable {}

private struct MergeSheet: View {
    @Bindable var draft: MergeDraft
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss

    private enum Field { case title, message }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(draft.item.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    HStack {
                        Text("머지 방식")
                        Spacer()
                        Menu {
                            MergeMethodPicker(methods: draft.methods, selection: draft.method, choose: draft.choose)
                        } label: {
                            HStack(spacing: 4) {
                                Text(draft.method.label)
                                Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
                            }
                            .foregroundStyle(Color.mergeGreen)
                            .frame(minHeight: 44)
                        }
                    }
                    .card(vertical: 2)
                    if draft.method == .rebase {
                        Text("Rebase 는 커밋을 그대로 옮겨서 메시지를 바꿀 수 없어요").foregroundStyle(.secondary).card()
                    } else {
                        field("커밋 제목") {
                            TextField("커밋 제목을 입력해 주세요", text: $draft.title, axis: .vertical)
                                .lineLimit(1...3)
                                .focused($focus, equals: .title)
                                // 제목은 한 줄이다. return 은 내용 칸으로 넘어간다.
                                .onChange(of: draft.title) { _, text in
                                    guard text.contains("\n") else { return }
                                    draft.title = text.replacingOccurrences(of: "\n", with: "")
                                    focus = .message
                                }
                        }
                        field("커밋 내용") {
                            TextField("선택 사항", text: $draft.message, axis: .vertical)
                                .font(.system(size: 13, design: .monospaced))
                                .lineLimit(7...)
                                .focused($focus, equals: .message)
                        }
                    }
                    if focus == nil { submitButton }
                }
                .padding(Metric.pageMargin)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .bottom) { if focus != nil { submitButton.padding(.horizontal, Metric.pageMargin).padding(.vertical, 8) } }
            .titleCapsule("PR #\(draft.item.number) 머지")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기", systemImage: "xmark") { dismiss() } } }
            .onAppear { focus = .title }
        }
        .presentationDragIndicator(.visible)
    }

    private func field(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.footnote).foregroundStyle(.secondary)
            content().card()
        }
    }

    private var submitButton: some View {
        Button {
            draft.submit()
            dismiss()
        } label: {
            Label("\(draft.method.label) 머지", systemImage: "arrow.triangle.merge")
                .font(.headline)
                .foregroundStyle(draft.canSubmit ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(draft.canSubmit ? AnyShapeStyle(Color.mergeGreen) : AnyShapeStyle(Color(.systemGray5)), in: .capsule)
        }
        .buttonStyle(.tap(in: .capsule, cover: Cover.filled))
        .disabled(!draft.canSubmit)
    }
}

extension View {
    /// 흰 카드.
    func card(vertical: CGFloat = 14) -> some View {
        padding(.horizontal, 16).padding(.vertical, vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: .rect(cornerRadius: 22))
    }
}

// MARK: - 레포 즐겨찾기

private struct RepoManager: View {
    let catalog: RepoCatalog
    @State private var scope = RepoCatalog.Scope.favorites
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let repos = catalog.repos(scope, matching: query) {
                        if repos.isEmpty { Text("조건에 맞는 레포가 없어요").foregroundStyle(.secondary).frame(maxWidth: .infinity) }
                        ForEach(repos, id: \.self) { repo in
                            let favorite = catalog.isFavorite(repo)
                            Button { catalog.dashboard.toggleFavorite(repo) } label: {
                                HStack(spacing: 8) {
                                    Text(repoShortName(repo)).foregroundStyle(Color.primary).lineLimit(1)
                                    ChipView(catalog.ownerChip(repo))
                                    Spacer()
                                    Image(systemName: favorite ? "star.fill" : "star").foregroundStyle(favorite ? .yellow : .secondary)
                                }
                                .contentShape(.rect)
                            }
                            .accessibilityLabel(repoShortName(repo))
                            .accessibilityValue(favorite ? "즐겨찾기" : "")
                            .accessibilityHint(favorite ? "즐겨찾기 해제" : "즐겨찾기")
                        }
                    } else {
                        LoadingLabel(text: "레포 목록을 불러오는 중…").padding(.vertical, 24)
                    }
                } header: {
                    VStack(spacing: 12) {
                        ScrollView(.horizontal) {
                            Picker("범위", selection: $scope) {
                                ForEach(catalog.scopes, id: \.self) { Text(catalog.title($0)).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .controlSize(.large)
                            .fixedSize()
                        }
                        .scrollIndicators(.hidden)
                        SearchField(prompt: "\(catalog.label(scope)) 레포 검색", text: $query)
                    }
                    .textCase(nil)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 14, trailing: 0))
                } footer: {
                    Text("☆ 를 눌러 즐겨찾기에 추가해요 · 목록에 표시할 레포는 GitHub 화면의 칩에서 체크")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .titleCapsule("레포 즐겨찾기")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } } }
        }
        .presentationDragIndicator(.visible)
    }
}

private struct SearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.done)
                .foregroundStyle(Color.primary)
            if !text.isEmpty {
                Button("입력 지우기", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(.tap(in: .circle)).foregroundStyle(.secondary).touchTarget()
            }
        }
        .font(.body)
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(.primary.opacity(0.06), in: .capsule)
    }
}
