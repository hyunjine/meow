import Foundation

/// 부재 종류. 적은 순서가 화면의 정렬 순서다.
public enum AbsenceKind: Int, CaseIterable, Sendable {
    case vacation, halfDay, sick, family, checkup, education, trip, field, other

    public var label: String {
        ["휴가", "반차", "병가", "경조사", "건강검진", "교육", "출장", "외근", "기타"][rawValue]
    }

    public var tint: Tint {
        switch self {
        case .vacation: .blue
        case .halfDay: .purple
        case .checkup: .green
        case .trip: .orange
        case .sick, .family, .education, .field, .other: .gray
        }
    }
}

public struct Absence: Hashable, Sendable {
    public let kind: AbsenceKind
    /// 사람 이름. 종류를 알 수 없는 일정은 nil 이고 `title` 에 제목 원문이 들어간다.
    public let name: String?
    public var note: String?
    public var title: String?

    init(_ kind: AbsenceKind, _ name: String?, note: String? = nil, title: String? = nil) {
        (self.kind, self.name, self.note, self.title) = (kind, name, note, title)
    }

    public var displayName: String { name ?? title ?? "" }

    /// 일정 제목(`종류(이름…) [시간/메모]`)을 부재 목록으로 바꾼다. 사무실 · 재택은 부재가 아니라 버린다.
    /// - `출장(황상환, 이창윤 래블업 AI컨퍼런스)`
    /// - `재택(김연우) 07:30-11:30, 오후반차 13:00-17:00` → 같은 사람의 오후 반차만
    static func parse(_ subject: String) -> [Absence] {
        let raw = subject.trimmed
        guard !raw.isEmpty else { return [] }
        let unknown = Absence(.other, nil, title: raw)
        var found: [Absence] = []
        var names: [String] = []
        var matched = false
        for segment in topLevelParts(raw) {
            if let groups = kindWithParentheses.firstGroups(segment) {
                guard let word = classify(groups[1]) else { continue }
                matched = true
                let (people, innerNote) = splitNames(groups[2])
                names = people
                guard case .absence(let kind, let half) = word else { continue }
                let note = join([half, innerNote, normalized(groups[3])])
                found += names.isEmpty ? [unknown] : names.map { Absence(kind, $0, note: note) }
            } else {
                // `오후반차 13:00-17:00` 처럼 괄호 없이 이어진 조각은 앞 조각의 사람에게 붙인다.
                let parts = segment.split(separator: " ", maxSplits: 1).map(String.init)
                guard !names.isEmpty, let word = classify(parts[0]) else { continue }
                matched = true
                guard case .absence(let kind, let half) = word else { continue }
                let note = join([half, parts.count > 1 ? normalized(parts[1]) : nil])
                found += names.map { Absence(kind, $0, note: note) }
            }
        }
        return matched ? found.uniqued() : [unknown]
    }

    private enum Word {
        case excluded
        case absence(AbsenceKind, half: String?)
    }

    private static func classify(_ text: String) -> Word? {
        let word = text.replacingOccurrences(of: " ", with: "")
        if word.contains("사무실") || word.contains("재택") { return .excluded }
        if word.contains("반차") {
            let half = [word.contains("오전") ? "오전" : word.contains("오후") ? "오후" : nil, word.contains("반반차") ? "반반차" : nil]
            return .absence(.halfDay, half: half.compactMap(\.self).joined(separator: " ").nonBlank)
        }
        let kinds: [(String, AbsenceKind)] = [
            ("휴가", .vacation), ("연차", .vacation), ("병가", .sick), ("경조", .family), ("검진", .checkup),
            ("출장", .trip), ("교육", .education), ("외근", .field),
        ]
        return kinds.first { word.contains($0.0) }.map { .absence($0.1, half: nil) }
    }

    /// 괄호 안을 이름과 메모로 나눈다. 맨 앞 낱말은 늘 이름, 그 뒤는 흔한 성으로 시작할 때만 이름이다 (`래블업` 은 메모).
    private static func splitNames(_ inner: String) -> ([String], String?) {
        var names: [String] = []
        var note: [String] = []
        let parts = inner.split(separator: ",").map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }.filter { !$0.isEmpty }
        for (partIndex, tokens) in parts.enumerated() {
            for (index, token) in tokens.enumerated() {
                let isFirst = partIndex == 0 && index == 0
                if note.isEmpty, hangulName.matches(token), isFirst || surnames.contains(token.first!) {
                    names.append(token)
                } else {
                    note.append(token)
                }
            }
        }
        return (names.uniqued(), note.joined(separator: " ").nonBlank)
    }

    /// 괄호 밖의 쉼표로만 나눈다.
    private static func topLevelParts(_ text: String) -> [String] {
        var parts = [""]
        var depth = 0
        for character in text {
            if character == "(" { depth += 1 }
            if character == ")" { depth = max(0, depth - 1) }
            if character == ",", depth == 0 { parts.append("") } else { parts[parts.count - 1].append(character) }
        }
        return parts.compactMap(\.nonBlank)
    }

    private static func normalized(_ text: String) -> String? {
        timeRange.replace(text.trimmed) { "\($0[1])–\($0[2])" }.nonBlank
    }

    private static func join(_ parts: [String?]) -> String? { parts.compactMap { $0?.nonBlank }.joined(separator: " · ").nonBlank }

    private static let kindWithParentheses = Pattern(#"^([^(]+?)\s*\(([^)]*)\)\s*(.*)$"#)
    private static let hangulName = Pattern("^[가-힣]{2,4}$")
    private static let timeRange = Pattern(#"(\d{1,2}:\d{2})\s*[-~–]\s*(\d{1,2}:\d{2})"#)
    private static let surnames = Set("김이박최정강조윤장임한오서신권황안송류유전홍고문양손배백허남심노하곽성차주우구민진나지엄채원천방공현함변염여추도소석선설마길연위표명기반왕금옥육인맹제모탁국어은편용예경봉사부가복태목형피두감음빈동온호범좌")
}
