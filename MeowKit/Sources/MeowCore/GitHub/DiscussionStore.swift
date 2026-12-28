import Foundation
import Observation

/// 상세의 댓글 · 리뷰를 항목별로 보관한다. 화면이 살아 있는 동안 유지된다.
@MainActor @Observable
public final class DiscussionStore {
    public struct Entry: Sendable {
        var updatedAt: String
        /// 다시 받는 중이거나 실패해도 이전 내용을 그대로 보여 준다.
        public internal(set) var data: Discussion?
        public internal(set) var isLoading = false
        public internal(set) var error: String?
    }

    public private(set) var entries: [String: Entry] = [:]
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let load: @Sendable (DiscussionTarget) async throws -> Discussion

    public init(load: @escaping @Sendable (DiscussionTarget) async throws -> Discussion) { self.load = load }

    isolated deinit { tasks.values.forEach { $0.cancel() } }

    /// 처음이거나, 항목이 갱신됐거나, 지난번에 실패했으면 받는다.
    public func ensureLoaded(_ target: DiscussionTarget) {
        if let entry = entries[target.url], entry.updatedAt == target.updatedAt, entry.isLoading || entry.error == nil { return }
        reload(target)
    }

    public func reload(_ target: DiscussionTarget) {
        tasks[target.url]?.cancel()
        entries[target.url] = Entry(updatedAt: target.updatedAt, data: entries[target.url]?.data, isLoading: true)
        tasks[target.url] = Task { [load, weak self] in
            let result: Result<Discussion, any Error>
            do { result = .success(try await load(target)) } catch { result = .failure(error) }
            guard !Task.isCancelled, let self else { return }
            entries[target.url]?.isLoading = false
            switch result {
            case .success(let data): entries[target.url]?.data = data
            case .failure(let error): entries[target.url]?.error = error.localizedDescription
            }
        }
    }

    /// 받는 중이면 끝날 때까지 기다린다.
    func wait(_ url: String) async { await tasks[url]?.value }
}
