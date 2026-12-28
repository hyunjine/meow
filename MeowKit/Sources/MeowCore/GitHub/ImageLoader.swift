import Foundation

/// 본문 이미지 · 프로필 사진. GitHub 첨부 이미지는 토큰으로 주소를 받은 뒤 토큰 없이 내려받는다.
public actor ImageLoader {
    private let token: String?
    private let transport: any HTTPTransport
    private let cache = NSCache<NSString, NSData>()

    public init(token: String?, transport: any HTTPTransport = URLSessionTransport.shared) {
        self.token = token
        self.transport = transport
        cache.totalCostLimit = 64 << 20
    }

    /// 실패하면 nil.
    public func data(_ url: String) async -> Data? {
        if let hit = cache.object(forKey: url as NSString) { return hit as Data }
        guard var target = URL(string: url) else { return nil }
        var token = GitHubAttachment.needsToken(url) ? token : nil
        for _ in 0..<5 {
            var request = URLRequest(url: target)
            if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            guard let response = try? await transport.send(request) else { return nil }
            if response.isSuccess {
                cache.setObject(response.data as NSData, forKey: url as NSString, cost: response.data.count)
                return response.data
            }
            guard (300..<400).contains(response.status),
                  let next = GitHubAttachment.redirect(from: target.absoluteString, location: response.header("location")) else { return nil }
            target = next
            token = nil
        }
        return nil
    }
}
