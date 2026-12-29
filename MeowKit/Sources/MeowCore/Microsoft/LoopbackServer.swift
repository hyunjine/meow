#if os(macOS)
import Foundation
import Network

/// 브라우저 로그인이 끝나고 돌아올 주소(`http://localhost:{포트}`)를 잠깐 여는 작은 서버. 이 맥 안에서만 닿는다.
public final class LoopbackServer: Sendable {
    private static let page = """
    <!doctype html><html lang="ko"><head><meta charset="utf-8"><title>Meow</title><style>
    body{margin:0;height:100vh;display:grid;place-items:center;background:#f5f5f7;color:#1d1d1f;font-family:-apple-system,sans-serif;text-align:center}
    h1{font-size:22px;margin:0 0 8px}p{margin:0;color:#6e6e73;font-size:15px}
    </style></head><body><main><h1>Meow 로그인 처리 완료</h1><p>이 탭은 닫아도 돼요.</p></main></body></html>
    """

    private let queue = DispatchQueue(label: "meow.loopback")
    private let results: AsyncStream<[String: String]>
    private let continuation: AsyncStream<[String: String]>.Continuation

    public init() { (results, continuation) = AsyncStream.makeStream() }

    /// 서버를 열어 `body` 에 포트를 넘기고, 로그인 결과가 담긴 첫 요청의 쿼리를 돌려준다.
    public func run(_ body: @Sendable (UInt16) async throws -> Void) async throws -> [String: String] {
        let v4 = try await listen("127.0.0.1", port: .any)
        defer { v4.cancel() }
        // 브라우저가 localhost 를 IPv6 로 먼저 찾을 수 있어 같은 포트를 함께 연다. 못 열어도 IPv4 로 다시 온다.
        let v6 = try? await listen("::1", port: v4.port!)
        defer { v6?.cancel() }
        try await body(v4.port!.rawValue)
        for await result in results { return result }
        throw CancellationError()
    }

    private func listen(_ host: NWEndpoint.Host, port: NWEndpoint.Port) async throws -> NWListener {
        let parameters = NWParameters.tcp
        // IPv4 와 IPv6 가 같은 포트를 나눠 쓰게 한다.
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: host, port: port)
        let listener = try NWListener(using: parameters)
        let (states, state) = AsyncThrowingStream<Void, any Error>.makeStream()
        listener.stateUpdateHandler = {
            switch $0 {
            case .ready: state.yield()
            case .failed(let error), .waiting(let error): state.finish(throwing: error)
            case .cancelled: state.finish()
            default: break
            }
        }
        listener.newConnectionHandler = { [self] in
            $0.start(queue: queue)
            receive($0, Data())
        }
        listener.start(queue: queue)
        do {
            for try await _ in states { return listener }
            throw CancellationError()
        } catch {
            listener.cancel()
            throw error
        }
    }

    private func receive(_ connection: NWConnection, _ received: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [self] data, _, isComplete, error in
            let received = received + (data ?? Data())
            guard received.range(of: Data("\r\n\r\n".utf8)) != nil else {
                if isComplete || error != nil || received.count > 65_536 { connection.cancel() } else { receive(connection, received) }
                return
            }
            let target = String(decoding: received, as: UTF8.self).split(separator: " ").dropFirst().first.map(String.init) ?? ""
            let items = URLComponents(string: target.replacingOccurrences(of: "+", with: "%20"))?.queryItems ?? []
            let parameters = Dictionary(items.map { ($0.name, $0.value ?? "") }) { first, _ in first }
            // 파비콘처럼 로그인 결과가 아닌 요청은 무시한다.
            let isResult = parameters["code"] != nil || parameters["error"] != nil
            let body = isResult ? Self.page : ""
            let head = "HTTP/1.1 \(isResult ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\n"
                + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data((head + body).utf8), completion: .contentProcessed { [continuation] _ in
                connection.cancel()
                // 완료 페이지를 다 보낸 뒤에 알린다. 먼저 알리면 서버가 닫혀 페이지가 뜨지 않는다.
                if isResult { continuation.yield(parameters) }
            })
        }
    }
}
#endif
