import AppKit
import SwiftUI

/// 창 전체를 덮는 덧창. 표준 시트와 달리 바깥을 누르거나 Esc 로 닫힌다.
struct WindowOverlay<Content: View>: View {
    let close: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.32).contentShape(.rect).onTapGesture(perform: close).accessibilityHidden(true)
            ColumnCenter(sidebar: Metric.sidebarWidth, margin: Metric.pageMargin) {
                content
                    .background { RoundedRectangle(cornerRadius: 16).fill(.white).shadow(color: .black.opacity(0.25), radius: 30, y: 12) }
                    // 안쪽 빈 곳을 눌러도 닫히지 않게 한다.
                    .contentShape(.rect)
                    .onTapGesture {}
                    .accessibilityAddTraits(.isModal)
                    .padding(.vertical, 60)
            }
        }
        .onKeys { event in
            guard event.keyCode == Key.escape else { return false }
            close()
            return true
        }
    }
}

/// 덧창을 본문 기둥과 같은 축(사이드바를 뺀 자리의 가운데)에 둔다. 그 자리에 안 들어가면 창 가운데.
private struct ColumnCenter: Layout {
    let sidebar: CGFloat
    let margin: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let room = bounds.width - sidebar
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(bounds.size))
            let fits = size.width + margin * 2 <= room
            let x = fits ? bounds.minX + sidebar + room / 2 : bounds.midX
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(bounds.size))
        }
    }
}

struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24).background(.primary.opacity(0.05), in: .circle).contentShape(.circle)
        }
        .buttonStyle(.tap(in: .circle))
        .accessibilityLabel("닫기")
    }
}

/// 자판 배열 · 한글 입력기와 상관없는 키 번호.
enum Key {
    static let j: UInt16 = 38, k: UInt16 = 40, r: UInt16 = 15
    static let up: UInt16 = 126, down: UInt16 = 125, left: UInt16 = 123, right: UInt16 = 124
    static let enter: UInt16 = 36, space: UInt16 = 49, escape: UInt16 = 53
    static let digits: [UInt16] = [18, 19, 20, 21, 23, 22]
}

extension View {
    /// 이 창의 키 입력을 먼저 받는다. 처리했으면 true. 나중에 뜬 화면이 먼저 받는다.
    func onKeys(_ handle: @escaping (NSEvent) -> Bool) -> some View { background(KeyCatcher(handle: handle)) }
}

private struct KeyCatcher: NSViewRepresentable {
    let handle: (NSEvent) -> Bool

    func makeNSView(context: Context) -> CatcherView { CatcherView() }
    func updateNSView(_ view: CatcherView, context: Context) { view.handle = handle }

    final class CatcherView: NSView {
        var handle: (NSEvent) -> Bool = { _ in false }
        /// 창에 붙은 순서. 마지막이 맨 위다.
        private static var stack: [CatcherView] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            Self.stack.removeAll { $0 === self }
            guard window != nil else { return }
            Self.stack.append(self)
            Self.install()
        }

        private static var installed = false
        private static func install() {
            guard !installed else { return }
            installed = true
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                for view in stack.reversed() where view.window === event.window && view.handle(event) { return nil }
                return event
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

extension View {
    /// 스크롤 휠 · 두 손가락 스크롤을 화면 왼쪽 위 기준 위치와 함께 받는다. 뒤의 스크롤 영역은 움직이지 않는다.
    func onScrollWheel(_ handle: @escaping (NSEvent, CGPoint) -> Void) -> some View { background(ScrollCatcher(handle: handle)) }
}

private struct ScrollCatcher: NSViewRepresentable {
    let handle: (NSEvent, CGPoint) -> Void

    func makeNSView(context: Context) -> CatcherView { CatcherView() }
    func updateNSView(_ view: CatcherView, context: Context) { view.handle = handle }

    final class CatcherView: NSView {
        var handle: (NSEvent, CGPoint) -> Void = { _, _ in }
        private var monitor: Any?
        override var isFlipped: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === window else { return event }
                handle(event, convert(event.locationInWindow, from: nil))
                return nil
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

extension View {
    /// 직접 그린 도구 막대를 맥 제목 막대처럼: 끌면 창을 옮기고, 두 번 누르면 시스템 설정에서 고른 동작(기본은 확대)을 한다.
    func titleBarGestures() -> some View {
        contentShape(.rect)
            .gesture(WindowDragGesture())
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "None": break
                case "Minimize": NSApp.keyWindow?.performMiniaturize(nil)
                default: NSApp.keyWindow?.performZoom(nil)
                }
            })
    }
}

extension NSEvent {
    /// 글자를 입력하는 중이면 단축키로 쓰지 않는다.
    @MainActor var isTyping: Bool { (window?.firstResponder as? NSTextView)?.isEditable == true }
    var isPlain: Bool { modifierFlags.isDisjoint(with: [.command, .option, .control]) }
}
