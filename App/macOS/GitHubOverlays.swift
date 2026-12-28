import MeowCore
import SwiftUI

/// GitHub 화면이 창 전체에 띄우는 덧창들.
struct GitHubOverlays: View {
    let app: AppModel
    @Bindable var session: GitHubSession
    @State private var draft: MergeDraft?

    var body: some View {
        ZStack {
            if let item = session.openItem {
                WindowOverlay(close: { session.openID = nil }) { DetailPanel(session: session, item: item) { draft = MergeDraft(item: item, controller: session.merge) } }
                    .onKeys(handleDetail)
            }
            if let draft, session.openID == draft.item.id {
                WindowOverlay(close: { self.draft = nil }) { MergePanel(draft: draft) { self.draft = nil } }
            }
            if session.isManagingRepos {
                WindowOverlay(close: { session.isManagingRepos = false }) {
                    RepoManager(catalog: RepoCatalog(dashboard: session.dashboard, org: app.settings.org)) { session.isManagingRepos = false }
                }
            }
        }
        .onChange(of: session.openID) { draft = nil }
    }

    private func handleDetail(_ event: NSEvent) -> Bool {
        guard draft == nil, event.isPlain, !event.isTyping else { return false }
        switch event.keyCode {
        case Key.left, Key.up: session.move(-1)
        case Key.right, Key.down: session.move(1)
        default: return false
        }
        return true
    }
}

private struct DetailPanel: View {
    let session: GitHubSession
    let item: ListItem
    let confirmMerge: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ChipView(Chip(item.repo, item.repoTint), maxWidth: 220)
                ItemMeta(item: item, showsAuthor: true).textSelection(.enabled)
                Spacer()
                Button { if let url = URL(string: item.url) { openURL(url) } } label: {
                    HStack(spacing: 4) {
                        Text("원본 보기")
                        Image(systemName: "arrow.up.right")
                    }
                }
                CloseButton { session.openID = nil }
            }
            DetailContent(session: session, item: item)
            if item.canMerge { MergeBar(session: session, item: item, confirm: confirmMerge) }
        }
        .padding(.horizontal, 25)
        .padding(.vertical, 21)
        .frame(width: 760)
        .frame(minHeight: 360, maxHeight: .infinity)
    }
}

private struct MergePanel: View {
    @Bindable var draft: MergeDraft
    let close: () -> Void
    @FocusState private var titleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("PR #\(draft.item.number) 머지").font(.system(size: 15, weight: .bold))
                Text(draft.item.title).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
            }
            HStack(spacing: 10) {
                Text("머지 방식").fontWeight(.medium)
                Picker("머지 방식", selection: Binding(get: { draft.method }, set: { draft.choose($0) })) {
                    ForEach(draft.methods, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            if draft.method == .rebase {
                Text("Rebase 는 커밋을 그대로 옮겨서 메시지를 바꿀 수 없어요")
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.primary.opacity(0.04), in: .rect(cornerRadius: 8))
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("커밋 제목").fontWeight(.medium)
                    TextField("커밋 제목을 입력해 주세요", text: $draft.title).textFieldStyle(.roundedBorder).focused($titleFocused)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("커밋 내용").fontWeight(.medium)
                    TextEditor(text: $draft.message)
                        .font(Metric.code)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .frame(height: 150)
                        .overlay(alignment: .topLeading) {
                            if draft.message.isEmpty { Text("선택 사항").foregroundStyle(.tertiary).padding(.leading, 11).padding(.top, 6).allowsHitTesting(false) }
                        }
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.2)) }
                }
            }
            HStack(spacing: 8) {
                Text("⌘Enter 머지 · Esc 닫기").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("취소", action: close)
                Button { submit() } label: {
                    Text("\(draft.method.label) 머지").fontWeight(.medium)
                        .foregroundStyle(draft.canSubmit ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .padding(.horizontal, 14).frame(height: 24)
                        .background(draft.canSubmit ? AnyShapeStyle(Color.mergeGreen) : AnyShapeStyle(.primary.opacity(0.1)), in: .rect(cornerRadius: 6))
                }
                .buttonStyle(.tap(in: .rect(cornerRadius: 6), cover: Cover.filled))
                .disabled(!draft.canSubmit)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 25)
        .padding(.vertical, 22)
        .frame(width: 560)
        .onAppear { titleFocused = true }
        .onKeys { event in
            guard event.keyCode == Key.enter, event.modifierFlags.contains(.command) else { return false }
            submit()
            return true
        }
    }

    private func submit() {
        guard draft.canSubmit else { return }
        draft.submit()
        close()
    }
}

private struct RepoManager: View {
    let catalog: RepoCatalog
    let close: () -> Void
    @State private var scope = RepoCatalog.Scope.favorites
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("레포 즐겨찾기").font(.system(size: 15, weight: .bold))
                Spacer()
                CloseButton(action: close)
            }
            Picker("범위", selection: $scope) {
                ForEach(catalog.scopes, id: \.self) { Text(catalog.title($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("\(catalog.label(scope)) 레포 검색", text: $query).textFieldStyle(.plain).focused($searchFocused)
                if !query.isEmpty {
                    Button("입력 지우기", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly).buttonStyle(.tap(in: .circle)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .overlay { Capsule().strokeBorder(searchFocused ? .blue.opacity(0.6) : .hairline) }
            list.frame(height: 330)
            HStack {
                Text("별을 누르면 즐겨찾기에 추가돼요 · 즐겨찾기한 레포만 알림이 와요").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("완료", action: close).buttonStyle(.borderedProminent)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 25)
        .padding(.vertical, 22)
        .frame(width: 580)
        .onAppear { searchFocused = true }
    }

    @ViewBuilder private var list: some View {
        if let repos = catalog.repos(scope, matching: query) {
            if repos.isEmpty {
                Text("조건에 맞는 레포가 없어요").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) { ForEach(repos, id: \.self) { RepoRow(catalog: catalog, repo: $0) } }
                }
            }
        } else {
            LoadingLabel(text: "레포 목록을 불러오는 중…").frame(maxHeight: .infinity)
        }
    }
}

private struct RepoRow: View {
    let catalog: RepoCatalog
    let repo: String

    var body: some View {
        let favorite = catalog.isFavorite(repo)
        Button { catalog.dashboard.toggleFavorite(repo) } label: {
            HStack(spacing: 8) {
                Text(repoShortName(repo)).fontWeight(.medium).lineLimit(1)
                ChipView(catalog.ownerChip(repo))
                Spacer()
                Image(systemName: favorite ? "star.fill" : "star").font(.system(size: 15)).foregroundStyle(favorite ? .yellow : .secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 37)
            .contentShape(.rect)
        }
        .buttonStyle(.tap(in: .rect(cornerRadius: 6)))
        .accessibilityLabel(repoShortName(repo))
        .accessibilityValue(favorite ? "즐겨찾기" : "")
        .accessibilityHint(favorite ? "즐겨찾기 해제" : "즐겨찾기")
    }
}
