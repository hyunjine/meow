import Foundation

public struct GraphError: LocalizedError, Equatable {
    public let status: Int
    public let message: String
    public var errorDescription: String? { message }
}

/// 문서를 읽은 뒤 저장하기 전에 다른 사람이 고쳤다 (412).
public struct DocumentChanged: Error {}
/// 다른 사람이 편집 중이라 저장할 수 없다 (423).
public struct DocumentLocked: Error {}

struct DriveFile: Sendable {
    let data: Data
    let eTag: String
}

/// Microsoft Graph v1.0. 401 이면 토큰을 새로 받아 한 번만 다시 시도한다.
public struct GraphClient: Sendable {
    private static let base = "https://graph.microsoft.com/v1.0"

    private let tokens: any TokenProvider
    private let transport: any HTTPTransport

    public init(tokens: any TokenProvider, transport: any HTTPTransport = URLSessionTransport.shared) {
        self.tokens = tokens
        self.transport = transport
    }

    /// - Parameter path: `/me/…` 같은 상대 경로나 `@odata.nextLink` 의 절대 주소.
    func get<T: Decodable>(_ path: String, headers: [String: String] = [:], as type: T.Type = T.self) async throws -> T {
        let response = try await send("GET", path, headers: headers)
        guard response.isSuccess else { throw Self.failure(response) }
        return try JSONDecoder().decode(T.self, from: response.data)
    }

    /// 다음 쪽을 따라가며 모은다.
    func all<T: Decodable>(_ path: String, headers: [String: String] = [:], maxPages: Int = 10, of type: T.Type = T.self) async throws -> [T] {
        var items: [T] = []
        var next: String? = path
        for _ in 0..<maxPages {
            guard let path = next else { break }
            let page = try await get(path, headers: headers, as: Page<T>.self)
            items += page.value
            next = page.nextLink
        }
        return items
    }

    func download(drive: String, item: String) async throws -> DriveFile {
        struct Meta: Decodable {
            let eTag: String?
            let url: String?
            enum CodingKeys: String, CodingKey {
                case eTag
                case url = "@microsoft.graph.downloadUrl"
            }
        }
        // $select 를 쓰면 내려받기 주소가 빠져서 전체를 받는다.
        let meta = try await get("/drives/\(drive)/items/\(item)", as: Meta.self)
        guard let url = meta.url.flatMap(URL.init) else { throw GraphError(status: 0, message: "문서를 내려받을 주소가 없어요") }
        // 이미 인증된 짧은 주소라 토큰을 붙이지 않는다.
        let response = try await transport.send(URLRequest(url: url))
        guard response.isSuccess else { throw Self.failure(response) }
        return DriveFile(data: response.data, eTag: meta.eTag ?? "")
    }

    /// 읽은 뒤 바뀌지 않았을 때만 덮어쓴다. 새 eTag 를 돌려준다.
    func upload(drive: String, item: String, data: Data, ifMatch eTag: String) async throws -> String? {
        struct Saved: Decodable { let eTag: String? }
        let response = try await send("PUT", "/drives/\(drive)/items/\(item)/content",
                                      headers: ["If-Match": eTag, "Content-Type": "application/octet-stream"], body: data)
        switch response.status {
        case 200..<300: return try JSONDecoder().decode(Saved.self, from: response.data).eTag
        case 412: throw DocumentChanged()
        case 423: throw DocumentLocked()
        default: throw Self.failure(response)
        }
    }

    private func send(_ method: String, _ path: String, headers: [String: String], body: Data? = nil) async throws -> HTTPResult {
        guard let url = URL(string: path.hasPrefix("https://") ? path : Self.base + path), url.host == "graph.microsoft.com" else {
            throw MeowError("Graph 주소가 올바르지 않아요")
        }
        func attempt(refresh: Bool) async throws -> HTTPResult {
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.httpBody = body
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            request.setValue("Bearer \(try await tokens.accessToken(refresh: refresh))", forHTTPHeaderField: "Authorization")
            return try await transport.send(request)
        }
        let first = try await attempt(refresh: false)
        return first.status == 401 ? try await attempt(refresh: true) : first
    }

    private static func failure(_ response: HTTPResult) -> GraphError {
        struct Body: Decodable {
            struct Detail: Decodable { let message: String? }
            let error: Detail
        }
        let message = (try? JSONDecoder().decode(Body.self, from: response.data))?.error.message
        return GraphError(status: response.status, message: message ?? "Graph HTTP \(response.status)")
    }

    private struct Page<T: Decodable>: Decodable {
        let value: [T]
        let nextLink: String?
        enum CodingKeys: String, CodingKey {
            case value
            case nextLink = "@odata.nextLink"
        }
    }
}
