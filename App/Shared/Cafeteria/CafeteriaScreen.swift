import MeowCore
import SwiftUI

/// C-01 구내 식당.
struct CafeteriaScreen: View {
    let app: AppModel
    @State private var width: CGFloat = 1000

    private var model: CafeteriaModel { app.cafeteria }
    /// 다시 동기화하면 실패한 사진도 다시 받는다.
    private var attempt: AnyHashable { model.lastSync?.at }

    var body: some View {
        Page(app: app, screen: .cafeteria) {
            WeekBar(monday: model.monday, show: model.show, showThisWeek: model.showThisWeek)
            if let week = model.week {
                #if os(macOS)
                let layout = width >= 760 ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
                layout {
                    menu(week)
                    dayColumn(week).frame(width: width >= 760 ? 320 : nil)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                #else
                menu(week)
                dayColumn(week)
                #endif
            } else if model.isLoading {
                LoadingArea(text: "메뉴를 불러오는 중…")
            } else if let error = model.error {
                FailureArea(title: "메뉴를 불러오지 못했어요", message: error, retry: model.syncIfIdle)
            }
        }
        .onAppear(perform: model.loadIfNeeded)
        #if os(macOS)
        .onKeys { event in
            guard app.lightbox == nil, event.isPlain, !event.isTyping else { return false }
            switch event.keyCode {
            case Key.left: withAnimation(.snappy) { model.dayIndex = max(model.dayIndex - 1, 0) }
            case Key.right: withAnimation(.snappy) { model.dayIndex = min(model.dayIndex + 1, 4) }
            default: return false
            }
            return true
        }
        #endif
    }

    private func menu(_ week: CafeteriaWeek) -> some View {
        MenuCard(menu: week.menu, attempt: attempt) { app.lightbox = .menu($0, monday: model.monday) }
    }

    private func dayColumn(_ week: CafeteriaWeek) -> some View {
        StickyColumn {
            DayTabs(selection: Binding(get: { model.dayIndex }, set: { model.dayIndex = $0 }))
        } content: {
            let day = week.days[model.dayIndex]
            DayCard(day: day, today: model.today, attempt: attempt) { app.lightbox = .lunch(day, index: $0) }
        }
    }
}

/// 주간 메뉴표.
private struct MenuCard: View {
    let menu: WeeklyMenu?
    let attempt: AnyHashable
    let open: (WeeklyMenu) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                let title = Text("주간 메뉴표").font(Metric.rowTitle)
                let note = menu.map { menu in
                    Text("\(menu.label.map { "\($0) · " } ?? "")\(MeowTime.posted(menu.publishedAt)) 게시").font(Metric.meta).foregroundStyle(.secondary)
                }
                #if os(macOS)
                title
                note
                #else
                VStack(alignment: .leading, spacing: 2) { title; note }
                #endif
                Spacer(minLength: 8)
                OpenOriginal(url: menu?.url)
            }
            if let menu, let photo = menu.photo {
                Button { open(menu) } label: {
                    CardPhoto(url: photo.original, previews: [photo.large, photo.medium], label: "주간 메뉴표", attempt: attempt)
                        .aspectRatio(photo.aspectRatio ?? 1.4, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 8))
                }
                .buttonStyle(.tap(in: .rect(cornerRadius: 8)))
            } else {
                Notice(text: menu == nil ? "아직 이번 주 메뉴표가 안 올라왔어요" : "메뉴표 이미지가 없어요")
            }
        }
        .panel()
        .frame(maxWidth: .infinity)
    }
}

/// 사진 · 메뉴 대신 나오는 회색 상자.
private struct Notice: View {
    let text: String
    var tint = Color.primary

    var body: some View {
        Text(text).font(Metric.body.weight(tint == .primary ? .regular : .semibold)).foregroundStyle(tint == .primary ? .secondary : tint)
            .multilineTextAlignment(.center).padding(16)
            .frame(maxWidth: .infinity, minHeight: 72).background(tint.opacity(tint == .primary ? 0.04 : 0.08), in: .rect(cornerRadius: 8))
    }
}

/// 요일 하루의 중식.
private struct DayCard: View {
    let day: CafeteriaDay
    let today: Day
    let attempt: AnyHashable
    let open: (Int) -> Void

    #if os(macOS)
    private let radius: CGFloat = 12
    #else
    private let radius: CGFloat = 22
    #endif

    private var isToday: Bool { day.date == today }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(day.title).font(Metric.rowTitle)
                Spacer()
                if isToday { Text("오늘").font(Metric.chip) }
            }
            .foregroundStyle(isToday ? .blue : .primary)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)

            if let lunch = day.lunch {
                photos(lunch.photos)
                if !lunch.menu.isEmpty { Text(lunch.menu).font(Metric.body).textSelection(.enabled) }
                Text("\(MeowTime.clock(lunch.publishedAt)) 게시\(lunch.photos.isEmpty ? "" : " · 사진을 누르면 크게 볼 수 있어요")")
                    .font(Metric.meta).foregroundStyle(.secondary)
            } else if day.isHoliday {
                Notice(text: "운영 없음\(day.holidayName.map { " · \($0)" } ?? "")", tint: .red)
            } else if isToday {
                VStack(spacing: 6) {
                    Image(systemName: "clock").font(.system(size: 22)).accessibilityHidden(true)
                    Text("11:20쯤 올라와요").fontWeight(.semibold)
                    Text("올라오면 자동으로 보여드려요").font(Metric.meta).foregroundStyle(.secondary)
                }
                .font(Metric.body).foregroundStyle(.blue)
                .frame(maxWidth: .infinity).padding(.vertical, 20)
                .background(Color.blue.opacity(0.08), in: .rect(cornerRadius: 8))
            } else {
                Notice(text: day.date > today ? "아직 안 올라왔어요" : "게시물이 없어요")
            }
        }
        .panel()
        .overlay { if isToday { RoundedRectangle(cornerRadius: radius).strokeBorder(.blue, lineWidth: 1.5) } }
    }

    @ViewBuilder private func photos(_ photos: [CafeteriaPhoto]) -> some View {
        if let first = photos.first {
            thumbnail(first.large, previews: [first.medium], index: 0).aspectRatio(4 / 3, contentMode: .fit)
        }
        if photos.count > 1 {
            HStack(spacing: 8) {
                ForEach(Array(photos.enumerated().dropFirst()), id: \.offset) { index, photo in
                    thumbnail(photo.medium, previews: [], index: index).frame(height: 48)
                }
            }
        }
    }

    private func thumbnail(_ url: String, previews: [String], index: Int) -> some View {
        Button { open(index) } label: {
            CardPhoto(url: url, previews: previews, label: "중식 사진", attempt: attempt).clipShape(.rect(cornerRadius: 8)).contentShape(.rect)
        }
        .buttonStyle(.tap(in: .rect(cornerRadius: 8)))
        // 요일을 바꾸면 이전 사진이 남아 보이지 않게 새로 만든다.
        .id(url)
    }
}

/// C-06 유리 요일 탭.
private struct DayTabs: View {
    @Binding var selection: Int
    @Namespace private var namespace

    #if os(macOS)
    private let height: CGFloat = 34
    #else
    private let height: CGFloat = 44
    #endif

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(["월", "화", "수", "목", "금"].enumerated()), id: \.offset) { index, name in
                let isSelected = index == selection
                Button { withAnimation(.spring(duration: 0.35, bounce: 0.25)) { selection = index } } label: {
                    Text(name).font(Metric.body.weight(isSelected ? .semibold : .regular)).foregroundStyle(isSelected ? .blue : .primary)
                        .frame(maxWidth: .infinity, minHeight: height - 6)
                        .background {
                            if isSelected { Capsule().fill(.black.opacity(0.09)).matchedGeometryEffect(id: "selection", in: namespace) }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.tap(in: .capsule))
                .accessibilityLabel("\(name)요일")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
    }
}

/// 스크롤하면 `header` 가 화면 위쪽에 붙고, 열이 끝나면 함께 밀려 올라간다.
private struct StickyColumn<Header: View, Content: View>: View {
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    @State private var columnHeight: CGFloat = 0

    #if os(macOS)
    private static var top: CGFloat { 16 }
    #else
    private static var top: CGFloat { 8 }
    #endif

    var body: some View {
        VStack(spacing: 12) {
            header.visualEffect { [columnHeight, top = Self.top] view, proxy in
                view.offset(y: min(max(top - proxy.frame(in: .scrollView).minY, 0), max(columnHeight - proxy.size.height, 0)))
            }
            .zIndex(1)
            content
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { columnHeight = $0 }
    }
}
