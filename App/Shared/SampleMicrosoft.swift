#if DEBUG
import Foundation
import MeowCore

/// 개발용: `MEOW_SAMPLE` 을 켜면 계정 없이 예시 데이터로 GitHub · 주간 보고 · 출근 화면을 본다 (구내 식당은 그대로). 쓰던 설정 · 키체인을 쓰지 않는다.
struct SampleMicrosoft: HTTPTransport, RefreshTokenStore {
    static let isOn = ProcessInfo.processInfo.environment["MEOW_SAMPLE"] != nil

    func load() async -> StoredRefreshToken? { StoredRefreshToken(account: "me@corp.example", refreshToken: "sample") }
    func save(_ token: StoredRefreshToken) async throws {}
    func clear() async {}

    func send(_ request: URLRequest) async throws -> HTTPResult {
        let path = request.url!.path
        if path.hasSuffix("/token") { return ok(#"{"access_token":"sample","refresh_token":"sample","expires_in":3600}"#) }
        if path.hasSuffix("/me") { return ok(#"{"userPrincipalName":"me@corp.example"}"#) }
        if path.hasSuffix("/calendars") { return ok(#"{"value":[{"id":"c","name":"TeamAIVN"}]}"#) }
        if path.hasSuffix("/calendarView") { return ok(events) }
        return HTTPResult(status: 404, data: Data("{}".utf8))
    }

    private var events: String {
        let monday = Day.today.monday
        let samples = [
            (0, 1, "휴가(김민서)"), (1, 1, "오후반차(박지훈) 13:00-17:00"), (1, 1, "출장(이수아 WWDC 참석)"),
            (2, 1, "건강검진(최도윤)"), (4, 1, "오전반차(정하늘)"), (2, 1, "휴가(김민서)"),
        ]
        let items = samples.map { start, length, subject in
            #"{"subject":"\#(subject)","isAllDay":true,"start":{"dateTime":"\#(monday.adding(start))T00:00:00"},"end":{"dateTime":"\#(monday.adding(start + length))T00:00:00"}}"#
        }
        return "{\"value\":[\(items.joined(separator: ","))]}"
    }

    private func ok(_ json: String) -> HTTPResult { HTTPResult(status: 200, data: Data(json.utf8)) }
}
#endif
