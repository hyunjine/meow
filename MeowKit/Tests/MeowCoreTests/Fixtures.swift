import Foundation
@testable import MeowCore

func thread(_ type: String = "PullRequest", number: Int = 1, repo: String = "o/r", author: String = "a",
            updatedAt: String = "2026-12-23T00:00:00Z") -> ThreadNode {
    ThreadNode(__typename: type, number: number, title: "title \(number)", body: "body \(number)",
               url: "https://github.com/\(repo)/\(type == "Issue" ? "issues" : "pull")/\(number)", updatedAt: updatedAt,
               author: Actor(login: author), repository: RepositoryNode(nameWithOwner: repo),
               labels: Nodes([LabelNode(name: "bug", color: "d73a4a")]))
}

func item(_ url: String = "u", repo: String = "o/r", state: String? = nil, comment: CommentMeta? = nil) -> SectionItem {
    SectionItem(kind: .issue, repoFullName: repo, number: 7, title: "제목", author: "kim", updatedAt: "2026-12-23T00:00:00Z",
                labels: [], url: url, reviewState: state, comment: comment)
}

func pull(_ url: String, repo: String = "o/r") -> PullRequest {
    PullRequest(repoFullName: repo, number: 1, title: "t", author: "kim", updatedAt: "", isDraft: false, ci: .none, labels: [], url: url)
}

final class MemorySecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [SecretKey: String]
    var failsToWrite = false

    init(_ values: [SecretKey: String] = [:]) { self.values = values }
    func read(_ key: SecretKey) -> String? { lock.withLock { values[key] } }
    func write(_ value: String, for key: SecretKey) throws {
        if failsToWrite { throw MeowError("실패") }
        lock.withLock { values[key] = value }
    }
    func delete(_ key: SecretKey) throws { lock.withLock { values[key] = nil } }
}

struct StubTransport: HTTPTransport {
    let respond: @Sendable (URLRequest) throws -> HTTPResult
    func send(_ request: URLRequest) async throws -> HTTPResult { try respond(request) }
}

/// 테스트마다 비어 있는 UserDefaults.
func freshDefaults() -> UserDefaults {
    UserDefaults(suiteName: "meow-test-\(UUID().uuidString)")!
}
