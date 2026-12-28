import Foundation

/// 전역 상수로 둘 수 있는(Sendable) 정규식. 치환 때 매치마다 클로저로 바꿀 값을 만든다.
struct Pattern: Sendable {
    private let regex: NSRegularExpression

    init(_ pattern: String, ignoreCase: Bool = false) {
        // 앱에 박아 둔 상수 패턴만 넘긴다 — 틀리면 테스트에서 바로 드러난다.
        regex = try! NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : [])
    }

    func matches(_ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// 첫 매치의 그룹(0 = 전체). 잡히지 않은 그룹은 빈 문자열.
    func firstGroups(_ text: String) -> [String]? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)).map { groups($0, in: text) }
    }

    /// 모든 매치의 그룹들.
    func allGroups(_ text: String) -> [[String]] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { groups($0, in: text) }
    }

    func replace(_ text: String, with replacement: String) -> String {
        replace(text) { _ in replacement }
    }

    func replace(_ text: String, using transform: ([String]) -> String) -> String {
        var out = ""
        var cursor = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            out += text[cursor..<range.lowerBound]
            out += transform(groups(match, in: text))
            cursor = range.upperBound
        }
        return out + text[cursor...]
    }

    private func groups(_ match: NSTextCheckingResult, in text: String) -> [String] {
        (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    var isBlank: Bool { trimmed.isEmpty }

    /// 앞뒤 공백을 뗀 값. 비어 있으면 nil.
    var nonBlank: String? { trimmed.isEmpty ? nil : trimmed }

    /// CRLF · CR 을 LF 로 맞춘 줄 목록. Swift 는 "\r\n" 을 글자 하나로 보므로 먼저 바꿔야 한다.
    var normalizedLines: [String] { normalizedNewlines.components(separatedBy: "\n") }

    var normalizedNewlines: String {
        replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    func truncated(to max: Int) -> String {
        count <= max ? self : String(prefix(max - 1)) + "…"
    }

    func equalsIgnoringCase(_ other: String?) -> Bool {
        other.map { caseInsensitiveCompare($0) == .orderedSame } ?? false
    }
}

extension Sequence {
    /// 처음 나온 것만 남기고 순서를 지킨다.
    func uniqued<Key: Hashable>(by key: (Element) -> Key) -> [Element] {
        var seen = Set<Key>()
        return filter { seen.insert(key($0)).inserted }
    }
}

extension Sequence where Element: Hashable {
    func uniqued() -> [Element] { uniqued { $0 } }
}
