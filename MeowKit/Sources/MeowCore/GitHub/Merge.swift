import Foundation

public enum MergeMethod: String, CaseIterable, Sendable {
    case merge = "MERGE"
    case squash = "SQUASH"
    case rebase = "REBASE"

    /// 버튼 · 메뉴 문구 (`{label} 머지`).
    public var label: String {
        switch self {
        case .merge: "Merge 커밋"
        case .squash: "Squash"
        case .rebase: "Rebase"
        }
    }
}

/// PR 의 머지 가능 상태 + 레포의 머지 설정.
public struct MergeState: Decodable, Sendable {
    public struct Repo: Decodable, Sendable {
        var viewerDefaultMergeMethod = "MERGE"
        var mergeCommitAllowed = true
        var squashMergeAllowed = true
        var rebaseMergeAllowed = true
        /// PR_TITLE / MERGE_MESSAGE.
        var mergeCommitTitle = "MERGE_MESSAGE"
        /// PR_BODY / PR_TITLE / BLANK.
        var mergeCommitMessage = "PR_TITLE"
        /// PR_TITLE / COMMIT_OR_PR_TITLE.
        var squashMergeCommitTitle = "COMMIT_OR_PR_TITLE"
        /// PR_BODY / COMMIT_MESSAGES / BLANK.
        var squashMergeCommitMessage = "COMMIT_MESSAGES"
    }

    struct MessageEdge: Decodable, Sendable { var commit: Message }

    struct Message: Decodable, Sendable {
        var messageHeadline: String
        var messageBody = ""

        /// GitHub 은 긴 첫 줄을 `…` 로 잘라 제목 끝과 본문 앞에 나눠 담는다. 다시 이어 (제목, 본문) 으로 돌려준다.
        var split: (title: String, body: String) {
            guard messageHeadline.hasSuffix("…"), messageBody.hasPrefix("…") else { return (messageHeadline, messageBody) }
            let lines = messageBody.dropFirst().split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            return ("\(messageHeadline.dropLast())\(lines.first ?? "")", lines.count > 1 ? String(lines[1]) : "")
        }
    }

    public var id: String
    public var number: Int
    public var title: String
    /// OPEN / CLOSED / MERGED.
    var state = "OPEN"
    var isDraft = false
    /// MERGEABLE / CONFLICTING / UNKNOWN. GitHub 이 늦게 계산해 처음엔 UNKNOWN 일 수 있다.
    var mergeable = "UNKNOWN"
    /// CLEAN / BLOCKED / BEHIND / DIRTY / UNSTABLE / HAS_HOOKS / DRAFT / UNKNOWN.
    var mergeStateStatus = "UNKNOWN"
    var reviewDecision: String?
    var latestOpinionatedReviews: Nodes<ReviewStateNode>?
    var commits: Nodes<CommitEdge>?
    var repository = Repo()
    var body = ""
    var headRefName = ""
    var headRepositoryOwner: Actor?
    var author: Actor?
    /// Squash 기본 제목 · 내용용. 최대 100개.
    var allCommits: Nodes<MessageEdge>?

    private var ciState: String? { commits?.items.first?.commit.statusCheckRollup?.state }
}

extension MergeState {
    /// 레포가 허용하는 방식 (GitHub 의 표시 순서).
    public var allowedMethods: [MergeMethod] {
        MergeMethod.allCases.filter {
            switch $0 {
            case .merge: repository.mergeCommitAllowed
            case .squash: repository.squashMergeAllowed
            case .rebase: repository.rebaseMergeAllowed
            }
        }
    }

    /// 고른 방식 → 레포 기본값 → 허용 목록 첫 번째. 허용되지 않은 것은 건너뛴다.
    public func method(chosen: MergeMethod? = nil) -> MergeMethod? {
        let allowed = allowedMethods
        return [chosen, MergeMethod(rawValue: repository.viewerDefaultMergeMethod)]
            .compactMap { $0 }.first(where: allowed.contains) ?? allowed.first
    }
}

public struct MergeVerdict: Equatable, Sendable {
    public enum Tone: Sendable {
        case ready, blocked
        /// GitHub 이 아직 계산 중 — 잠시 뒤 다시 조회한다.
        case checking
    }

    public var enabled = false
    public var title: String
    public var subtitle: String
    public var tone: Tone
    public var retry: Bool { tone == .checking }
}

extension MergeState {
    /// 머지 바 문구. 판단 기준은 GitHub 의 mergeStateStatus.
    public var verdict: MergeVerdict {
        let blocked: String
        switch true {
        case state == "MERGED":
            return MergeVerdict(title: "이미 머지됐어요", subtitle: summary, tone: .ready)
        case state != "OPEN": blocked = "닫힌 PR 이에요"
        case isDraft || mergeStateStatus == "DRAFT": blocked = "초안 PR 이에요"
        case mergeable == "CONFLICTING" || mergeStateStatus == "DIRTY": blocked = "충돌을 해결해야 해요"
        case mergeable == "UNKNOWN" || mergeStateStatus == "UNKNOWN":
            return MergeVerdict(title: "머지 가능 여부 확인 중…", subtitle: "GitHub 이 머지 가능 여부를 계산하고 있어요", tone: .checking)
        case allowedMethods.isEmpty: blocked = "허용된 머지 방식이 없어요"
        case ["CLEAN", "HAS_HOOKS", "UNSTABLE"].contains(mergeStateStatus):
            return MergeVerdict(enabled: true, title: "머지할 수 있어요", subtitle: summary, tone: .ready)
        case mergeStateStatus == "BEHIND": blocked = "베이스 브랜치보다 뒤처져 있어요"
        // BLOCKED: 원인을 리뷰 → CI 순으로 짚는다.
        case reviewDecision == "CHANGES_REQUESTED": blocked = "변경 요청이 있어요"
        case reviewDecision == "REVIEW_REQUIRED": blocked = "승인이 필요해요"
        case ciState == "FAILURE" || ciState == "ERROR": blocked = "CI 가 실패했어요"
        case ciState == "PENDING" || ciState == "EXPECTED": blocked = "CI 가 진행 중이에요"
        default: blocked = "브랜치 보호 규칙에 막혀 있어요"
        }
        return MergeVerdict(title: blocked, subtitle: summary, tone: .blocked)
    }

    /// 예: `승인 2 · CI 통과 · 충돌 없음`.
    private var summary: String {
        var parts: [String] = []
        let approvals = latestOpinionatedReviews?.items.count { $0.state == "APPROVED" } ?? 0
        if approvals > 0 {
            parts.append("승인 \(approvals)")
        } else {
            switch reviewDecision {
            case "APPROVED": parts.append("승인됨")
            case "CHANGES_REQUESTED": parts.append("변경 요청")
            case "REVIEW_REQUIRED": parts.append("승인 0")
            default: break
            }
        }
        switch CIStatus(rollup: ciState) {
        case .pass: parts.append("CI 통과")
        case .fail: parts.append("CI 실패")
        case .pending: parts.append("CI 진행 중")
        case .none: break
        }
        if mergeable == "MERGEABLE" { parts.append("충돌 없음") }
        if mergeable == "CONFLICTING" { parts.append("충돌 있음") }
        return parts.isEmpty ? "리뷰 · CI 조건 없음" : parts.joined(separator: " · ")
    }
}

public struct MergeMessage: Equatable, Sendable {
    public var title: String
    public var body: String
    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

extension MergeState {
    /// GitHub 머지 박스가 미리 채우는 커밋 제목 · 내용. Rebase 는 메시지가 없어 nil.
    public func defaultMessage(_ method: MergeMethod) -> MergeMessage? {
        switch method {
        case .merge:
            let owner = headRepositoryOwner?.login ?? author?.login ?? ""
            let title = repository.mergeCommitTitle == "PR_TITLE"
                ? self.title : "Merge pull request #\(number) from \(owner)/\(headRefName)"
            let body = switch repository.mergeCommitMessage {
            case "PR_BODY": self.body
            case "BLANK": ""
            default: self.title
            }
            return MergeMessage(title: title, body: body)
        case .squash:
            let commits = allCommits?.items ?? []
            var title = self.title
            // 커밋이 하나뿐이면 그 커밋의 제목을 쓴다.
            if repository.squashMergeCommitTitle != "PR_TITLE", commits.count == 1, (allCommits?.totalCount ?? 1) <= 1 {
                title = commits[0].commit.split.title
            }
            let body = switch repository.squashMergeCommitMessage {
            case "PR_BODY": self.body
            case "BLANK": ""
            default: Self.commitList(commits.map(\.commit))
            }
            return MergeMessage(title: "\(title) (#\(number))", body: body)
        case .rebase:
            return nil
        }
    }

    /// `* 제목` 다음 줄부터 본문을 두 칸 들여쓰고, 커밋 사이는 빈 줄로 띄운다.
    private static func commitList(_ commits: [Message]) -> String {
        commits.map { commit in
            let (title, rest) = commit.split
            let body = rest.normalizedNewlines.trimmingCharacters(in: ["\n"])
            guard !body.isBlank else { return "* \(title)" }
            return "* \(title)\n" + body.components(separatedBy: "\n").map { $0.isBlank ? "" : "  \($0)" }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}

extension GitHubClient {
    public func mergeState(prURL: String) async throws -> MergeState {
        struct Data: Decodable { var resource: MergeState? }
        let data = try await query("""
        query($url: URI!) {
          resource(url: $url) {
            ... on PullRequest {
              id number title state isDraft mergeable mergeStateStatus reviewDecision body headRefName
              latestOpinionatedReviews(first: 50) { nodes { state } }
              \(Fields.ci)
              headRepositoryOwner { login } author { login }
              allCommits: commits(first: 100) { totalCount nodes { commit { messageHeadline messageBody } } }
              repository {
                viewerDefaultMergeMethod mergeCommitAllowed squashMergeAllowed rebaseMergeAllowed
                mergeCommitTitle mergeCommitMessage squashMergeCommitTitle squashMergeCommitMessage
              }
            }
          }
        }
        """, variables: ["url": prURL], as: Data.self)
        guard let state = data.resource else { throw MeowError("PR 을 찾을 수 없어요") }
        return state
    }

    /// 브랜치 보호 등으로 거절되면 GitHub 문구를 담은 오류를 던진다. Rebase 는 `message` 를 쓰지 않는다.
    public func merge(pullRequestID: String, method: MergeMethod, message: MergeMessage?) async throws {
        struct Data: Decodable {}
        var variables = ["id": pullRequestID, "method": method.rawValue]
        var declared = "$id: ID!, $method: PullRequestMergeMethod!"
        var input = "pullRequestId: $id, mergeMethod: $method"
        if let message, method != .rebase {
            variables["headline"] = message.title
            variables["body"] = message.body
            declared += ", $headline: String!, $body: String!"
            input += ", commitHeadline: $headline, commitBody: $body"
        }
        _ = try await query("mutation(\(declared)) { mergePullRequest(input: { \(input) }) { pullRequest { state } } }",
                            variables: variables, as: Data.self)
    }
}
