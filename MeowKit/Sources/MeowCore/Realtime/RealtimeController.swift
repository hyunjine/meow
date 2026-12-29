import Foundation
import Observation

public protocol SubscriptionSyncing: Sendable {
    func sync(favorites: [String]) async throws -> MeowSubscription
}

extension SubscriptionClient: SubscriptionSyncing {}

/// 즐겨찾기가 바뀔 때마다 서버에 알리고, 받은 채널을 듣는다.
@MainActor @Observable
public final class RealtimeController {
    /// 목록 위 주황 배너의 본문.
    public private(set) var warning: String?

    @ObservationIgnored public var onSignal: @MainActor (RealtimeSignal) -> Void = { _ in }

    @ObservationIgnored private let client: any SubscriptionSyncing
    @ObservationIgnored private let listener: any RealtimeListening
    @ObservationIgnored private let settle: Duration
    @ObservationIgnored private let firstRetry: Duration
    @ObservationIgnored private var synced: [String]?
    @ObservationIgnored private var topic: String?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var listenTask: Task<Void, Never>?

    /// - Parameter settle: 여러 개를 이어서 고르면 마지막 상태만 보내려고 기다리는 시간.
    public init(client: any SubscriptionSyncing, listener: any RealtimeListening, settle: Duration = .seconds(1),
                firstRetry: Duration = .seconds(30)) {
        self.client = client
        self.listener = listener
        self.settle = settle
        self.firstRetry = firstRetry
    }

    isolated deinit {
        syncTask?.cancel()
        listenTask?.cancel()
    }

    /// 같은 목록이면 아무것도 하지 않는다. 순서만 바뀐 것도 같은 목록이다.
    public func update(favorites: [String], login: String) {
        let repos = favorites.sorted()
        guard repos != synced else { return }
        synced = repos
        syncTask?.cancel()
        syncTask = Task { [client, settle, firstRetry, weak self] in
            try? await Task.sleep(for: settle)
            var retry = firstRetry
            while !Task.isCancelled {
                do {
                    let result = try await client.sync(favorites: repos)
                    if Task.isCancelled { return }
                    self?.warning = result.repos?.warning
                    self?.listen(result.topic, login: login)
                    return
                } catch {
                    if Task.isCancelled { return }
                    self?.warning = "알림 서버에 연결하지 못했어요. 잠시 뒤 다시 시도할게요"
                    try? await Task.sleep(for: retry)
                    retry = min(retry * 2, .seconds(600))
                }
            }
        }
    }

    private func listen(_ topic: String, login: String) {
        guard topic != self.topic else { return }
        self.topic = topic
        listenTask?.cancel()
        listenTask = Task { [listener, weak self] in
            for await signal in listener.signals(topic: topic, login: login) { self?.onSignal(signal) }
        }
    }
}
