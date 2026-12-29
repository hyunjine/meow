#if DEBUG
import Foundation

/// 개발용 예시 문서. 공용 문서를 건드리지 않고 화면과 반영 흐름을 본다.
public actor SampleWeeklyDocuments: WeeklyDocuments {
    private let monday = Day.today.monday
    private var written: [String]?

    public init() {}

    public func docs() -> [WeekDoc] { (0..<6).map { doc(monday.adding(-7 * $0)) } }

    public func thisWeek(_ today: Day) async throws -> ThisWeekDoc? {
        try await Task.sleep(for: .seconds(1))
        return ThisWeekDoc(doc: doc(monday), source: .mail)
    }

    public func row(_ doc: WeekDoc, name: String) async throws -> WeeklyRow {
        try await Task.sleep(for: .milliseconds(500))
        let start = doc.monday(near: .today)
        func column(_ name: String, _ start: Day) -> WeeklyColumn {
            let end = start.adding(4)
            return WeeklyColumn(label: "\(name)(Week \(start.isoWeek), \(start.month).\(start.day)~\(end.month).\(end.day))", period: DateRange(start, end))
        }
        let isThisWeek = start == monday
        let isEmpty = start == monday.adding(-21)
        let results = isEmpty ? [] : isThisWeek ? written ?? [] : ["• meow", "- 주간 메뉴표 크게 보기 핀치 줌", "• linker", "- 캘린더 일정 누락 수정"]
        return WeeklyRow(doc: doc, header: WeeklyHeader(title: "기술연구소_주간업무내용 공유 (Week \(doc.week)-\(doc.nextWeek))",
                                                        result: column("실적", start), plan: column("계획", start.adding(7))),
                         myName: name, found: name != "없음", results: results, plans: isEmpty || isThisWeek ? [] : ["• meow", "- 실시간 알림 안내 배너"], eTag: "v1")
    }

    public func write(_ doc: WeekDoc, name: String, results: [String], plans: [String], eTag: String?) async throws -> String? {
        try await Task.sleep(for: .seconds(1))
        written = results
        return "v2"
    }

    private func doc(_ monday: Day) -> WeekDoc {
        WeekDoc(week: monday.isoWeek, nextWeek: monday.adding(7).isoWeek, driveId: "d", itemId: "\(monday)", name: "Week.docx",
                createdAt: nil, modifiedAt: nil, webUrl: "https://example.com")
    }
}

extension WeeklyCacheFile {
    public static let none = WeeklyCacheFile(load: { nil }, save: { _ in })
}
#endif
