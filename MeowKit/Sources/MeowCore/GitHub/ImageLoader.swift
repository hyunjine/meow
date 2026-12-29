import CryptoKit
import Foundation

/// 본문 이미지 · 프로필 사진. GitHub 첨부 이미지는 토큰으로 주소를 받은 뒤 토큰 없이 내려받는다.
public actor ImageLoader {
    private let token: String?
    private let transport: any HTTPTransport
    private let cache = NSCache<NSString, NSData>()
    private let folder: URL?

    /// - Parameter folder: 앱을 껐다 켜도 남길 폴더. 한 달 넘은 파일은 지운다.
    public init(token: String?, transport: any HTTPTransport = URLSessionTransport.shared, folder: URL? = nil) {
        self.token = token
        self.transport = transport
        self.folder = folder
        cache.totalCostLimit = 64 << 20
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
            if date < .now.addingTimeInterval(-30 * 86_400) { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// 이미 받아 둔 것만.
    public func cached(_ url: String) -> Data? {
        if let hit = cache.object(forKey: url as NSString) { return hit as Data }
        guard let file = file(url), let data = try? Data(contentsOf: file) else { return nil }
        cache.setObject(data as NSData, forKey: url as NSString, cost: data.count)
        return data
    }

    private func file(_ url: String) -> URL? {
        folder?.appending(path: SHA256.hash(data: Data(url.utf8)).map { String(format: "%02x", $0) }.joined())
    }

    /// 실패하면 nil.
    public func data(_ url: String) async -> Data? {
        if let hit = cached(url) { return hit }
        guard var target = URL(string: url) else { return nil }
        var token = GitHubAttachment.needsToken(url) ? token : nil
        for _ in 0..<5 {
            var request = URLRequest(url: target)
            if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            guard let response = try? await transport.send(request) else { return nil }
            if response.isSuccess {
                cache.setObject(response.data as NSData, forKey: url as NSString, cost: response.data.count)
                if let file = file(url) { try? response.data.write(to: file) }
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
