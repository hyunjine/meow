import Foundation

// GraphQL 응답 모양. GitHub 이 빼거나 null 로 줄 수 있는 값은 모두 옵셔널로 둔다.

public struct Nodes<T: Decodable & Sendable>: Decodable, Sendable {
    /// 권한 문제 등으로 목록 안에 null 이 섞여 올 수 있다.
    private var nodes: [T?]?
    var issueCount: Int?
    var totalCount: Int?

    init(_ items: [T] = [], totalCount: Int? = nil) {
        nodes = items
        self.totalCount = totalCount
    }

    var items: [T] { (nodes ?? []).compactMap { $0 } }
}

struct Actor: Decodable, Sendable {
    var login: String
    var avatarUrl: String?
    /// `User` · `Bot`. claude[bot] 판별용.
    var __typename: String?
}

struct RepositoryNode: Decodable, Sendable { var nameWithOwner: String }

struct LabelNode: Decodable, Sendable {
    var name: String
    var color: String
}

struct CommitEdge: Decodable, Sendable {
    struct Commit: Decodable, Sendable {
        struct Rollup: Decodable, Sendable { var state: String }
        var statusCheckRollup: Rollup?
    }
    var commit: Commit
}

struct ReviewStateNode: Decodable, Sendable { var state: String }
struct ReviewThreadNode: Decodable, Sendable { var isResolved: Bool }
struct TotalCount: Decodable, Sendable { var totalCount: Int }

/// 검색 결과의 이슈 · PR 한 건. 탭마다 고르는 필드가 달라 고르지 않은 값은 nil 이다.
struct ThreadNode: Decodable, Sendable {
    var __typename: String
    var number: Int
    var title: String
    var body: String?
    var url: String
    var updatedAt: String
    var author: Actor?
    var repository: RepositoryNode
    var labels: Nodes<LabelNode>?
    // PR 전용
    var headRefName: String?
    var baseRefName: String?
    var isCrossRepository: Bool?
    var headRepositoryOwner: Actor?
    var isDraft: Bool?
    /// APPROVED / CHANGES_REQUESTED / REVIEW_REQUIRED. 리뷰 규칙이 없는 저장소는 nil.
    var reviewDecision: String?
    var commits: Nodes<CommitEdge>?
    var latestOpinionatedReviews: Nodes<ReviewStateNode>?

    var isPullRequest: Bool { __typename == "PullRequest" }
    var ci: CIStatus { CIStatus(rollup: commits?.items.first?.commit.statusCheckRollup?.state) }
    var approvalCount: Int { latestOpinionatedReviews?.items.count { $0.state == "APPROVED" } ?? 0 }
    var branches: PRBranches? {
        PRBranches(headRef: headRefName, baseRef: baseRefName, isCrossRepository: isCrossRepository ?? false,
                   headOwner: headRepositoryOwner?.login)
    }

    /// 라벨은 네 개까지만 보인다.
    var chips: [Chip] {
        let fallback = Tint.forRepo(repoShortName(repository.nameWithOwner))
        return (labels?.items ?? []).prefix(4).map { Chip($0.name, .hex($0.color, fallback: fallback)) }
    }

    func pullRequest() -> PullRequest {
        PullRequest(
            repoFullName: repository.nameWithOwner, number: number, title: title, author: author?.login ?? "unknown",
            avatarURL: author?.avatarUrl, updatedAt: updatedAt, isDraft: isDraft ?? false, ci: ci, labels: chips,
            url: url, body: body, branches: branches)
    }

    func sectionItem(badges: [Chip] = [], detail: String? = nil) -> SectionItem {
        SectionItem(
            kind: isPullRequest ? .pullRequest : .issue, repoFullName: repository.nameWithOwner, number: number,
            title: title, author: author?.login ?? "unknown", avatarURL: author?.avatarUrl, updatedAt: updatedAt,
            labels: chips, url: url, badges: badges, detail: detail, body: body, branches: branches)
    }
}

enum Fields {
    static let item = """
    __typename number title body url updatedAt
    author { login avatarUrl } repository { nameWithOwner }
    labels(first: 10) { nodes { name color } }
    """
    static let pullRequest = item + " headRefName baseRefName isCrossRepository headRepositoryOwner { login }"
    static let ci = "commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }"
}
