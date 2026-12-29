import Foundation

struct KakaoPost: Decodable, Sendable {
    struct Content: Decodable, Sendable {
        let t: String?
        let text: String?

        init(text: String) { (t, self.text) = ("text", text) }

        /// `v` 는 종류에 따라 글자가 아닐 수도 있다.
        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            t = try container.decodeIfPresent(String.self, forKey: .t)
            text = t == "text" ? try? container.decode(String.self, forKey: .v) : nil
        }

        private enum Key: String, CodingKey { case t, v }
    }

    struct Media: Decodable, Sendable {
        let type: String?
        var medium_url, large_url, xlarge_url, url: String?
        var width, height: Int?
    }

    let id: Int
    let title: String?
    /// 게시 시각 (밀리초).
    let published_at: Double?
    var sort: String?
    var contents: [Content]?
    var permalink: String?
    var media: [Media]?

    var publishedAt: Date { Date(timeIntervalSince1970: (published_at ?? 0) / 1000) }
    var day: Day { Day(publishedAt) }
    var text: String { (contents ?? []).compactMap(\.text).joined() }
    var photos: [CafeteriaPhoto] { (media ?? []).filter { $0.type == "image" }.compactMap(CafeteriaPhoto.init) }
}

/// 크기별 주소가 있는 사진 한 장.
public struct CafeteriaPhoto: Hashable, Sendable, Identifiable {
    public let medium: String
    public let large: String
    public let original: String
    /// 가로 ÷ 세로. 모르면 nil.
    public let aspectRatio: Double?
    public var id: String { original }

    init?(_ media: KakaoPost.Media) {
        guard let medium = media.medium_url ?? media.large_url ?? media.xlarge_url ?? media.url else { return nil }
        self.medium = medium
        large = media.large_url ?? media.xlarge_url ?? medium
        original = media.xlarge_url ?? media.url ?? media.large_url ?? medium
        aspectRatio = if let width = media.width, let height = media.height, width > 0, height > 0 { Double(width) / Double(height) } else { nil }
    }
}

public struct WeeklyMenu: Equatable, Sendable {
    /// `12월 4째주`
    public let label: String?
    public let publishedAt: Date
    public let url: String
    public let photo: CafeteriaPhoto?
}

public struct Lunch: Equatable, Sendable {
    public let publishedAt: Date
    public let photos: [CafeteriaPhoto]
    public let menu: String
}

public struct CafeteriaDay: Equatable, Sendable {
    public let date: Day
    public let lunch: Lunch?
    public let isHoliday: Bool
    public let holidayName: String?

    /// `12월 23일 수요일 중식`
    public var title: String { "\(date.month)월 \(date.day)일 \(date.weekdayName)요일 중식" }
}

public struct CafeteriaWeek: Equatable, Sendable {
    public let menu: WeeklyMenu?
    /// 월~금.
    public let days: [CafeteriaDay]

    init(posts: [KakaoPost], monday: Day) {
        let weekly = CafeteriaParser.weeklyPost(posts, monday: monday)
        let holidays = weekly.map { CafeteriaParser.holidays($0.text, monday: monday) } ?? [:]
        var lunches: [Day: KakaoPost] = [:]
        for post in posts {
            guard let day = CafeteriaParser.lunchDay(post.title ?? "", published: post.day) else { continue }
            if (lunches[day]?.publishedAt ?? .distantPast) < post.publishedAt { lunches[day] = post }
        }
        menu = weekly.map {
            WeeklyMenu(label: CafeteriaParser.weeklyLabel($0.title ?? ""), publishedAt: $0.publishedAt, url: $0.permalink ?? "", photo: $0.photos.first)
        }
        days = monday.workWeek.map { day in
            let lunch = lunches[day].map {
                Lunch(publishedAt: $0.publishedAt, photos: $0.photos, menu: CafeteriaParser.menu($0.text).nonBlank ?? $0.title ?? "")
            }
            return CafeteriaDay(date: day, lunch: lunch, isHoliday: lunch == nil && holidays[day] != nil, holidayName: holidays[day] ?? nil)
        }
    }
}

/// 카카오톡 채널 `kt대덕2연구센터 구내 식당` 의 공개 게시물. 로그인이 필요 없다.
public actor KakaoChannel {
    private static let endpoint = "https://pf.kakao.com/rocket-web/web/profiles/_xfaxors/posts"
    /// 브라우저가 아니면 응답하지 않는다.
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0 Safari/537.36"

    private struct Page: Decodable {
        let items: [KakaoPost]?
        let has_next: Bool?
    }

    private let transport: any HTTPTransport
    private var posts: [Int: KakaoPost] = [:]

    public init(transport: any HTTPTransport = URLSessionTransport.shared) { self.transport = transport }

    /// 그 주 월요일의 열흘 전 게시물이 나올 때까지 최신순으로 넘긴다. 받은 게시물은 계속 합쳐 둔다.
    public func week(_ monday: Day) async throws -> CafeteriaWeek {
        let boundary = monday.adding(-10)
        let oldestKnown = posts.values.map(\.day).min()
        var since: String?
        for _ in 0..<30 {
            let page = try await page(since: since)
            let items = page.items ?? []
            let overlaps = items.contains { posts[$0.id] != nil }
            for post in items { posts[post.id] = post }
            guard let oldest = items.min(by: { $0.publishedAt < $1.publishedAt }), page.has_next == true, oldest.day >= boundary else { break }
            // 받아 둔 구간과 이어졌고 그 구간이 경계를 넘으면 더 받을 필요가 없다.
            if overlaps, let oldestKnown, oldestKnown < boundary { break }
            guard let next = oldest.sort else { break }
            since = next
        }
        return CafeteriaWeek(posts: Array(posts.values), monday: monday)
    }

    private func page(since: String?) async throws -> Page {
        var request = URLRequest(url: URL(string: Self.endpoint + (since.map { "?since=\($0.formEncoded)" } ?? ""))!)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let response = try await transport.send(request)
        guard response.isSuccess else { throw MeowError("카카오 채널 응답 \(response.status)") }
        return try JSONDecoder().decode(Page.self, from: response.data)
    }
}
