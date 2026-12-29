import Foundation

/// 대시보드 검색 범위: 조직 레포 + 내 개인 레포. GitHub 검색은 owner 한정자를 OR 로 묶는다.
func dashboardScope(_ org: String) -> String { "org:\(org) user:@me" }

struct ReviewRequests: Decodable, Sendable {
    struct Viewer: Decodable, Sendable {
        var login: String
        var name: String?
        var avatarUrl: String
    }
    var viewer: Viewer
    var search: Nodes<ThreadNode>
}

struct SearchData<T: Decodable & Sendable>: Decodable, Sendable { var search: Nodes<T> }

extension GitHubClient {
    func reviewRequests(org: String) async throws -> ReviewRequests {
        try await query("""
        query($q: String!) {
          viewer { login name avatarUrl }
          search(query: $q, type: ISSUE, first: 50) {
            issueCount
            nodes { ... on PullRequest { \(Fields.pullRequest) isDraft \(Fields.ci) } }
          }
        }
        """, variables: ["q": "\(dashboardScope(org)) is:pr is:open review-requested:@me archived:false"])
    }

    func search<T: Decodable & Sendable>(
        _ q: String, pullRequestFields: String = Fields.pullRequest, first: Int = 30, as type: T.Type = T.self
    ) async throws -> Nodes<T> {
        let data: SearchData<T> = try await query("""
        query($q: String!) {
          search(query: $q, type: ISSUE, first: \(first)) {
            issueCount
            nodes { ... on Issue { \(Fields.item) } ... on PullRequest { \(pullRequestFields) } }
          }
        }
        """, variables: ["q": q])
        return data.search
    }

    /// 토큰 확인용: 이 토큰의 GitHub 로그인. 토큰이 틀리면 `GitHubError.unauthorized`.
    public func viewerLogin() async throws -> String {
        struct Data: Decodable { var viewer: Actor }
        return try await query("query { viewer { login } }", as: Data.self).viewer.login
    }

    /// 조직의 보관되지 않은 레포 전체 (이름순).
    func orgRepos(_ org: String) async throws -> [String] {
        struct Data: Decodable {
            struct Org: Decodable { var repositories: Page }
            struct Page: Decodable {
                struct Info: Decodable {
                    var hasNextPage: Bool
                    var endCursor: String?
                }
                var nodes: [RepositoryNode?]?
                var pageInfo: Info
            }
            var organization: Org
        }
        var names: [String] = []
        var cursor: String?
        repeat {
            var variables = ["org": org]
            variables["cursor"] = cursor
            let page = try await query("""
            query($org: String!, $cursor: String) {
              organization(login: $org) {
                repositories(first: 100, after: $cursor, isArchived: false, orderBy: {field: NAME, direction: ASC}) {
                  nodes { nameWithOwner } pageInfo { hasNextPage endCursor }
                }
              }
            }
            """, variables: variables, as: Data.self).organization.repositories
            names += (page.nodes ?? []).compactMap { $0?.nameWithOwner }
            cursor = page.pageInfo.hasNextPage ? page.pageInfo.endCursor : nil
        } while cursor != nil
        return names
    }

    /// 내 로그인과 내가 가진 보관되지 않은 레포 (최근 갱신순 최대 100개).
    func viewerRepos() async throws -> (login: String, repos: [String]) {
        struct Data: Decodable {
            struct Viewer: Decodable {
                var login: String
                var repositories: Nodes<RepositoryNode>
            }
            var viewer: Viewer
        }
        let viewer = try await query("""
        query {
          viewer {
            login
            repositories(ownerAffiliations: OWNER, isArchived: false, first: 100, orderBy: {field: UPDATED_AT, direction: DESC}) {
              nodes { nameWithOwner }
            }
          }
        }
        """, as: Data.self).viewer
        return (viewer.login, viewer.repositories.items.map(\.nameWithOwner))
    }
}
