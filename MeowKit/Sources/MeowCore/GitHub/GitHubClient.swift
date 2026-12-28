import Foundation

/// 원인별 안내를 하기 위해 구분하는 GitHub API 실패.
public enum GitHubError: LocalizedError, Sendable, Equatable {
    /// 토큰 만료 · 무효 · 권한 부족. 토큰을 바꿔야 한다.
    case unauthorized(status: Int, detail: String)
    case rateLimited(remaining: Int?, limit: Int?, resetAt: Date?, detail: String)
    case http(status: Int, detail: String)
    /// GraphQL 이 HTTP 200 으로 돌려준 오류 원문 (머지 거절 등).
    case graphQL(message: String)

    public var errorDescription: String? {
        switch self {
        case .unauthorized(_, let detail), .rateLimited(_, _, _, let detail), .http(_, let detail): detail
        case .graphQL(let message): message
        }
    }
}

public struct GitHubClient: Sendable {
    private static let endpoint = URL(string: "https://api.github.com/graphql")!

    private let token: String
    private let transport: any HTTPTransport

    public init(token: String, transport: any HTTPTransport = URLSessionTransport.shared) {
        self.token = token
        self.transport = transport
    }

    /// GraphQL 쿼리를 실행하고 `data` 를 돌려준다.
    public func query<T: Decodable>(_ query: String, variables: [String: String] = [:], as type: T.Type = T.self) async throws -> T {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Meow", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONEncoder().encode(Request(query: query, variables: variables))

        let response = try await transport.send(request)
        guard response.isSuccess else { throw Self.failure(response) }

        // 오류가 있으면 data 모양이 요청과 다를 수 있어 오류부터 따로 본다.
        let decoder = JSONDecoder()
        if let errors = try decoder.decode(Errors.self, from: response.data).errors, !errors.isEmpty {
            let detail = errors.map(\.message).joined(separator: ", ")
            // GraphQL 은 rate limit · 권한 부족도 HTTP 200 + errors[].type 으로 내려준다.
            if errors.contains(where: { $0.type == "RATE_LIMITED" }) { throw Self.rateLimited(response, detail) }
            if errors.contains(where: { $0.type == "INSUFFICIENT_SCOPES" }) { throw GitHubError.unauthorized(status: response.status, detail: detail) }
            throw GitHubError.graphQL(message: detail)
        }
        guard let data = try decoder.decode(Payload<T>.self, from: response.data).data else {
            throw GitHubError.graphQL(message: "GitHub 이 빈 응답을 보냈어요")
        }
        return data
    }

    private static func failure(_ response: HTTPResult) -> GitHubError {
        let body = response.text
        let detail = "GitHub API \(response.status): \(body.prefix(300))"
        // 403 은 권한 부족과 rate limit(1차: remaining=0, 2차: retry-after · 본문 문구) 둘 다에 쓰인다.
        let limited = response.status == 429 || (response.status == 403 && (
            response.header("x-ratelimit-remaining") == "0"
                || response.header("retry-after") != nil
                || body.localizedCaseInsensitiveContains("rate limit")))
        if limited { return rateLimited(response, detail) }
        if response.status == 401 || response.status == 403 { return .unauthorized(status: response.status, detail: detail) }
        return .http(status: response.status, detail: detail)
    }

    private static func rateLimited(_ response: HTTPResult, _ detail: String) -> GitHubError {
        let reset = response.header("x-ratelimit-reset").flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
        let retry = response.header("retry-after").flatMap(Double.init).map { Date.now.addingTimeInterval($0) }
        return .rateLimited(
            remaining: response.header("x-ratelimit-remaining").flatMap { Int($0) },
            limit: response.header("x-ratelimit-limit").flatMap { Int($0) },
            resetAt: reset ?? retry,
            detail: detail)
    }

    private struct Request: Encodable {
        let query: String
        let variables: [String: String]
    }

    private struct Errors: Decodable {
        struct Item: Decodable {
            let message: String
            let type: String?
        }
        let errors: [Item]?
    }

    private struct Payload<T: Decodable>: Decodable { let data: T? }
}

/// 본문에 붙여 넣은 GitHub 첨부 이미지 주소 다루기.
public enum GitHubAttachment {
    /// 토큰을 붙여야 받을 수 있는 첨부 이미지인지. 토큰이 새지 않도록 https + github.com 일 때만 true.
    public static func needsToken(_ url: String) -> Bool {
        guard let parsed = URLComponents(string: url.trimmed), parsed.scheme?.lowercased() == "https",
              parsed.host?.lowercased() == "github.com", parsed.port == nil || parsed.port == 443
        else { return false }
        let segments = parsed.path.split(separator: "/")
        return (segments.count >= 2 && segments[0] == "user-attachments")
            || (segments.count >= 4 && segments[2] == "assets")
    }

    /// 리디렉션 `Location` 을 절대 주소로. 서명된 S3 주소라 이어지는 요청에는 토큰을 붙이지 않는다.
    public static func redirect(from base: String, location: String?) -> URL? {
        guard let location = location?.nonBlank, let base = URL(string: base) else { return nil }
        return URL(string: location, relativeTo: base)?.absoluteURL
    }
}
