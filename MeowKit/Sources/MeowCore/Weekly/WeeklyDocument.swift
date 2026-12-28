import Foundation

/// 공유 폴더의 주차 문서. 파일 이름 `… Week40-41 …` 에서 주차를 읽는다.
public struct WeekDoc: Hashable, Codable, Sendable, Identifiable {
    public let week: Int
    public let nextWeek: Int
    let driveId: String
    let itemId: String
    public let name: String
    let createdAt: String?
    let modifiedAt: String?
    public let webUrl: String?

    public var id: String { itemId }

    /// 그 주차의 월요일. 파일 이름에는 해가 없어 만든 날과 가장 가까운 쪽으로 정한다.
    /// 만든 날을 모르면 오늘 기준으로 찾되, 문서는 미리 만들어도 몇 주 앞이라 먼 미래는 보지 않는다.
    public func monday(near today: Day) -> Day {
        let created = createdAt.flatMap(Day.init(iso:))
        let base = (created ?? today).monday
        for distance in 0..<53 {
            let past = base.adding(-7 * distance), future = base.adding(7 * distance)
            if past.isoWeek == week { return past }
            if created != nil || distance <= 4, future.isoWeek == week { return future }
        }
        return base
    }
}

/// 이번 주 문서와 찾은 곳.
public struct ThisWeekDoc: Hashable, Codable, Sendable {
    public enum Source: String, Codable, Sendable { case folder = "Folder", mail = "Mail" }
    public let doc: WeekDoc
    public let source: Source
    var mailReceivedAt: String?
}

/// 표 머리글의 실적 · 계획 열. 예: `실적(Week 40, 9.28~10.2)`
public struct WeeklyColumn: Hashable, Codable, Sendable {
    public let label: String
    var week: Int?
    var periodText: String?
    let period: DateRange?
}

public struct WeeklyHeader: Hashable, Codable, Sendable {
    /// 표 위 제목 문단.
    let title: String?
    public let result: WeeklyColumn
    public let plan: WeeklyColumn
}

/// 문서에서 읽은 내 행.
public struct WeeklyRow: Hashable, Codable, Sendable {
    public let doc: WeekDoc
    public let header: WeeklyHeader
    let myName: String
    /// 표에 내 이름이 없으면 false.
    public let found: Bool
    public internal(set) var results: [String]
    public internal(set) var plans: [String]
    /// 읽은 시점의 버전. 저장할 때 그 사이 바뀌었는지 확인한다.
    let eTag: String

    /// 화면에 보일 문서 제목.
    public var title: String {
        header.title ?? (doc.name.lowercased().hasSuffix(".docx") ? String(doc.name.dropLast(5)) : doc.name)
    }
}

/// 표에서 이름 · 실적 · 계획 열의 위치.
struct WeeklyLayout {
    let header: WeeklyHeader
    let nameColumn, resultColumn, planColumn: Int

    static let weekRange = Pattern(#"Week\s*(\d+)\s*-\s*(\d+)"#, ignoreCase: true)
    private static let week = Pattern(#"Week\s*(\d+)"#, ignoreCase: true)
    private static let period = Pattern(#"(\d{1,2})\s*\.\s*(\d{1,2})\s*~\s*(?:(\d{1,2})\s*\.\s*)?(\d{1,2})"#)
    private static let year = Pattern(#"(20\d{2})"#)

    /// 연도는 제목 → 파일 이름 → 올해 순으로 정한다.
    init(_ table: DocxTable, docName: String, today: Day) throws {
        guard let first = table.rows.first else { throw MeowError("표가 비어 있어요") }
        let labels = first.map { $0.joined(separator: " ").trimmed }
        func column(_ name: String) throws -> Int {
            guard let index = labels.firstIndex(where: { $0.contains(name) || Self.compact($0) == name }) else {
                throw MeowError("표 머리글에서 '\(name)' 열을 찾지 못했어요")
            }
            return index
        }
        nameColumn = try column("이름")
        resultColumn = try column("실적")
        planColumn = try column("계획")
        let year = [table.title ?? "", docName].lazy.compactMap { Self.year.firstGroups($0).flatMap { Int($0[1]) } }.first ?? today.year
        let result = Self.column(labels[resultColumn], year: year, after: nil)
        header = WeeklyHeader(title: table.title, result: result, plan: Self.column(labels[planColumn], year: year, after: result.period?.start))
    }

    private static func column(_ label: String, year: Int, after previous: Day?) -> WeeklyColumn {
        let groups = period.firstGroups(label)
        var range: DateRange?
        if let numbers = groups?.dropFirst().map({ Int($0) }), let startMonth = numbers[0], let startDay = numbers[1], let endDay = numbers[3] {
            let endMonth = numbers[2] ?? startMonth
            // 실적보다 앞선 달이면 해가 바뀐 것 (12월 실적 → 1월 계획). 12.28~1.1 처럼 해를 넘기도 한다.
            let startYear = previous.map { startMonth < $0.month } == true ? year + 1 : year
            if let start = Day(startYear, startMonth, startDay), let end = Day(endMonth < startMonth ? startYear + 1 : startYear, endMonth, endDay) {
                range = DateRange(start, end)
            }
        }
        return WeeklyColumn(label: label, week: week.firstGroups(label).flatMap { Int($0[1]) },
                            periodText: groups.map { compact($0[0]) }, period: range)
    }

    /// 이름 셀이 `name` 인 줄. 띄어쓰기는 무시한다.
    func row(of name: String, in table: DocxTable) -> Int? {
        table.rows.indices.dropFirst().first { index in
            let cells = table.rows[index]
            return cells.indices.contains(nameColumn) && Self.compact(cells[nameColumn].joined()) == Self.compact(name)
        }
    }

    private static func compact(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    /// 문단 끝 공백과 끝의 빈 줄을 뗀다. 글머리표만 있는 틀은 빈 칸으로 본다.
    static func clean(_ paragraphs: [String]) -> [String] {
        var lines = paragraphs.map(\.trimmedEnd)
        guard lines.contains(where: { !$0.isBlank && !["•", "-", "·", "◦", "▪"].contains($0.trimmed) }) else { return [] }
        while lines.last?.isBlank == true { lines.removeLast() }
        return lines
    }
}

extension String {
    var trimmedEnd: String {
        var text = self[...]
        while text.last?.isWhitespace == true { text.removeLast() }
        return String(text)
    }

    /// 편집한 글을 표 칸의 문단으로. 빈 줄은 뺀다.
    var cellLines: [String] { normalizedLines.map(\.trimmedEnd).filter { !$0.isBlank } }
}
