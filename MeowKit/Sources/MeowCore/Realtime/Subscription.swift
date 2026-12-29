import Foundation

/// 레포 하나의 웹훅 상태. 값은 supabase/functions/meow-subscriptions/webhooks.ts 의 RepoStatus.
public struct RepoWebhook: Codable, Equatable, Sendable {
    public var repo: String
    public var status: String
}

/// `topic` 은 내 알림이 오는 실시간 채널 이름. GitHub 토큰으로 본인을 확인한 뒤에만 받는다.
public struct MeowSubscription: Decodable, Equatable, Sendable {
    public var topic: String
    public var repos: [RepoWebhook]?
}

/// 즐겨찾기 레포를 서버에 등록한다. 서버는 이 레포들의 알림만 보내고, 웹훅이 없으면 이 요청의 토큰으로 만든다.
public struct SubscriptionClient: Sendable {
    let config: SupabaseConfig
    /// 기기 종류(`mac` · `ios`). 기기마다 목록이 달라 서버가 따로 저장한다.
    let device: String
    let githubToken: String
    let transport: any HTTPTransport

    public init(config: SupabaseConfig, device: String, githubToken: String, transport: any HTTPTransport = URLSessionTransport.shared) {
        self.config = config
        self.device = device
        self.githubToken = githubToken
        self.transport = transport
    }

    public func sync(favorites: [String]) async throws -> MeowSubscription {
        struct Body: Encodable {
            let client: String
            let repos: [String]
        }
        guard let base = URL(string: config.url) else { throw MeowError("알림 서버 주소가 올바르지 않아요") }
        var request = URLRequest(url: base.appending(path: "functions/v1/meow-subscriptions"))
        request.httpMethod = "POST"
        request.setValue(config.key, forHTTPHeaderField: "apikey")
        request.setValue(githubToken, forHTTPHeaderField: "X-GitHub-Token")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(client: device, repos: favorites))
        let response = try await transport.send(request)
        guard response.isSuccess else { throw MeowError("알림 서버 오류 \(response.status): \(response.text.prefix(200))") }
        return try JSONDecoder().decode(MeowSubscription.self, from: response.data)
    }
}

extension [RepoWebhook] {
    /// 실시간 알림을 받을 수 없는 레포 안내. 모두 정상이면 nil.
    public var warning: String? {
        func names(_ statuses: Set<String>) -> String? {
            filter { statuses.contains($0.status) }.map { repoShortName($0.repo) }.joined(separator: ", ").nonBlank
        }
        return [
            names(["no_admin"]).map { "\($0): 관리자 권한이 없어 웹훅을 등록하지 못했어요" },
            names(["not_found", "error"]).map { "\($0): 웹훅을 확인하지 못했어요" },
        ].compactMap { $0 }.joined(separator: "\n").nonBlank
    }
}
