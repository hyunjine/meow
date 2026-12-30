import MeowCore
import SwiftUI

/// S-01 출근.
struct ScheduleScreen: View {
    let app: AppModel
    @State private var needsPermission = false

    private var model: ScheduleModel { app.schedule }

    var body: some View {
        Page(app: app, screen: .attendance) {
            if app.microsoft.isConnected {
                WeekBar(monday: model.monday, show: model.show, showThisWeek: model.showThisWeek) {
                    Button("Outlook 일정 ↗") { Task { needsPermission = await OutlookCalendar.open() == .needsPermission || needsPermission } }
                }
                if needsPermission {
                    Text("일정 탭으로 바로 가려면 시스템 설정 › 개인정보 보호 및 보안 › 손쉬운 사용에서 Meow 를 허용해 주세요")
                        .font(Metric.meta).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
                }
                content
            } else {
                ConnectMicrosoft(app: app, symbol: "calendar", title: "Microsoft 계정을 연결하면 TeamAIVN 캘린더에서 이번 주 부재자를 보여 드려요")
            }
        }
        .onAppear(perform: model.loadIfNeeded)
    }

    @ViewBuilder private var content: some View {
        switch model.content {
        case nil, .loading: LoadingArea(text: "일정을 불러오는 중…")
        case .calendarNotFound:
            StateMessage(symbol: "calendar", title: "'\(ScheduleClient.calendarName)' 캘린더를 찾지 못했어요",
                         message: "Outlook 에서 \(ScheduleClient.calendarName) 공용 캘린더를 내 캘린더 목록에 추가한 뒤 동기화해 주세요")
        case .failed(let message): FailureArea(title: "일정을 불러오지 못했어요", message: message, retry: model.syncIfIdle)
        case .loaded(let week):
            #if os(macOS)
            HStack(alignment: .top, spacing: 12) { columns(week) }.fixedSize(horizontal: false, vertical: true)
            #else
            VStack(spacing: 14) { columns(week) }
            #endif
        }
    }

    private func columns(_ week: ScheduleWeek) -> some View {
        ForEach(model.monday.workWeek) { day in
            DayColumn(day: day, absences: week.days[day] ?? [], people: week.people(on: day), isToday: day == model.today)
        }
    }
}

private struct DayColumn: View {
    let day: Day
    let absences: [Absence]
    let people: Int
    let isToday: Bool

    #if os(macOS)
    private let radius: CGFloat = 12, headerRadius: CGFloat = 6, minHeight: CGFloat = 420
    #else
    private let radius: CGFloat = 22, headerRadius: CGFloat = 8, minHeight: CGFloat = 0
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 칸이 좁으면 날짜를 자르지 않고 "오늘" · 인원 순으로 뺀다. 오늘은 파란 바탕, 인원은 아래 카드로도 안다.
            ViewThatFits(in: .horizontal) {
                header(showsToday: isToday)
                header(showsToday: false)
                header(showsToday: false, showsCount: false)
            }
            .font(Metric.body)
            .lineLimit(1)
            .foregroundStyle(isToday ? .white : .primary)
            .padding(.horizontal, isToday ? 8 : 2).padding(.vertical, isToday ? 7 : 2)
            .background(isToday ? .blue : .clear, in: .rect(cornerRadius: headerRadius))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(headerLabel)
            .accessibilityAddTraits(.isHeader)

            if absences.isEmpty {
                Text("모두 출근").font(Metric.body).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 12)
            } else {
                ForEach(absences, id: \.self, content: AbsenceCard.init)
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .topLeading)
        .background(.white, in: .rect(cornerRadius: radius))
        .overlay {
            if isToday {
                RoundedRectangle(cornerRadius: radius).strokeBorder(.blue, lineWidth: 2)
            } else {
                #if os(macOS)
                RoundedRectangle(cornerRadius: radius).strokeBorder(Color.hairline)
                #endif
            }
        }
    }

    private var headerLabel: String {
        "\(day.weekdayName) \(day.short)" + (isToday ? ", 오늘" : "") + (people > 0 ? ", \(people)명" : "")
    }

    private func header(showsToday: Bool, showsCount: Bool = true) -> some View {
        HStack(spacing: 5) {
            Text(day.weekdayName).fontWeight(.bold)
            Text(day.short).foregroundStyle(isToday ? .white : .secondary)
            if showsToday {
                Text("오늘").font(Metric.chip).foregroundStyle(.blue).padding(.horizontal, 6).padding(.vertical, 2).background(.white, in: .capsule)
            }
            Spacer(minLength: 0)
            if showsCount, people > 0 { Text("\(people)명").fontWeight(.medium).foregroundStyle(isToday ? .white : .secondary) }
        }
    }
}

private struct AbsenceCard: View {
    let absence: Absence

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(absence.kind.label).font(Metric.chip).foregroundStyle(absence.kind.tint.text)
            Text(absence.displayName).font(Metric.body.weight(.semibold))
            if let note = absence.note { Text(note).font(Metric.meta).foregroundStyle(.secondary) }
        }
        .textSelection(.enabled)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(absence.kind.tint.fill.opacity(0.12), in: .rect(cornerRadius: 8))
    }
}
