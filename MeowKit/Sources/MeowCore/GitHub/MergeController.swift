import Foundation
import Observation

public protocol MergeService: Sendable {
    func mergeState(prURL: String) async throws -> MergeState
    func merge(pullRequestID: String, method: MergeMethod, message: MergeMessage?) async throws
}

extension GitHubClient: MergeService {}

/// 내 PR 의 머지 바 상태. 상세를 열 때 조회하고, 대시보드를 새로 받을 때마다 다시 조회한다.
@MainActor @Observable
public final class MergeController {
    enum Action: Equatable {
        case idle, merging, merged
        case failed(String)
    }

    struct Entry {
        var state: MergeState?
        var loadError: String?
        var generation: Int
        var action = Action.idle
        var chosen: MergeMethod?
    }

    /// 머지 바에 그릴 내용.
    public struct Bar: Equatable, Sendable {
        public enum Tone: Sendable { case ready, blocked, neutral, error }

        public var title: String
        public var subtitle: String
        public var tone: Tone
        public var method: MergeMethod?
        public var methods: [MergeMethod] = []
        public var isEnabled = false
        public var isMerging = false
        /// 머지한 뒤에는 버튼을 숨긴다.
        public var isMerged = false

        public var buttonLabel: String { method.map { "\($0.label) 머지" } ?? "PR 머지" }
        public var canChooseMethod: Bool { methods.count > 1 && !isMerging }
    }

    private var entries: [String: Entry] = [:]
    /// 대시보드를 새로 받은 횟수. 지난 회차에 조회한 상태는 다시 받는다.
    public private(set) var generation = 0

    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let service: any MergeService
    @ObservationIgnored private let onMerged: @MainActor () -> Void
    @ObservationIgnored private let retryDelay: Duration
    @ObservationIgnored private let mergedHold: Duration
    private static let maxRetries = 5

    /// - Parameter onMerged: '머지했어요' 를 잠깐 보여 준 뒤 불린다.
    public init(service: any MergeService, retryDelay: Duration = .seconds(3), mergedHold: Duration = .seconds(1.5),
                onMerged: @escaping @MainActor () -> Void) {
        self.service = service
        self.retryDelay = retryDelay
        self.mergedHold = mergedHold
        self.onMerged = onMerged
    }

    isolated deinit { tasks.values.forEach { $0.cancel() } }

    public func dashboardRefreshed() { generation += 1 }

    public func ensureLoaded(_ url: String) {
        if tasks[url] != nil { return }
        if let entry = entries[url] {
            if entry.action == .merging || entry.action == .merged { return }
            if entry.generation == generation, entry.state != nil, entry.loadError == nil { return }
        }
        tasks[url] = Task { [weak self] in
            await self?.load(url)
            // 그 사이 머지를 눌렀으면 자리는 머지 작업의 것이다.
            if !Task.isCancelled { self?.tasks[url] = nil }
        }
    }

    public func choose(_ method: MergeMethod, for url: String) { entries[url]?.chosen = method }

    public func defaultMessage(_ method: MergeMethod, for url: String) -> MergeMessage? {
        entries[url]?.state?.defaultMessage(method)
    }

    public func merge(_ url: String, method: MergeMethod, message: MergeMessage?) {
        guard let entry = entries[url], let state = entry.state, entry.action != .merging, entry.action != .merged else { return }
        entries[url]?.action = .merging
        tasks[url]?.cancel()
        // 화면이 닫혀도 머지 요청은 끝까지 보낸다.
        tasks[url] = Task { [service, mergedHold] in
            do {
                try await service.merge(pullRequestID: state.id, method: method, message: method == .rebase ? nil : message)
                self.entries[url]?.action = .merged
                try? await Task.sleep(for: mergedHold)
                self.onMerged()
            } catch {
                self.entries[url]?.action = .failed(error.localizedDescription)
                await self.load(url)
            }
            self.tasks[url] = nil
        }
    }

    public func bar(_ url: String) -> Bar {
        let entry = entries[url]
        let verdict = entry?.state?.verdict
        var bar = Bar(title: "머지 가능 여부 확인 중…", subtitle: "GitHub 에서 상태를 불러오고 있어요", tone: .neutral,
                      method: entry?.state?.method(chosen: entry?.chosen), methods: entry?.state?.allowedMethods ?? [])
        if let verdict {
            bar.title = verdict.title
            bar.subtitle = verdict.subtitle
            bar.tone = switch verdict.tone {
            case .ready: .ready
            case .blocked: .blocked
            case .checking: .neutral
            }
            bar.isEnabled = verdict.enabled && bar.method != nil
        }
        if let error = entry?.loadError {
            (bar.title, bar.subtitle, bar.tone, bar.isEnabled) = ("머지 상태를 불러오지 못했어요", error, .error, false)
        }
        switch entry?.action {
        case .merging:
            bar.isMerging = true
            bar.isEnabled = false
        case .merged:
            bar.isMerged = true
            bar.isEnabled = false
            (bar.title, bar.subtitle, bar.tone) = ("머지했어요", "\(bar.method?.label ?? "") 머지 완료 · 곧 목록에서 빠져요", .ready)
        case .failed(let message):
            (bar.title, bar.subtitle, bar.tone) = ("머지하지 못했어요", message, .error)
        case .idle, nil: break
        }
        return bar
    }

    func wait(_ url: String) async { await tasks[url]?.value }

    /// GitHub 이 아직 계산 중이면 잠시 뒤 다시 묻는다.
    private func load(_ url: String) async {
        for attempt in 0...Self.maxRetries {
            if attempt > 0 {
                try? await Task.sleep(for: retryDelay)
                if Task.isCancelled { return }
            }
            let generation = generation
            let result: Result<MergeState, any Error>
            do { result = .success(try await service.mergeState(prURL: url)) } catch { result = .failure(error) }
            if Task.isCancelled { return }
            var entry = entries[url] ?? Entry(generation: generation)
            // 새로 받은 회차에서는 지난 머지 실패 문구를 지운다.
            if entry.generation != generation, case .failed = entry.action { entry.action = .idle }
            entry.generation = generation
            switch result {
            case .success(let state): (entry.state, entry.loadError) = (state, nil)
            case .failure(let error): entry.loadError = error.localizedDescription
            }
            entries[url] = entry
            guard entry.loadError == nil, entry.state?.verdict.retry == true else { return }
        }
    }
}
