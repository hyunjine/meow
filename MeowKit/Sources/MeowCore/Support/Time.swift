import Foundation

public enum MeowTime {
    public static let kst = TimeZone(identifier: "Asia/Seoul")!

    /// GitHub · Graph · 1.9.0 설정 파일의 ISO-8601 시각. 초 아래 자릿수는 있어도 없어도 된다.
    public static func parse(_ iso: String) -> Date? {
        if let date = try? Date(iso, strategy: Date.ISO8601FormatStyle()) { return date }
        return try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    public static func iso(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    /// `방금 업데이트` · `3분 전 업데이트` …
    public static func relativeUpdate(_ iso: String, now: Date = .now) -> String {
        guard let secs = elapsed(since: iso, now: now) else { return "" }
        return secs < 60 ? "방금 업데이트" : "\(relative(secs, years: false)) 업데이트"
    }

    /// 댓글 · 리뷰 작성 시각용 짧은 상대 시각 (`방금` · `3분 전` · `2년 전`).
    public static func relativeAgo(_ iso: String, now: Date = .now) -> String {
        guard let secs = elapsed(since: iso, now: now) else { return "" }
        return secs < 60 ? "방금" : relative(secs, years: true)
    }

    /// 네 화면 공통 동기화 시각: 오늘이면 `오늘 14:05`, 아니면 `12/23 14:05` (KST).
    public static func syncLabel(_ date: Date, now: Date = .now) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = kst
        let c = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", c.hour!, c.minute!)
        return calendar.isDate(date, inSameDayAs: now) ? "오늘 \(time)" : "\(c.month!)/\(c.day!) \(time)"
    }

    /// `16:59` (KST)
    public static func clock(_ date: Date) -> String {
        let minutes = Int(date.timeIntervalSince(Day(date).start) / 60)
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// `12/18(금) 16:59` (KST)
    public static func posted(_ date: Date) -> String { "\(Day(date).short)(\(Day(date).weekdayName)) \(clock(date))" }

    private static func elapsed(since iso: String, now: Date) -> Int? {
        parse(iso).map { max(0, Int(now.timeIntervalSince($0))) }
    }

    private static func relative(_ secs: Int, years: Bool) -> String {
        let day = 86_400
        return switch secs {
        case ..<3600: "\(secs / 60)분 전"
        case ..<day: "\(secs / 3600)시간 전"
        case ..<(30 * day): "\(secs / day)일 전"
        case (365 * day)... where years: "\(secs / (365 * day))년 전"
        default: "\(secs / (30 * day))달 전"
        }
    }
}
