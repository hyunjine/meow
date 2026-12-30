import MeowCore
import SwiftUI

extension EnvironmentValues {
    /// 본문 좌우 여백. 맥은 창 크기에 따라 본문 기둥을 가운데 두느라 달라진다.
    @Entry var pageInset = Metric.pageMargin
}

/// 화면 하나의 스크롤 영역. 아이폰은 맨 위에 부제 · 동기화 상태를 두고 당겨서 새로고침한다 (맥은 도구 막대가 맡는다).
struct Page<Content: View>: View {
    let app: AppModel
    let screen: Screen
    /// 입력하는 동안에는 키보드를 내리려고 끌어도 새로고침하지 않는다.
    var isPullPaused = false
    @ViewBuilder let content: Content
    @Environment(\.pageInset) private var inset

    var body: some View {
        #if os(macOS)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .padding(.horizontal, inset).padding(.top, 16).padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        #else
        let state = app.syncState(screen)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    if let subtitle = screen.subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
                    if let state { SyncStatusLine(state: state) }
                }
                content
            }
            .padding(.horizontal, Metric.pageMargin).padding(.vertical, 8)
        }
        .modifier(PullToRefresh(isEnabled: app.canPull(screen)) {
            guard !isPullPaused, app.syncState(screen)?.canSync == true else { return }
            app.sync(screen)
            await app.waitForSync(screen)
        })
        .background(Color(.systemGroupedBackground))
        #endif
    }
}

#if os(iOS)
private struct PullToRefresh: ViewModifier {
    let isEnabled: Bool
    let action: @MainActor () async -> Void
    func body(content: Content) -> some View {
        if isEnabled { content.refreshable { await action() } } else { content }
    }
}
#endif

/// ‹ 12/21 – 12/25 W52 › … 이번 주.
struct WeekBar<Extra: View>: View {
    let monday: Day
    let show: (Day) -> Void
    let showThisWeek: () -> Void
    @ViewBuilder var extra: Extra

    var body: some View {
        #if os(macOS)
        HStack(spacing: 8) {
            range
            Spacer()
            thisWeek
            extra.secondaryButton()
        }
        #else
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                range
                Spacer(minLength: 0)
                thisWeek
            }
            extra.secondaryButton()
        }
        #endif
    }

    private var thisWeek: some View { Button("이번 주", action: showThisWeek).secondaryButton() }

    @ViewBuilder private var range: some View {
        arrow("이전 주", "chevron.left", -7)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(monday.workWeekLabel).font(.system(size: 17, weight: .bold))
            Text("W\(monday.isoWeek)").font(Metric.body).foregroundStyle(.secondary)
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine)
        arrow("다음 주", "chevron.right", 7)
    }

    private func arrow(_ label: String, _ symbol: String, _ days: Int) -> some View {
        Button(label, systemImage: symbol) { show(monday.adding(days)) }
            .labelStyle(.iconOnly).secondaryButton()
            #if os(iOS)
            .buttonBorderShape(.circle)
            #endif
    }
}

extension WeekBar where Extra == EmptyView {
    init(monday: Day, show: @escaping (Day) -> Void, showThisWeek: @escaping () -> Void) {
        self.init(monday: monday, show: show, showThisWeek: showThisWeek) { EmptyView() }
    }
}

extension View {
    /// 회색(맥) · 유리(아이폰) 보조 버튼.
    func secondaryButton() -> some View {
        #if os(macOS)
        font(.system(size: 13, weight: .medium)).buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 6)).controlSize(.large)
        #else
        font(.subheadline.weight(.semibold)).tint(.primary).buttonStyle(.glass).touchTarget()
        #endif
    }

    /// 파란 주 버튼.
    func primaryButton() -> some View {
        #if os(macOS)
        buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 6)).controlSize(.large)
        #else
        font(.body.weight(.semibold)).buttonStyle(.glassProminent)
        #endif
    }

    /// 내용을 담는 칸. 맥은 흰 바탕에 테두리, 아이폰은 흰 카드.
    func panel(padding: CGFloat = 16) -> some View {
        let radius: CGFloat = {
            #if os(macOS)
            12
            #else
            22
            #endif
        }()
        return self.padding(padding)
            .background(.white, in: .rect(cornerRadius: radius))
            #if os(macOS)
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Color.hairline) }
            #endif
    }
}

/// 진행 중이면 글자 앞에 스피너를 단다.
struct BusyButton: View {
    let title: String
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isBusy { ProgressView().controlSize(.small) }
                Text(title)
            }
        }
        .accessibilityLabel(isBusy ? "\(title), 진행 중" : title)
    }
}

/// 불러오는 중 · 비어 있음 · 실패. 내용이 들어갈 자리에 대신 나온다.
struct StateMessage<Actions: View>: View {
    let symbol: String
    let title: String
    var message: String?
    var isError = false
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(isError ? .red : .primary)
                if let message { Text(message).font(Metric.body).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.center)
            .textSelection(.enabled)
            actions
        }
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity)
        .stateArea()
    }
}

extension StateMessage where Actions == EmptyView {
    init(symbol: String, title: String, message: String? = nil) {
        self.init(symbol: symbol, title: title, message: message) { EmptyView() }
    }
}

extension View {
    fileprivate func stateArea() -> some View {
        #if os(macOS)
        frame(minHeight: 420)
        #else
        padding(.vertical, 12).panel()
        #endif
    }
}

struct LoadingArea: View {
    let text: String
    var body: some View { LoadingLabel(text: text).stateArea() }
}

/// 전체 실패: 빨간 제목 + 오류 원문 + 다시 시도.
struct FailureArea: View {
    let title: String
    let message: String
    let retry: () -> Void
    var body: some View {
        StateMessage(symbol: "exclamationmark.circle", title: title, message: message, isError: true) { Button("다시 시도", action: retry).primaryButton() }
    }
}

/// Microsoft 계정이 없을 때 화면 내용 대신 나온다. 출근 · 주간 보고가 함께 쓴다.
struct ConnectMicrosoft: View {
    let app: AppModel
    let symbol: String
    let title: String
    var message: String?

    var body: some View {
        let state = app.microsoft.state
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.system(size: 17, weight: .bold)).frame(maxWidth: 300)
            switch state {
            case .connecting: Text(Self.connectingGuide).font(Metric.body).foregroundStyle(.secondary)
            case .failed(let message): Text(message).font(Metric.body).foregroundStyle(.red).textSelection(.enabled)
            case .notConnected, .connected: if let message { Text(message).font(Metric.body).foregroundStyle(.secondary) }
            }
            if case .failed = state {
                Button("다시 시도", action: app.signIn).primaryButton()
            } else {
                BusyButton(title: "Microsoft 계정 연결", isBusy: state == .connecting, action: app.signIn).primaryButton().disabled(state == .connecting)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .stateArea()
    }

    static let connectingGuide: String = {
        #if os(macOS)
        "연결하는 중이에요 · 브라우저가 열리면 로그인을 마쳐 주세요"
        #else
        "연결하는 중이에요 · 열린 로그인 창에서 마쳐 주세요"
        #endif
    }()
}
