import Foundation
import Observation

/// 구내 식당 화면 상태. 평일 점심에는 이번 주를 5분마다 다시 받는다.
@MainActor @Observable
public final class CafeteriaModel {
    private static let refreshInterval: TimeInterval = 300

    public private(set) var today: Day
    public private(set) var monday: Day
    /// 보고 있는 요일 (월 = 0).
    public var dayIndex: Int
    public private(set) var weeks: [Day: CafeteriaWeek] = [:]
    public private(set) var errors: [Day: String] = [:]
    public private(set) var lastSync: (at: Date, failed: Bool)?
    private var loads: [Day: Task<Void, Never>] = [:]

    @ObservationIgnored private var fetchedAt: [Day: Date] = [:]
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private let fetch: @Sendable (Day) async throws -> CafeteriaWeek
    @ObservationIgnored private let now: () -> Date

    public init(fetch: @escaping @Sendable (Day) async throws -> CafeteriaWeek, now: @escaping () -> Date = { .now }) {
        self.fetch = fetch
        self.now = now
        let today = Day(now())
        self.today = today
        monday = today.monday
        dayIndex = Self.defaultDayIndex(monday: today.monday, today: today)
    }

    isolated deinit { timer?.cancel() }

    public var week: CafeteriaWeek? { weeks[monday] }
    public var error: String? { errors[monday] }
    public var isLoading: Bool { loads[monday] != nil }

    /// 보고 있는 주에 오늘이 있으면 오늘, 아니면 월요일.
    static func defaultDayIndex(monday: Day, today: Day) -> Int {
        let index = today.days(since: monday)
        return (0..<5).contains(index) ? index : 0
    }

    /// 앱을 켤 때 한 번 부른다. 어느 화면에 있든 점심 메뉴를 자동으로 받는다.
    public func start() {
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                self?.tick()
            }
        }
    }

    func tick() {
        rollToday()
        if Self.isLunchTime(now()) { loadIfStale(today.monday) }
    }

    static func isLunchTime(_ date: Date) -> Bool {
        let day = Day(date)
        let minutes = Int(date.timeIntervalSince(day.start) / 60)
        return day.weekday < 5 && (660...810).contains(minutes)
    }

    /// 화면이 보일 때.
    public func loadIfNeeded() {
        rollToday()
        loadIfStale(monday)
    }

    /// 보고 있는 주를 다시 받는다.
    public func syncIfIdle() {
        rollToday()
        load(monday)
    }

    public func waitForSync() async { await loads[monday]?.value }

    public func show(_ monday: Day) {
        rollToday()
        self.monday = monday
        dayIndex = Self.defaultDayIndex(monday: monday, today: today)
        // 다른 주는 한 번 받으면 다시 받지 않는다.
        if monday == today.monday { loadIfStale(monday) } else if weeks[monday] == nil { load(monday) }
    }

    public func showThisWeek() { show(Day(now()).monday) }

    private func loadIfStale(_ monday: Day) {
        if weeks[monday] == nil || now().timeIntervalSince(fetchedAt[monday] ?? .distantPast) >= Self.refreshInterval { load(monday) }
    }

    private func load(_ monday: Day) {
        guard loads[monday] == nil else { return }
        loads[monday] = Task { [fetch, weak self] in
            let result: Result<CafeteriaWeek, any Error>
            do { result = .success(try await fetch(monday)) } catch { result = .failure(error) }
            guard let self else { return }
            loads[monday] = nil
            let at = now()
            switch result {
            case .success(let week):
                (weeks[monday], errors[monday], fetchedAt[monday], lastSync) = (week, nil, at, (at, false))
            case .failure(let error):
                (errors[monday], lastSync) = (error.localizedDescription, (at, true))
            }
        }
    }

    /// 앱을 켜 둔 채 날짜가 바뀌면 '오늘' 표시와, 이번 주를 보던 화면을 함께 옮긴다.
    private func rollToday() {
        let next = Day(now())
        guard next != today else { return }
        let wasCurrent = monday == today.monday, wasToday = dayIndex == today.days(since: monday)
        today = next
        if wasCurrent, wasToday, next.weekday < 5 {
            monday = next.monday
            dayIndex = next.weekday
        }
    }
}
