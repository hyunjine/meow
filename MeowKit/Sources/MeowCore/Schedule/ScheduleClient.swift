import Foundation

public struct ScheduleWeek: Equatable, Sendable {
    /// 월~금 닷새. 부재가 없는 날은 빈 목록.
    public let days: [Day: [Absence]]

    public func people(on day: Day) -> Int { Set((days[day] ?? []).map(\.displayName)).count }

    init(monday: Day, events: [CalendarEvent]) {
        var days = Dictionary(uniqueKeysWithValues: monday.workWeek.map { ($0, [Absence]()) })
        for event in events {
            let absences = Absence.parse(event.subject)
            for day in event.days where days[day] != nil { days[day]! += absences }
        }
        self.days = days.mapValues { list in
            list.uniqued { [String($0.kind.rawValue), $0.name ?? "", $0.name == nil ? $0.title ?? "" : ""] }
                .sorted { ($0.kind.rawValue, $0.displayName) < ($1.kind.rawValue, $1.displayName) }
        }
    }
}

/// 한국 시각의 일정 하나. 종일 일정의 끝은 다음 날 0시다.
struct CalendarEvent: Sendable {
    let subject: String
    /// `2026-09-28T00:00:00.0000000`
    let start: String
    let end: String
    let isAllDay: Bool

    /// 걸친 날짜. 자정에 끝나는 일정은 그날을 빼고, 터무니없이 긴 일정은 62일까지만 센다.
    var days: [Day] {
        guard let first = Day(iso: start), let end = Day(iso: end) else { return [] }
        let endsAtMidnight = isAllDay || (self.end.dropFirst(11).hasPrefix("00:00:00") && end > first)
        let last = endsAtMidnight ? end.adding(-1) : end
        return (0...min(max(last.days(since: first), 0), 61)).map(first.adding)
    }
}

public struct CalendarNotFound: Error {}

/// Outlook 의 TeamAIVN 공용 캘린더. 읽기만 한다.
public actor ScheduleClient {
    public static let calendarName = "TeamAIVN"
    private let graph: GraphClient
    private var calendarID: String?

    public init(graph: GraphClient) { self.graph = graph }

    /// 계정이 바뀌면 캘린더를 다시 찾는다.
    public func reset() { calendarID = nil }

    public func week(_ monday: Day) async throws -> ScheduleWeek {
        guard let id = try await findCalendar() else { throw CalendarNotFound() }
        func midnight(_ day: Day) -> String { "\(day)T00:00:00+09:00".formEncoded }
        let events = try await graph.all(
            "/me/calendars/\(id.formEncoded)/calendarView?startDateTime=\(midnight(monday))&endDateTime=\(midnight(monday.adding(5)))"
                + "&$select=subject,start,end,isAllDay&$top=200",
            headers: ["Prefer": "outlook.timezone=\"Korea Standard Time\""], of: EventDTO.self)
        return ScheduleWeek(monday: monday, events: events.map(\.event))
    }

    private func findCalendar() async throws -> String? {
        if let calendarID { return calendarID }
        struct Item: Decodable {
            let id: String
            let name: String?
        }
        let calendars = try await graph.all("/me/calendars?$select=id,name&$top=100", of: Item.self)
        calendarID = (calendars.first { $0.name == Self.calendarName }
            ?? calendars.first { $0.name?.trimmed.equalsIgnoringCase(Self.calendarName) == true })?.id
        return calendarID
    }

    private struct EventDTO: Decodable {
        struct Time: Decodable { let dateTime: String? }
        let subject: String?
        let start: Time?
        let end: Time?
        let isAllDay: Bool?

        var event: CalendarEvent {
            let start = start?.dateTime ?? ""
            return CalendarEvent(subject: subject ?? "", start: start, end: end?.dateTime ?? start, isAllDay: isAllDay ?? false)
        }
    }
}
