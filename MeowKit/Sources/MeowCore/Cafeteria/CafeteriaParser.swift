import Foundation

/// 식당 게시글의 제목 · 본문 읽기.
enum CafeteriaParser {
    private static let lunchTitle = Pattern(#"(\d{1,2})월\s*(\d{1,2})일.*중식"#)
    private static let weekLabel = Pattern(#"(\d{1,2})월\s*(\d)\s*째\s*주"#)
    private static let date = Pattern(#"(?:(\d{1,2})월\s*)?(\d{1,2})일"#)
    private static let holidayName = Pattern("[가-힣]+?(?:절|날|연휴)")
    private static let parentheses = Pattern(#"\([^)]*\)"#)
    private static let menuPrefix = Pattern(#"^오늘의\s*메뉴는\s*"#)
    private static let menuSuffix = Pattern(#"\s*입니다\s*$"#)
    private static let spaces = Pattern(#"\s+"#)
    /// 인사 · 홍보 문장.
    private static let chatter = Pattern("보내|국룰|이죠|드시러|주세요|오세요|하루|오늘은|오늘이|치트키|예요|어요|아요|안녕하세요|영양사입니다")

    /// `10월 6일 화요일 중식입니다💕` → 10월 6일. 연도는 게시일에서 가져오고 연말 · 연초는 보정한다.
    static func lunchDay(_ title: String, published: Day) -> Day? {
        guard let groups = lunchTitle.firstGroups(title), let month = Int(groups[1]), let day = Int(groups[2]) else { return nil }
        let year = month - published.month > 6 ? published.year - 1 : published.month - month > 6 ? published.year + 1 : published.year
        return Day(year, month, day)
    }

    static func isWeeklyMenu(_ title: String) -> Bool { title.replacingOccurrences(of: " ", with: "").contains("주간메뉴표") }

    /// `10월 2째주 주간메뉴표(대덕점)` → `10월 2째주`. 다른 꼴이면 '주간메뉴표' 앞부분.
    static func weeklyLabel(_ title: String) -> String? {
        if let groups = weekLabel.firstGroups(title) { return "\(groups[1])월 \(groups[2])째주" }
        return title.range(of: "주간메뉴표").flatMap { withoutEmoji(String(title[..<$0.lowerBound])).nonBlank }
    }

    /// 앞 주에 미리 올라온 것 중 최근 것. 없으면 그 주에 늦게 올라온 것 중 이른 것 (주중에는 다음 주 것이 올라오기도 한다).
    static func weeklyPost(_ posts: [KakaoPost], monday: Day) -> KakaoPost? {
        let posts = posts.filter { isWeeklyMenu($0.title ?? "") && $0.day >= monday.adding(-9) && $0.day < monday.adding(5) }
        return posts.filter { $0.day < monday }.max { $0.publishedAt < $1.publishedAt } ?? posts.min { $0.publishedAt < $1.publishedAt }
    }

    /// '운영 없음 · 휴무' 문장에서 쉬는 날과 휴일 이름을 찾는다. '정상운영' 문장의 날짜는 뺀다.
    static func holidays(_ text: String, monday: Day) -> [Day: String?] {
        let week = monday.workWeek
        let lines = withoutEmoji(text).normalizedLines.compactMap(\.nonBlank)
        var result: [Day: String?] = [:]
        for (index, line) in lines.enumerated() where line.contains("운영") && (line.contains("없") || line.contains("휴무")) {
            // 날짜가 앞 줄에 있기도 하다.
            let sentence = date.matches(line) || index == 0 ? line : "\(lines[index - 1]) \(line)"
            let days = resolve(sentence, in: week)
            let names = holidayName.allGroups(sentence).map { $0[0] }.filter { $0 != "다음날" }
            for (position, day) in days.enumerated() {
                result.updateValue(names.count == days.count ? names[position] : names.count == 1 ? names[0] : nil, forKey: day)
            }
        }
        for line in lines where line.contains("정상") && line.contains("운영") {
            for day in resolve(line, in: week) { result.removeValue(forKey: day) }
        }
        return result
    }

    /// 문장 속 날짜를 그 주의 날로 맞춘다. '부터 … 까지' 면 사이를 채운다.
    private static func resolve(_ text: String, in week: [Day]) -> [Day] {
        var month: Int?
        let days = date.allGroups(text).compactMap { groups -> Day? in
            if let value = Int(groups[1]) { month = value }
            return week.first { $0.day == Int(groups[2]) && (month == nil || $0.month == month) }
        }.uniqued()
        if days.count == 2, text.contains("부터"), text.contains("까지") {
            return week.filter { $0 >= days.min()! && $0 <= days.max()! }
        }
        return days
    }

    /// 본문에서 인사말 · 이모지를 걷어낸 메뉴. 남는 게 없으면 앞 두 줄.
    static func menu(_ text: String) -> String {
        let lines = withoutEmoji(text).normalizedLines.compactMap(\.nonBlank)
        let menu = lines.compactMap { line -> String? in
            if line.hasPrefix("(") || chatter.matches(line) { return nil }
            var line = menuPrefix.replace(line, with: "")
            line = menuSuffix.replace(parentheses.replace(line, with: ""), with: "")
            for word in ["또한 ", "그리고 "] where line.hasPrefix(word) { line.removeFirst(word.count) }
            return spaces.replace(line.trimmingCharacters(in: .init(charactersIn: " ,!~.")), with: " ").nonBlank
        }
        return menu.isEmpty ? lines.prefix(2).joined(separator: " ") : menu.joined(separator: " · ")
    }

    static func withoutEmoji(_ text: String) -> String {
        let decorations: [ClosedRange<UInt32>] = [
            0x2190...0x21FF, 0x2300...0x23FF, 0x2460...0x27BF, 0x2B00...0x2BFF, 0x3030...0x3030, 0x303D...0x303D,
            0x200D...0x200D, 0xFE0E...0xFE0F, 0x20E3...0x20E3, 0x1F000...0x10FFFF,
        ]
        return String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in !decorations.contains { $0.contains(scalar.value) } }))
    }
}
