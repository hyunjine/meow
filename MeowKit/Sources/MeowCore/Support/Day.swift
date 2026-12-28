import Foundation

/// 시각 없는 한국 날짜. 저장할 때는 1.9.0 과 같은 `2026-12-28` 꼴이다.
public struct Day: Hashable, Comparable, Sendable, Identifiable {
    /// 1970-01-01 부터 센 날 수.
    private let number: Int
    public let year: Int, month: Int, day: Int

    public var id: Int { number }

    private init(number: Int) {
        self.number = number
        // http://howardhinnant.github.io/date_algorithms.html#civil_from_days
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        day = doy - (153 * mp + 2) / 5 + 1
        month = mp < 10 ? mp + 3 : mp - 9
        year = yoe + era * 400 + (month <= 2 ? 1 : 0)
    }

    /// 없는 날짜(2월 30일 등)면 nil.
    public init?(_ year: Int, _ month: Int, _ day: Int) {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        self.init(number: era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468)
        guard self.year == year, self.month == month, self.day == day else { return nil }
    }

    /// 한국 시간 기준 날짜.
    public init(_ date: Date) {
        self.init(number: Int(((date.timeIntervalSince1970 + 9 * 3600) / 86_400).rounded(.down)))
    }

    public static var today: Day { Day(.now) }
    public static func < (a: Day, b: Day) -> Bool { a.number < b.number }

    public func adding(_ days: Int) -> Day { Day(number: number + days) }
    public func days(since other: Day) -> Int { number - other.number }

    /// 한국 시간 0시.
    public var start: Date { Date(timeIntervalSince1970: Double(number) * 86_400 - 9 * 3600) }

    /// 월 = 0 … 일 = 6.
    public var weekday: Int { ((number + 3) % 7 + 7) % 7 }
    public var weekdayName: String { ["월", "화", "수", "목", "금", "토", "일"][weekday] }
    public var monday: Day { adding(-weekday) }

    /// ISO-8601 주차. 그 주 목요일이 든 해를 기준으로 센다.
    public var isoWeek: Int {
        let thursday = monday.adding(3)
        return (thursday.number - Day(thursday.year, 1, 1)!.number) / 7 + 1
    }

    /// `12/28`
    public var short: String { "\(month)/\(day)" }

    /// 이 날부터 월~금 닷새.
    public var workWeek: [Day] { (0..<5).map(adding) }

    /// `12/21 – 12/25`
    public var workWeekLabel: String { "\(short) – \(adding(4).short)" }
}

extension Day: Codable, CustomStringConvertible {
    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// `2026-12-28…` 의 앞 10글자.
    public init?(iso: String) {
        let parts = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(parts[0], parts[1], parts[2])
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let day = Day(iso: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "날짜 형식이 아니에요")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// 양 끝을 포함하는 날짜 구간.
public struct DateRange: Hashable, Codable, Sendable {
    public let start: Day
    public let endInclusive: Day
    public init(_ start: Day, _ end: Day) {
        self.start = start
        endInclusive = end
    }
}
