import Foundation

/// Supabase Realtime(Phoenix 채널) 메시지 만들기 · 읽기.
enum PhoenixMessage: Equatable {
    /// 구독 성공.
    case joined
    /// 구독 거절 · 채널 종료. 다시 연결해야 한다.
    case closed
    case broadcast(event: String, payload: Data)
    case other

    static func join(_ topic: String) -> String {
        encode(topic: "realtime:\(topic)", event: "phx_join", ref: "1", payload: [
            "config": ["broadcast": ["ack": false, "self": false], "presence": ["key": ""], "postgres_changes": [Any](), "private": false],
        ])
    }

    static func heartbeat(_ ref: Int) -> String { encode(topic: "phoenix", event: "heartbeat", ref: "\(ref)", payload: [:]) }

    init(_ text: String, topic: String) {
        self = .other
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              json["topic"] as? String == "realtime:\(topic)" else { return }
        let payload = json["payload"] as? [String: Any]
        switch json["event"] as? String {
        case "phx_reply" where json["ref"] as? String == "1": self = payload?["status"] as? String == "ok" ? .joined : .closed
        case "phx_error", "phx_close": self = .closed
        case "broadcast":
            guard let event = payload?["event"] as? String, let body = payload?["payload"] as? [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: body) else { return }
            self = .broadcast(event: event, payload: data)
        default: break
        }
    }

    private static func encode(topic: String, event: String, ref: String, payload: [String: Any]) -> String {
        let object: [String: Any] = ["topic": topic, "event": event, "payload": payload, "ref": ref, "join_ref": "1"]
        return String(decoding: (try? JSONSerialization.data(withJSONObject: object)) ?? Data(), as: UTF8.self)
    }
}

public enum RealtimeSignal: Sendable {
    case notice(Notice)
    /// 끊겼다가 다시 붙었다. 그동안 놓친 것은 전체 조회로 채운다.
    case reconnected
}

public protocol RealtimeListening: Sendable {
    func signals(topic: String, login: String) -> AsyncStream<RealtimeSignal>
}

/// 내 알림 채널을 듣는다. 끊기면 스스로 다시 붙는다.
public struct RealtimeListener: RealtimeListening {
    private let config: SupabaseConfig
    private static let heartbeat = Duration.seconds(25)

    public init(config: SupabaseConfig) { self.config = config }

    static func endpoint(_ config: SupabaseConfig) -> URL? {
        guard var parts = URLComponents(string: config.url), parts.scheme == "https" else { return nil }
        parts.scheme = "wss"
        parts.path = "/realtime/v1/websocket"
        parts.queryItems = [URLQueryItem(name: "apikey", value: config.key), URLQueryItem(name: "vsn", value: "1.0.0")]
        return parts.url
    }

    public func signals(topic: String, login: String) -> AsyncStream<RealtimeSignal> {
        AsyncStream { continuation in
            let task = Task {
                guard let url = Self.endpoint(config) else { return continuation.finish() }
                var joinedBefore = false
                var delay = 1.0
                while !Task.isCancelled {
                    let joined = await Self.listen(url, topic: topic) { message in
                        switch message {
                        case .joined:
                            if joinedBefore { continuation.yield(.reconnected) }
                            joinedBefore = true
                        case .broadcast(let event, let payload):
                            if let notice = RealtimeEvent.notice(event: event, payload: payload, login: login) {
                                continuation.yield(.notice(notice))
                            }
                        case .closed, .other: break
                        }
                    }
                    delay = joined ? 1 : min(delay * 2, 60)
                    try? await Task.sleep(for: .seconds(delay))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// 연결 하나를 끊길 때까지 듣는다. 구독에 성공한 적이 있으면 true.
    private static func listen(_ url: URL, topic: String, onMessage: (PhoenixMessage) -> Void) async -> Bool {
        let socket = URLSession.shared.webSocketTask(with: url)
        socket.resume()
        // 응답이 없으면 끊긴 것으로 보고 소켓을 닫아 receive 를 깨운다.
        let pulse = Task {
            var ref = 2
            while !Task.isCancelled {
                try await Task.sleep(for: heartbeat)
                do { try await socket.send(.string(PhoenixMessage.heartbeat(ref))) } catch { return socket.cancel() }
                ref += 1
            }
        }
        defer {
            pulse.cancel()
            socket.cancel(with: .goingAway, reason: nil)
        }
        var joined = false
        return await withTaskCancellationHandler {
            do {
                try await socket.send(.string(PhoenixMessage.join(topic)))
                while true {
                    guard case .string(let text) = try await socket.receive() else { continue }
                    let message = PhoenixMessage(text, topic: topic)
                    if message == .joined { joined = true }
                    if message == .closed { return joined }
                    onMessage(message)
                }
            } catch {
                return joined
            }
        } onCancel: { socket.cancel() }
    }
}
