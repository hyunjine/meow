import MeowCore
import SwiftUI

/// 크게 보기 대상.
enum Lightbox: Equatable {
    case lunch(CafeteriaDay, index: Int)
    case menu(WeeklyMenu, monday: Day)
}

/// 비율을 지키며 `max` 안에서 가장 크게. 남는 자리를 차지하지 않아 바로 아래에 글을 붙일 수 있다.
private struct FitBox: Layout {
    let ratio: Double
    let max: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(proposal.width ?? max.width, max.width), height = min(proposal.height ?? max.height, max.height)
        let fitted = min(width, height * ratio)
        return CGSize(width: fitted, height: fitted / ratio)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

/// C-07 · C-08 어두운 전체 화면. 중식 사진은 넘기고, 메뉴표는 확대한다.
struct LightboxView: View {
    let target: Lightbox
    let change: (Lightbox) -> Void
    let close: () -> Void
    @State private var zoom = Zoom()
    /// 화면 안에서 확대 전 이미지가 있는 자리.
    @State private var imageFrame = CGRect.zero
    @State private var pinch: CGFloat = 1
    @State private var isPinching = false
    /// 1배에서 끌고 있는 거리.
    @State private var drag = CGSize.zero
    @State private var panStart: CGSize?
    @State private var attempt = 0
    @Environment(\.openURL) private var openURL

    private nonisolated static let space = "lightbox"

    var body: some View {
        if let photo {
            ZStack {
                Self.scrim.opacity(Self.dim)
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                VStack(spacing: 14) {
                    image(photo)
                    footer
                }
                .padding(.horizontal, sideMargin).padding(.vertical, verticalMargin)
                if photos.count > 1 { arrows }
                topBar(photo).frame(maxHeight: .infinity, alignment: .top)
            }
            .foregroundStyle(.white)
            .coordinateSpace(.named(Self.space))
            // 손가락이 이미지 밖에 걸쳐도 되게 전체 화면에서 받는다.
            .simultaneousGesture(dragGesture)
            .simultaneousGesture(pinchGesture, isEnabled: isMenu)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, close)
            #if os(macOS)
            .onKeys(handle)
            .onScrollWheel { event, point in
                guard isMenu, event.scrollingDeltaY != 0 else { return }
                // 휠은 한 칸에 12%, 트랙패드는 같은 비율을 잘게 나눈다.
                let steps = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 10 : event.scrollingDeltaY > 0 ? 1 : -1
                zoom.magnify(by: pow(1.12, steps), around: relative(point))
            }
            #endif
        }
    }

    // MARK: 내용

    private var isMenu: Bool { if case .menu = target { true } else { false } }

    private var photos: [CafeteriaPhoto] {
        switch target {
        case .lunch(let day, _): day.lunch?.photos ?? []
        case .menu(let menu, _): [menu.photo].compactMap(\.self)
        }
    }

    private var index: Int { if case .lunch(_, let index) = target { min(index, photos.count - 1) } else { 0 } }
    private var photo: CafeteriaPhoto? { photos.indices.contains(index) ? photos[index] : nil }

    private var title: String { if case .lunch(let day, _) = target { day.title } else { "주간 메뉴표" } }

    private var subtitle: String {
        switch target {
        case .lunch(let day, _): day.lunch?.menu ?? ""
        case .menu(let menu, let monday): [menu.label, monday.workWeekLabel].compactMap(\.self).joined(separator: " · ")
        }
    }

    private var guide: String {
        #if os(macOS)
        isMenu ? "Esc 로 닫기 · 스크롤/핀치로 확대" : photos.count > 1 ? "← → 로 넘기기 · Esc 로 닫기" : "Esc 로 닫기"
        #else
        isMenu ? "바깥을 눌러 닫기 · 핀치로 확대" : photos.count > 1 ? "‹ › 로 넘기기 · 바깥을 눌러 닫기" : "바깥을 눌러 닫기"
        #endif
    }

    #if os(macOS)
    private let sideMargin: CGFloat = 96, verticalMargin: CGFloat = 88
    #else
    private let sideMargin: CGFloat = 8, verticalMargin: CGFloat = 72
    #endif

    // MARK: 부품

    private func image(_ photo: CafeteriaPhoto) -> some View {
        FitBox(ratio: photo.aspectRatio ?? (isMenu ? 1.4 : 4 / 3), max: CGSize(width: 1100, height: 660)) {
            PhotoLoader(url: photo.original, previews: [photo.large, photo.medium], attempt: attempt) { phase in
                ZStack {
                    switch phase {
                    case .loaded(let image): image.resizable()
                    case .loading(let preview):
                        if let preview { preview.resizable().opacity(0.5) } else { Color.white.opacity(0.12) }
                        VStack(spacing: 10) {
                            ProgressView().tint(.white).environment(\.colorScheme, .dark)
                            Text(isMenu ? "메뉴표를 불러오는 중…" : "사진을 불러오는 중…").font(Metric.body)
                        }
                    case .failed:
                        Color.white.opacity(0.12)
                        VStack(spacing: 12) {
                            Text("이미지를 불러오지 못했어요").font(Metric.body)
                            Button("다시 시도") { attempt += 1 }.primaryButton()
                        }
                    }
                }
            }
            // 사진을 넘기면 받던 상태를 버리고 새로 시작한다.
            .id(photo.id)
        }
        .clipShape(.rect(cornerRadius: 10))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { imageFrame = $0 }
        .scaleEffect(zoom.scale)
        .offset(zoom.isZoomed ? zoom.offset : drag)
        // 사진 위를 눌러도 닫히지 않는다. 메뉴표는 두 번 누르면 원래 크기로.
        .onTapGesture(count: isMenu ? 2 : 1) { if isMenu { withAnimation(.snappy) { zoom = Zoom() } } }
        .accessibilityLabel(isMenu ? "주간 메뉴표" : "중식 사진")
    }

    private var footer: some View {
        VStack(spacing: 6) {
            if photos.count > 1 { Text("\(index + 1) / \(photos.count)").font(Metric.body.weight(.semibold)) }
            Text(guide).font(Metric.meta).foregroundStyle(.white.opacity(0.6))
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Self.scrim.opacity(zoom.isZoomed ? 0.8 : 0), in: .capsule)
        .allowsHitTesting(false)
    }

    #if os(macOS)
    private static let dim = 0.93
    #else
    private static let dim = 0.97
    #endif
    private static let scrim = Color(hex: 0x0B0D1F)

    private func topBar(_ photo: CafeteriaPhoto) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .bold)).accessibilityAddTraits(.isHeader)
                if !subtitle.isEmpty { Text(subtitle).font(Metric.meta).foregroundStyle(.white.opacity(0.7)) }
            }
            .lineLimit(1)
            .textSelection(.enabled)
            Spacer(minLength: 12)
            Button { if let url = URL(string: photo.original) { openURL(url) } } label: {
                Text("원본 보기 ↗").font(Metric.body.weight(.semibold)).padding(.horizontal, 14).frame(height: buttonSize).background(.white.opacity(0.16), in: .capsule)
            }
            .buttonStyle(.tap(in: .capsule)).fixedSize()
            circle("xmark", "닫기", size: buttonSize, close)
        }
        #if os(macOS)
        // 창 버튼 오른쪽에서 시작한다.
        .padding(.leading, 104).padding(.trailing, 28).padding(.top, 18).padding(.bottom, 14)
        #else
        .padding(.horizontal, 16).padding(.vertical, 8)
        #endif
        // 확대한 흰 메뉴표가 뒤로 지나가도 글자가 읽히게 한다.
        .background(Self.scrim.opacity(zoom.isZoomed ? 0.8 : 0))
    }

    #if os(macOS)
    private let buttonSize: CGFloat = 32
    #else
    private let buttonSize: CGFloat = 36
    #endif

    private var arrows: some View {
        HStack {
            circle("chevron.left", "이전 사진", size: 48) { go(-1) }
            Spacer()
            circle("chevron.right", "다음 사진", size: 48) { go(1) }
        }
        #if os(macOS)
        .padding(.horizontal, 28)
        #else
        .padding(.horizontal, 12)
        #endif
    }

    private func circle(_ symbol: String, _ label: String, size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.36, weight: .semibold))
                .frame(width: size, height: size).background(.white.opacity(0.16), in: .circle).touchTarget()
        }
        .buttonStyle(.tap(in: .circle)).accessibilityLabel(label)
    }

    // MARK: 동작

    /// 끝에서 처음으로 돈다.
    private func go(_ step: Int) {
        guard case .lunch(let day, _) = target, photos.count > 1 else { return }
        change(.lunch(day, index: (index + step + photos.count) % photos.count))
    }

    private func relative(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - imageFrame.midX, y: point.y - imageFrame.midY) }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                isPinching = true
                zoom.magnify(by: value.magnification / pinch, around: relative(value.startLocation))
                pinch = value.magnification
            }
            .onEnded { _ in
                pinch = 1
                isPinching = false
                panStart = nil
            }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                if zoom.isZoomed {
                    // 핀치하는 동안에는 확대가 위치를 정한다. 끝나면 그 자리에서 이어 끈다.
                    guard !isPinching else { return }
                    let start = panStart ?? CGSize(width: zoom.offset.width - value.translation.width, height: zoom.offset.height - value.translation.height)
                    panStart = start
                    zoom.offset = CGSize(width: start.width + value.translation.width, height: start.height + value.translation.height)
                } else {
                    #if os(iOS)
                    guard !isPinching else { return drag = .zero }
                    let isVertical = abs(value.translation.height) > abs(value.translation.width)
                    drag = isVertical ? CGSize(width: 0, height: max(value.translation.height, 0)) : photos.count > 1 ? CGSize(width: value.translation.width, height: 0) : .zero
                    #endif
                }
            }
            .onEnded { value in
                panStart = nil
                #if os(iOS)
                guard !zoom.isZoomed, !isPinching else { return drag = .zero }
                if drag.height > 100 { return close() }
                if abs(drag.width) > 60 { go(drag.width < 0 ? 1 : -1) }
                withAnimation(.snappy) { drag = .zero }
                #endif
            }
    }

    #if os(macOS)
    private func handle(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case Key.escape: close()
        case Key.left: go(-1)
        case Key.right: go(1)
        // 뒤에 있는 화면의 단축키가 눌리지 않게 막는다. 복사(⌘C) · 종료(⌘Q) 는 그대로 둔다.
        default: return event.isPlain
        }
        return true
    }
    #endif
}
