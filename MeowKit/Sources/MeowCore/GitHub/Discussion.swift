import Foundation

/// 상세에서 댓글 · 리뷰를 불러올 대상. `updatedAt` 이 바뀌면 다시 받는다.
public struct DiscussionTarget: Hashable, Sendable {
    public var url: String
    public var repoFullName: String
    public var number: Int
    public var isPullRequest: Bool
    public var updatedAt: String

    public init(url: String, repoFullName: String, number: Int, isPullRequest: Bool, updatedAt: String) {
        self.url = url
        self.repoFullName = repoFullName
        self.number = number
        self.isPullRequest = isPullRequest
        self.updatedAt = updatedAt
    }
}

/// 댓글 탭(타임라인 + 코드 댓글)과 리뷰 탭(제출된 리뷰). 둘 다 오래된 순.
public struct Discussion: Equatable, Sendable {
    public struct Comment: Equatable, Sendable, Identifiable {
        public var id: String { url }
        public var author: String
        public var avatarURL: String?
        public var body: String
        public var createdAt: String
        public var url: String
        /// 타임라인 댓글은 nil.
        public var code: Code?
    }

    public struct Code: Equatable, Sendable {
        public var path: String
        public var line: Int?
        /// diff 의 마지막 몇 줄 (`+` / `-` / ` ` 포함).
        public var snippet: [String]
    }

    public enum Verdict: Sendable {
        case approved, changesRequested, commented

        public var chip: Chip {
            switch self {
            case .approved: Chip("승인", .green)
            case .changesRequested: Chip("변경 요청", .red)
            case .commented: Chip("의견", .gray)
            }
        }
    }

    public struct Review: Equatable, Sendable, Identifiable {
        public var id: String { url }
        public var author: String
        public var avatarURL: String?
        public var verdict: Verdict
        public var body: String
        public var submittedAt: String
        public var url: String
    }

    public var comments: [Comment]
    public var reviews: [Review]
}

struct TimelineComment: Decodable, Sendable {
    var author: Actor?
    var body: String?
    var createdAt: String
    var url: String?
}

struct CodeComment: Decodable, Sendable {
    var author: Actor?
    var body: String?
    var createdAt: String
    var path: String?
    var line: Int?
    var originalLine: Int?
    var diffHunk: String?
    var url: String?
}

struct ReviewNode: Decodable, Sendable {
    var author: Actor?
    /// APPROVED / CHANGES_REQUESTED / COMMENTED / DISMISSED / PENDING.
    var state: String
    var body: String?
    var submittedAt: String?
    var url: String?
    var comments: Nodes<CodeComment>?
}

extension Discussion {
    /// - 댓글: 타임라인 + 제출된 리뷰의 코드 댓글 (작성 중인 리뷰 제외).
    /// - 리뷰: 승인 · 변경 요청은 본문이 없어도, 의견은 본문이 있을 때만.
    init(comments timeline: [TimelineComment], reviews: [ReviewNode]) {
        let ghost = "ghost"
        let plain = timeline.map {
            Comment(author: $0.author?.login ?? ghost, avatarURL: $0.author?.avatarUrl, body: $0.body ?? "",
                    createdAt: $0.createdAt, url: $0.url ?? "")
        }
        let code = reviews.filter { $0.state != "PENDING" }.flatMap { $0.comments?.items ?? [] }.map {
            Comment(author: $0.author?.login ?? ghost, avatarURL: $0.author?.avatarUrl, body: $0.body ?? "",
                    createdAt: $0.createdAt, url: $0.url ?? "",
                    code: Code(path: $0.path ?? "", line: $0.line ?? $0.originalLine, snippet: Self.diffTail($0.diffHunk)))
        }
        self.comments = Self.oldestFirst(plain + code, \.createdAt)
        self.reviews = Self.oldestFirst(reviews.compactMap { node in
            let verdict: Verdict
            switch node.state {
            case "APPROVED": verdict = .approved
            case "CHANGES_REQUESTED": verdict = .changesRequested
            case "COMMENTED" where !(node.body ?? "").isBlank: verdict = .commented
            default: return nil
            }
            return Review(author: node.author?.login ?? ghost, avatarURL: node.author?.avatarUrl, verdict: verdict,
                          body: node.body ?? "", submittedAt: node.submittedAt ?? "", url: node.url ?? "")
        }, \.submittedAt)
    }

    /// `@@ … @@` 머리줄을 뺀 마지막 줄들. 댓글이 달린 줄이 hunk 의 끝이다.
    static func diffTail(_ hunk: String?, lines count: Int = 3) -> [String] {
        guard let hunk, !hunk.isBlank else { return [] }
        var lines = hunk.normalizedLines.filter { !$0.hasPrefix("@@") }
        while lines.last?.isBlank == true { lines.removeLast() }
        return lines.suffix(count)
    }

    /// 시각을 모르면 맨 뒤로, 같은 시각은 원래 순서대로.
    private static func oldestFirst<T>(_ list: [T], _ iso: (T) -> String) -> [T] {
        list.map { ($0, MeowTime.parse(iso($0)) ?? .distantFuture) }.enumerated()
            .sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }
            .map(\.element.0)
    }
}

extension GitHubClient {
    public func discussion(_ target: DiscussionTarget) async throws -> Discussion {
        struct Data: Decodable {
            struct Repo: Decodable {
                var pullRequest: Thread?
                var issue: Thread?
            }
            struct Thread: Decodable {
                var comments: Nodes<TimelineComment>?
                var reviews: Nodes<ReviewNode>?
            }
            var repository: Repo?
        }
        let author = "author { login avatarUrl __typename }"
        let comments = "comments(first: 50) { nodes { \(author) body createdAt url } }"
        let reviews = """
        reviews(first: 30) {
          nodes {
            \(author) state body submittedAt url
            comments(first: 30) { nodes { \(author) body createdAt path line originalLine diffHunk url } }
          }
        }
        """
        // 변수는 문자열만 넘길 수 있어 number(Int!) 는 쿼리에 직접 넣는다.
        let selection = target.isPullRequest
            ? "pullRequest(number: \(target.number)) { \(comments) \(reviews) }"
            : "issue(number: \(target.number)) { \(comments) }"
        let repo = try await query(
            "query($owner: String!, $name: String!) { repository(owner: $owner, name: $name) { \(selection) } }",
            variables: ["owner": repoOwner(target.repoFullName), "name": repoShortName(target.repoFullName)],
            as: Data.self).repository
        let thread = repo?.pullRequest ?? repo?.issue
        return Discussion(comments: thread?.comments?.items ?? [], reviews: thread?.reviews?.items ?? [])
    }
}
