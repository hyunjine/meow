import MeowCore
import SwiftUI

struct RootView: View {
    let app: AppModel
    /// 사이드바를 뺀 자리의 폭.
    @State private var detailWidth: CGFloat = 1200

    var body: some View {
        ZStack {
            if app.github == nil {
                ContentUnavailableView {
                    Label("GitHub PAT 이 필요해요", systemImage: "key")
                } description: {
                    Text("repo · read:org 권한이 있는 GitHub 토큰을 설정에서 넣어 주세요.")
                } actions: {
                    SettingsLink { Text("설정 열기") }.buttonStyle(.borderedProminent)
                }
                .titleBarGestures()
            } else {
                HStack(spacing: 0) {
                    Sidebar(app: app).frame(width: Metric.sidebarWidth)
                    VStack(spacing: 0) {
                        Toolbar(app: app)
                        page.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .background(.white)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { detailWidth = $0 }
                    .environment(\.pageInset, PageColumn.inset(in: detailWidth))
                }
            }
            if let session = app.github { GitHubOverlays(app: app, session: session) }
            if let target = app.lightbox {
                LightboxView(target: target) { app.lightbox = $0 } close: { app.lightbox = nil }.transition(.opacity)
            }
        }
        .font(Metric.body)
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.15), value: app.lightbox == nil)
        .environment(\.cafeteriaPhotos, app.cafeteriaPhotos)
        .environment(\.imageLoader, app.github?.images ?? ImageLoader(token: nil))
    }

    @ViewBuilder private var page: some View {
        switch app.screen {
        case .github: if let session = app.github { GitHubScreen(session: session) }
        case .attendance: ScheduleScreen(app: app)
        case .weeklyReport: WeeklyScreen(app: app)
        case .cafeteria: CafeteriaScreen(app: app)
        }
    }
}

/// N-01 사이드바. 이동만 맡는다 (개수 · 상태를 넣지 않는다).
private struct Sidebar: View {
    let app: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(.appLogo).resizable().frame(width: 28, height: 28)
                Text("Meow").font(.system(size: 16, weight: .semibold))
            }
            .padding(.horizontal, 8)
            .padding(.top, 58)
            .padding(.bottom, 14)

            ForEach(Screen.allCases) { screen in
                let selected = app.screen == screen
                Button { app.open(screen) } label: {
                    HStack(spacing: 6) {
                        screen.icon.foregroundStyle(.blue).frame(width: 20)
                        Text(screen.label).fontWeight(selected ? .semibold : .regular)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 34)
                    .background(selected ? Color.primary.opacity(0.08) : .clear, in: .rect(cornerRadius: 8))
                    .contentShape(.rect)
                }
                .buttonStyle(.tap(in: .rect(cornerRadius: 8)))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }

            Spacer()

            HStack(spacing: 8) {
                if let viewer = app.github?.dashboard.snapshot?.viewer {
                    Avatar(login: viewer.login, url: viewer.avatarURL, size: 28)
                    Text(viewer.login).fontWeight(.medium).lineLimit(1)
                }
                Spacer()
                SettingsLink { Image(systemName: "gearshape").frame(width: 24, height: 24).contentShape(.rect) }
                    .buttonStyle(.tap(in: .rect(cornerRadius: 6)))
                    .foregroundStyle(.secondary)
                    .help("설정")
                    .accessibilityLabel("설정")
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 12)
        }
        .font(.system(size: 15))
        .padding(.horizontal, 10)
        .background(alignment: .top) { Color.clear.frame(height: 52).titleBarGestures() }
        .background(Color(hex: 0xF1F1F1).gesture(WindowDragGesture()))
    }
}

/// 화면 네 개가 함께 쓰는 도구 막대.
private struct Toolbar: View {
    let app: AppModel
    @Environment(\.pageInset) private var inset

    var body: some View {
        // 제목 줄은 화면마다 같은 자리에 둔다. 부제는 그 아래에 붙고, 없는 화면도 자리는 남긴다.
        VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 14) {
            Text(app.screen.title).font(.system(size: 26, weight: .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
            Spacer()
            if let state = app.syncState(app.screen) {
                HStack(spacing: 8) {
                    Circle().fill(state.isHealthy ? .green : .orange).frame(width: 7, height: 7)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(state.label).foregroundStyle(.secondary)
                        Text(state.value).fontWeight(.semibold)
                    }
                    .font(.system(size: 13))
                }
                .accessibilityElement(children: .combine)
                .allowsHitTesting(false)
                Button { app.sync(app.screen) } label: {
                    ZStack {
                        Label("동기화", systemImage: "arrow.clockwise").opacity(state.isLoading ? 0 : 1)
                        if state.isLoading { ProgressView().controlSize(.small).tint(.white) }
                    }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(.blue, in: .rect(cornerRadius: 6))
                }
                .buttonStyle(.tap(in: .rect(cornerRadius: 6), cover: Cover.filled))
                .disabled(state.isLoading || !state.canSync)
                .opacity(state.canSync ? 1 : 0.45)
                .accessibilityLabel(state.isLoading ? "동기화 중" : "동기화")
            }
        }
        .frame(height: 34)
            Text(app.screen.subtitle ?? " ").font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1).frame(height: 18)
                .allowsHitTesting(false).accessibilityHidden(app.screen.subtitle == nil)
        }
        .padding(.horizontal, inset)
        // 위쪽 빈 띠도 창을 끄는 자리다.
        .padding(.top, 76)
        .background(Color.white.titleBarGestures())
    }
}
