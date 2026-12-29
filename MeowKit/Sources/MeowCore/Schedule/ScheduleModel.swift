import Foundation
import Observation

/// 출근 화면 상태. 불러온 주는 앱을 끌 때까지 들고 있는다.
@MainActor @Observable
public final class ScheduleModel {
    public enum Content: Equatable, Sendable {
        case loading, calendarNotFound
        case failed(String)
        case loaded(ScheduleWeek)
    }

    public private(set) var monday = Day.today.monday
    public private(set) var today = Day.today
    public private(set) var weeks: [Day: Content] = [:]
    public private(set) var isLoading = false
    public private(set) var lastSync: (at: Date, failed: Bool)?

    @ObservationIgnored private let auth: MicrosoftAuth
    @ObservationIgnored private let loadWeek: @Sendable (Day) async throws -> ScheduleWeek
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(auth: MicrosoftAuth, loadWeek: @escaping @Sendable (Day) async throws -> ScheduleWeek) {
        self.auth = auth
        self.loadWeek = loadWeek
    }

    public var content: Content? { weeks[monday] }

    /// 화면이 보일 때 · 연결됐을 때. 보고 있는 주가 없을 때만 받는다.
    public func loadIfNeeded() {
        today = .today
        switch content {
        case nil, .failed: load()
        case .loading, .calendarNotFound, .loaded: break
        }
    }

    public func show(_ monday: Day) {
        self.monday = monday
        loadIfNeeded()
    }

    public func showThisWeek() { show(Day.today.monday) }

    /// 보고 있는 주를 다시 받는다. 받는 중이면 건너뛴다.
    public func syncIfIdle() { if !isLoading { load() } }

    public func waitForSync() async { await task?.value }

    /// 로그아웃하면 다른 계정으로 다시 들어올 수 있어 모두 버린다.
    public func reset() {
        task?.cancel()
        (task, weeks, isLoading, lastSync) = (nil, [:], false, nil)
    }

    private func load() {
        guard auth.isConnected else { return }
        task?.cancel()
        let monday = monday
        today = .today
        // 받던 다른 주의 자리표시를 지워, 돌아왔을 때 다시 받게 한다.
        weeks = weeks.filter { $0.value != .loading }
        if case .loaded = weeks[monday] {} else { weeks[monday] = .loading }
        isLoading = true
        task = Task { [loadWeek, weak self] in
            let content: Content
            do {
                content = .loaded(try await loadWeek(monday))
            } catch is CalendarNotFound {
                content = .calendarNotFound
            } catch let error as GraphError where error.status == 403 {
                content = .failed("캘린더를 읽을 권한이 없어요. Microsoft 계정에 캘린더 읽기 권한(Calendars.Read)이 필요해요")
            } catch {
                content = .failed(error.localizedDescription)
            }
            guard !Task.isCancelled, let self else { return }
            var failed = false
            if case .failed = content { failed = true }
            // 보여 주던 주가 있으면 실패해도 그대로 둔다.
            if !failed || weeks[monday] == .loading { weeks[monday] = content }
            isLoading = false
            lastSync = (.now, failed)
        }
    }
}
