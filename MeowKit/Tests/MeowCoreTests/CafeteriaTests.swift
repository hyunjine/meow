import Foundation
import Testing
@testable import MeowCore

@Suite struct CafeteriaParserTests {
    private func post(_ id: Int, _ title: String, _ day: Day, _ minute: Int = 720, text: String = "", images: Int = 0) -> KakaoPost {
        KakaoPost(id: id, title: title, published_at: (day.start.timeIntervalSince1970 + Double(minute) * 60) * 1000, contents: [.init(text: text)],
                  media: (0..<images).map { .init(type: "image", medium_url: "m\($0)", large_url: "l\($0)", xlarge_url: "x\($0)", width: 4, height: 2) })
    }

    @Test func lunchTitle() {
        let published = Day(2026, 10, 6)!
        #expect(CafeteriaParser.lunchDay("10월 6일 화요일 중식입니다💕", published: published) == published)
        #expect(CafeteriaParser.lunchDay("9월 30일 수요일중식입니다❣️", published: published) == Day(2026, 9, 30))
        #expect(CafeteriaParser.lunchDay("10월 2째주 주간메뉴표(대덕점)", published: published) == nil)
        #expect(CafeteriaParser.lunchDay("12월 31일 목요일 중식입니다", published: Day(2027, 1, 1)!) == Day(2026, 12, 31))
        #expect(CafeteriaParser.lunchDay("1월 2일 중식", published: Day(2026, 12, 31)!) == Day(2027, 1, 2))
    }

    @Test func weeklyTitle() {
        #expect(CafeteriaParser.isWeeklyMenu("9-5주 10-1주차 주간메뉴표(대덕점)"))
        #expect(!CafeteriaParser.isWeeklyMenu("10월 6일 화요일 중식입니다💕"))
        #expect(CafeteriaParser.weeklyLabel("9월 3째주 주간메뉴표(대덕점)🌟") == "9월 3째주")
        #expect(CafeteriaParser.weeklyLabel("9-5주 10-1주차 주간메뉴표(대덕점)") == "9-5주 10-1주차")
        #expect(CafeteriaParser.weeklyLabel("주간메뉴표") == nil)
    }

    @Test func picksPostOfWeek() {
        let posts = [
            post(1, "9월 4째주 주간메뉴표(대덕점)", Day(2026, 9, 18)!), post(2, "9-5주 10-1주차 주간메뉴표(대덕점)", Day(2026, 9, 23)!),
            post(3, "10월 2째주 주간메뉴표(대덕점)", Day(2026, 10, 2)!), post(4, "10월 2일 금요일 중식입니다💫", Day(2026, 10, 2)!),
        ]
        #expect(CafeteriaParser.weeklyPost(posts, monday: Day(2026, 9, 21)!)?.id == 1)
        #expect(CafeteriaParser.weeklyPost(posts, monday: Day(2026, 9, 28)!)?.id == 2)
        #expect(CafeteriaParser.weeklyPost(posts, monday: Day(2026, 10, 5)!)?.id == 3)
        #expect(CafeteriaParser.weeklyPost(posts, monday: Day(2026, 10, 19)!) == nil)
        let late = [post(5, "10월 4째주 주간메뉴표", Day(2026, 10, 20)!)]
        #expect(CafeteriaParser.weeklyPost(late, monday: Day(2026, 10, 19)!)?.id == 5)
    }

    @Test func holidaysWithNames() {
        let text = "안녕하세요! \nkt대덕2연구센터 구내식당 영양사입니다〰️☘️\n10-2주차 주간메뉴표 등재합니다🤤\n다음주는 10월5일 9일은 각각 개천절,한글날 휴일로인해\n구내식당운영이 없음을 알려드려요🥲\n화수목은 정상운영 됩니다🫡"
        #expect(CafeteriaParser.holidays(text, monday: Day(2026, 10, 5)!) == [Day(2026, 10, 5)!: "개천절", Day(2026, 10, 9)!: "한글날"])
    }

    @Test func holidayRange() {
        let text = "차주 23일 수요일 석식부터 25일 금요일까지는\n추석연휴로 인해 식당운영이 없음을 알려드립니다🌟\n23일 수요일 중식은 정상운영 합니다♥️"
        #expect(CafeteriaParser.holidays(text, monday: Day(2026, 9, 21)!) == [Day(2026, 9, 24)!: "추석연휴", Day(2026, 9, 25)!: "추석연휴"])
        #expect(CafeteriaParser.holidays("즐거운 금요일과 9월 3주차 주간메뉴표 등재합니다🤤", monday: Day(2026, 9, 14)!).isEmpty)
    }

    @Test(arguments: [
        ("오늘의 메뉴는 청양풍뼈있는 간장찜닭🌿\n얼큰한 오징어고추장찌개입니다💫\n영양만점 수제칠리버섯탕수🤤\n챔기름솔솔간장비빔국수입니다🩷\n휴일 다음날음 구내식당이 국룰❣️\n한주도 구내식당에서 맛있게 보내세요💚",
         "청양풍뼈있는 간장찜닭 · 얼큰한 오징어고추장찌개 · 영양만점 수제칠리버섯탕수 · 챔기름솔솔간장비빔국수"),
        ("오늘의 메뉴는 \n감칠맛듬뿍 씨푸드알리오올리오❣️\n콘크림소스에 꼭 찍어먹는 수제함바그🤤입니다\n오늘도 맛있는 구내식당에서 즐거운 하루보내세요😆",
         "감칠맛듬뿍 씨푸드알리오올리오 · 콘크림소스에 꼭 찍어먹는 수제함바그"),
        ("오늘의 메뉴는\n등촌샤브칼국수*달걀미나리볶음밥 조화🥰\n(오늘 등촌칼국수 육수와 너무 비슷하게 맛있어요🌟)\n또한 도톰야채멘치카츠❣️\n오늘의 치트키!!!\n감칠맛 듬뿍 수제냉소바만두입니다😆",
         "등촌샤브칼국수*달걀미나리볶음밥 조화 · 도톰야채멘치카츠 · 감칠맛 듬뿍 수제냉소바만두"),
        ("오늘의 메뉴는\n고추장소스로볶은~제육볶음❣️\n영양사픽수제당면달걀만두😍\n양배추쌈*우렁강된장입니다\n월요일은 구내식당밥이 국룰🌿\n밖에 날씨 폭염으로 장난 아니예요\n무더운 여름 날리러 구내식당으로 와주세요",
         "고추장소스로볶은~제육볶음 · 영양사픽수제당면달걀만두 · 양배추쌈*우렁강된장"),
        ("오늘도 좋은 하루\n보내세요🌿\n구내식당이 국룰", "오늘도 좋은 하루 보내세요"),
    ])
    func menu(text: String, expected: String) { #expect(CafeteriaParser.menu(text) == expected) }

    @Test func buildsWeek() {
        let posts = [
            post(1, "10월 2째주 주간메뉴표(대덕점)", Day(2026, 10, 2)!, text: "다음주는 10월5일 9일은 각각 개천절,한글날 휴일로인해\n구내식당운영이 없음을 알려드려요", images: 1),
            post(2, "10월 6일 화요일 중식입니다💕", Day(2026, 10, 6)!, 600, text: "오늘의 메뉴는 옛글"),
            post(3, "10월 6일 화요일 중식입니다💕", Day(2026, 10, 6)!, 680, text: "오늘의 메뉴는 찜닭", images: 3),
        ]
        let week = CafeteriaWeek(posts: posts, monday: Day(2026, 10, 5)!)
        #expect(week.menu?.label == "10월 2째주")
        #expect(week.menu?.photo?.aspectRatio == 2)
        #expect(week.days.map(\.isHoliday) == [true, false, false, false, true])
        #expect(week.days[0].holidayName == "개천절")
        #expect(week.days[1].lunch?.photos.count == 3)
        #expect(week.days[1].lunch?.menu == "찜닭")
        #expect(week.days[1].title == "10월 6일 화요일 중식")
        #expect(week.days[2].lunch == nil)
    }

    @Test func decodesPageWithMixedContent() async throws {
        let json = #"{"items":[{"id":7,"title":"10월 6일 화요일 중식","published_at":1791253200000,"contents":[{"t":"text","v":"찜닭"},{"t":"link","v":{"a":1}},{"t":"image"}]}],"has_next":false}"#
        let channel = KakaoChannel(transport: StubTransport { _ in HTTPResult(status: 200, data: Data(json.utf8)) })
        let week = try await channel.week(Day(2026, 10, 5)!)
        #expect(week.days[1].lunch?.menu == "찜닭")
    }

    @Test func reportsServerError() async {
        let channel = KakaoChannel(transport: StubTransport { _ in HTTPResult(status: 503, data: Data()) })
        await #expect(throws: MeowError("카카오 채널 응답 503")) { try await channel.week(Day(2026, 10, 5)!) }
    }
}

@MainActor @Suite struct CafeteriaModelTests {
    private final class Clock { var now = Day(2026, 12, 23)!.start.addingTimeInterval(9 * 3600) }
    private let clock = Clock()

    private func model(_ fetch: @escaping @Sendable (Day) async throws -> CafeteriaWeek = { CafeteriaWeek(posts: [], monday: $0) }) -> CafeteriaModel {
        CafeteriaModel(fetch: fetch, now: { [clock] in clock.now })
    }

    @Test func defaultDay() {
        let monday = Day(2026, 10, 5)!
        #expect([5, 7, 9, 10, 12, 2].map { CafeteriaModel.defaultDayIndex(monday: monday, today: Day(2026, 10, $0)!) } == [0, 2, 4, 0, 0, 0])
    }

    @Test func lunchTime() {
        let wednesday = Day(2026, 12, 23)!.start, saturday = Day(2026, 12, 26)!.start
        #expect([10.9, 11, 13.5, 13.6].map { CafeteriaModel.isLunchTime(wednesday.addingTimeInterval($0 * 3600)) } == [false, true, true, false])
        #expect(!CafeteriaModel.isLunchTime(saturday.addingTimeInterval(12 * 3600)))
    }

    @Test func keepsWeekWhenRefreshFails() async {
        let count = Counter()
        let model = model { monday in
            if await count.next() > 1 { throw MeowError("끊김") }
            return CafeteriaWeek(posts: [], monday: monday)
        }
        model.loadIfNeeded()
        await model.waitForSync()
        #expect(model.week != nil && model.lastSync?.failed == false)
        model.syncIfIdle()
        await model.waitForSync()
        #expect(model.week != nil && model.error == "끊김" && model.lastSync?.failed == true)
    }

    @Test func followsNewDay() {
        let model = model()
        #expect(model.dayIndex == 2)
        clock.now = Day(2026, 12, 24)!.start
        model.tick()
        #expect(model.today == Day(2026, 12, 24) && model.dayIndex == 3)
        // 다른 요일을 보고 있으면 그대로 둔다.
        model.dayIndex = 0
        clock.now = Day(2026, 12, 28)!.start
        model.tick()
        #expect(model.monday == Day(2026, 12, 21) && model.dayIndex == 0)
    }

    @Test func showsMondayInOtherWeeks() {
        let model = model()
        model.show(model.monday.adding(7))
        #expect(model.dayIndex == 0)
        model.showThisWeek()
        #expect(model.dayIndex == 2)
    }
}

actor Counter {
    private(set) var value = 0
    func next() -> Int {
        value += 1
        return value
    }
}

@Suite struct ZoomTests {
    @Test func keepsPointInPlace() {
        var zoom = Zoom()
        let point = CGPoint(x: 100, y: -40)
        zoom.magnify(by: 2, around: point)
        // 화면 위치 = 이미지 위 거리 × 배율 + 옮긴 거리.
        #expect(100 * zoom.scale + zoom.offset.width == 100)
        #expect(-40 * zoom.scale + zoom.offset.height == -40)
    }

    @Test func staysInRangeAndRecenters() {
        var zoom = Zoom()
        zoom.magnify(by: 100, around: .zero)
        #expect(zoom.scale == 5)
        zoom.offset = CGSize(width: 300, height: 10)
        zoom.magnify(by: 0.01, around: CGPoint(x: 5, y: 5))
        #expect(zoom == Zoom())
    }
}

@Suite struct PhotoCacheTests {
    @Test func survivesRestart() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = "https://k.example/a.jpg"
        let online = ImageLoader(token: nil, transport: StubTransport { _ in HTTPResult(status: 200, data: Data("img".utf8)) }, folder: folder)
        #expect(await online.cached(url) == nil)
        #expect(await online.data(url) == Data("img".utf8))
        let offline = ImageLoader(token: nil, transport: StubTransport { _ in HTTPResult(status: 500, data: Data()) }, folder: folder)
        #expect(await offline.data(url) == Data("img".utf8))
        #expect(await offline.data("https://k.example/b.jpg") == nil)
    }
}
