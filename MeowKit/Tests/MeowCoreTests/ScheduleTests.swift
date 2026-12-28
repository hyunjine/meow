import Foundation
import Testing
@testable import MeowCore

@Suite struct DayTests {
    @Test func calendarMath() {
        let day = Day(2026, 12, 28)!
        #expect(day.weekdayName == "월")
        #expect(day.isoWeek == 53)
        #expect(Day(2027, 1, 1)!.isoWeek == 53)
        #expect(Day(2027, 1, 4)!.isoWeek == 1)
        #expect(day.adding(5).description == "2027-01-02")
        #expect(day.workWeekLabel == "12/28 – 1/1")
        #expect(Day(2026, 2, 30) == nil)
        #expect(Day(iso: "2026-09-28T00:00:00.0000000") == Day(2026, 9, 28))
    }

    @Test func usesKoreanMidnight() {
        #expect(Day(Date(timeIntervalSince1970: 0)) == Day(1970, 1, 1))
        #expect(Day(Day(2026, 3, 1)!.start) == Day(2026, 3, 1))
        #expect(Day(Day(2026, 3, 1)!.start.addingTimeInterval(-1)) == Day(2026, 2, 28))
    }

    /// 시스템 달력과 하루씩 비교한다.
    @Test func matchesSystemCalendar() {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = MeowTime.kst
        for offset in stride(from: 0, to: 4000, by: 7) {
            let day = Day(2020, 1, 1)!.adding(offset)
            let parts = calendar.dateComponents([.year, .month, .day, .weekOfYear], from: day.start)
            #expect([parts.year, parts.month, parts.day, parts.weekOfYear] == [day.year, day.month, day.day, day.isoWeek])
        }
    }

    @Test func weekNearNewYear() {
        func doc(_ week: Int, created: String? = nil) -> WeekDoc {
            WeekDoc(week: week, nextWeek: week + 1, driveId: "d", itemId: "i", name: "n", createdAt: created, modifiedAt: nil, webUrl: nil)
        }
        #expect(doc(53).monday(near: Day(2027, 1, 1)!) == Day(2026, 12, 28))
        #expect(doc(1).monday(near: Day(2026, 12, 28)!) == Day(2027, 1, 4))
        #expect(doc(51).monday(near: Day(2026, 12, 28)!) == Day(2026, 12, 14))
        // 내년 26주가 날짜로는 더 가까워도 지난 문서로 본다.
        #expect(doc(26).monday(near: Day(2026, 12, 28)!) == Day(2026, 6, 22))
        #expect(doc(26, created: "2026-06-25T01:00:00Z").monday(near: Day(2026, 12, 28)!) == Day(2026, 6, 22))
        // 작년 1주 문서를 이번 주 것으로 잡지 않는다.
        #expect(doc(1, created: "2025-12-26T01:00:00Z").monday(near: Day(2027, 1, 4)!) == Day(2025, 12, 29))
        #expect(doc(1, created: "2026-12-31T01:00:00Z").monday(near: Day(2027, 1, 4)!) == Day(2027, 1, 4))
    }
}

@Suite struct AbsenceTests {
    @Test(arguments: [
        ("휴가(김다혜)", [Absence(.vacation, "김다혜")]),
        ("연차(김다혜)", [Absence(.vacation, "김다혜")]),
        ("오후반차(황상환)", [Absence(.halfDay, "황상환", note: "오후")]),
        ("오전반반차(황상환)", [Absence(.halfDay, "황상환", note: "오전 반반차")]),
        ("재택(김연우) 07:30-11:30, 오후반차 13:00-17:00", [Absence(.halfDay, "김연우", note: "오후 · 13:00–17:00")]),
        ("출장(황상환, 이창윤 래블업 AI컨퍼런스)",
         [Absence(.trip, "황상환", note: "래블업 AI컨퍼런스"), Absence(.trip, "이창윤", note: "래블업 AI컨퍼런스")]),
        ("출장(정진기, 래블업AI컨퍼런스)", [Absence(.trip, "정진기", note: "래블업AI컨퍼런스")]),
        ("건강검진(정진기)", [Absence(.checkup, "정진기")]),
        ("병가(김다혜)", [Absence(.sick, "김다혜")]),
        ("경조사(김다혜)", [Absence(.family, "김다혜")]),
        ("교육(김다혜)", [Absence(.education, "김다혜")]),
        ("외근(김다혜) 14:00-18:00", [Absence(.field, "김다혜", note: "14:00–18:00")]),
        ("사무실(김연우)", []),
        ("재택(김연우) 07:30-16:30", []),
        ("Anydesk 만료일", [Absence(.other, nil, title: "Anydesk 만료일")]),
        ("회의(김다혜)", [Absence(.other, nil, title: "회의(김다혜)")]),
        ("  ", []),
    ])
    func parses(subject: String, expected: [Absence]) { #expect(Absence.parse(subject) == expected) }
}

@Suite struct ScheduleWeekTests {
    private let monday = Day(2026, 9, 28)!

    private func week(_ events: CalendarEvent...) -> ScheduleWeek { ScheduleWeek(monday: monday, events: events) }
    private func allDay(_ subject: String, _ start: String, _ end: String) -> CalendarEvent {
        CalendarEvent(subject: subject, start: "\(start)T00:00:00.0000000", end: "\(end)T00:00:00.0000000", isAllDay: true)
    }
    private func busy(_ week: ScheduleWeek) -> [String] { week.days.filter { !$0.value.isEmpty }.keys.sorted().map(\.description) }

    @Test func allDayEndIsExclusive() {
        #expect(busy(week(allDay("휴가(김다혜)", "2026-09-29", "2026-10-01"))) == ["2026-09-29", "2026-09-30"])
    }

    @Test func longEventIsClippedToWeekdays() { #expect(busy(week(allDay("출장(황상환)", "2026-09-24", "2026-10-06"))).count == 5) }

    @Test func timedEventCoversEachDay() {
        let event = CalendarEvent(subject: "교육(정진기)", start: "2026-10-01T09:00:00", end: "2026-10-02T18:00:00", isAllDay: false)
        #expect(busy(week(event)) == ["2026-10-01", "2026-10-02"])
        let untilMidnight = CalendarEvent(subject: "교육(정진기)", start: "2026-10-01T09:00:00", end: "2026-10-02T00:00:00", isAllDay: false)
        #expect(busy(week(untilMidnight)) == ["2026-10-01"])
    }

    @Test func removesDuplicatesAndSorts() {
        let one = "2026-09-28", two = "2026-09-29"
        let result = week(allDay("출장(황상환)", one, two), allDay("휴가(이창윤)", one, two), allDay("휴가(김다혜)", one, two), allDay("휴가(김다혜)", one, two))
        #expect(result.days[monday]?.map(\.name) == ["김다혜", "이창윤", "황상환"])
        #expect(result.people(on: monday) == 3)
    }
}
