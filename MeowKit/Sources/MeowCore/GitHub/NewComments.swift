import Foundation

/// 새 댓글 탭용 이슈 · PR 한 건 + 최근 댓글 · 리뷰 · 코드 줄 대화.
struct CommentThread: Decodable, Sendable {
    struct LineThread: Decodable, Sendable { var comments: Nodes<ThreadComment> }

    var item: ThreadNode
    var comments: Nodes<ThreadComment>
    /// 내 PR 이면 Comment 리뷰, 참여한 PR 이면 내 마지막 참여 시각 계산용 전체 리뷰.
    var reviews: Nodes<ThreadComment>
    var reviewThreads: Nodes<LineThread>

    init(item: ThreadNode, comments: [ThreadComment] = [], reviews: [ThreadComment] = [], lineThreads: [[ThreadComment]] = []) {
        self.item = item
        self.comments = Nodes(comments)
        self.reviews = Nodes(reviews)
        reviewThreads = Nodes(lineThreads.map { LineThread(comments: Nodes($0)) })
    }

    private enum Keys: String, CodingKey { case comments, reviews, reviewThreads }

    init(from decoder: any Decoder) throws {
        item = try ThreadNode(from: decoder)
        let c = try decoder.container(keyedBy: Keys.self)
        comments = try c.decodeIfPresent(Nodes<ThreadComment>.self, forKey: .comments) ?? Nodes()
        reviews = try c.decodeIfPresent(Nodes<ThreadComment>.self, forKey: .reviews) ?? Nodes()
        reviewThreads = try c.decodeIfPresent(Nodes<LineThread>.self, forKey: .reviewThreads) ?? Nodes()
    }
}

struct ThreadComment: Decodable, Sendable {
    var author: Actor?
    var body: String?
    var createdAt: String
    /// 리뷰 제출 · 코드 줄 댓글 공개 시각 (작성 중인 리뷰는 나중에 공개된다). 일반 댓글은 nil.
    var submittedAt: String?
    var url: String

    var date: Date? { MeowTime.parse(submittedAt ?? createdAt) }
}

struct PickedComment: Sendable {
    let source: CommentSource
    let comment: ThreadComment
    let date: Date
    let mentionsMe: Bool
}

extension CommentThread {
    /// 이 스레드에서 `me` 에게 알릴 새 댓글. 내가 쓴 것 · `since` 이전 것 · claude[bot] 은 뺀다.
    /// - 내 이슈 · PR: 다른 사람의 댓글, 내 PR 의 본문 있는 Comment 리뷰와 코드 줄 댓글 전부.
    ///   (본문 없는 Comment 리뷰는 코드 줄 댓글만 남긴 경우라 그 댓글로 알린다)
    /// - 참여한 스레드: 내 마지막 댓글 · 리뷰 이후의 댓글. 최근 목록에 내 참여가 없으면 더 앞서 참여한 것으로 본다.
    /// - 남의 PR 의 코드 줄 대화: 내가 댓글을 단 대화에서 내 마지막 댓글 이후의 답글만.
    func newComments(for me: String, since: Date) -> [PickedComment] {
        let isMine = item.author?.login.equalsIgnoringCase(me) ?? false
        let isByMe = { (c: ThreadComment) in c.author?.login.equalsIgnoringCase(me) ?? false }
        func lastByMe(_ list: [ThreadComment]) -> Date? { list.filter(isByMe).compactMap(\.date).max() }

        var picked: [PickedComment] = []
        func pick(_ source: CommentSource, _ list: [ThreadComment], after: Date? = nil) {
            for c in list where !isByMe(c) && !isClaudeBot(login: c.author?.login, typename: c.author?.__typename) {
                guard let date = c.date, date >= since, after.map({ date > $0 }) ?? true else { continue }
                picked.append(PickedComment(source: source, comment: c, date: date, mentionsMe: mentions(c.body ?? "", login: me)))
            }
        }

        if isMine {
            pick(item.isPullRequest ? .myPR : .myIssue, comments.items)
            if item.isPullRequest { pick(.prReview, reviews.items.filter { !($0.body ?? "").isBlank }) }
        } else {
            pick(.thread, comments.items, after: lastByMe(comments.items + reviews.items))
        }
        for thread in reviewThreads.items.map(\.comments.items) {
            if isMine {
                pick(.lineComment, thread)
            } else if let mine = lastByMe(thread) {
                pick(.lineReply, thread, after: mine)
            }
        }
        return picked.uniqued(by: \.comment.url)
    }
}

/// Claude GitHub App 이 쓴 댓글 · 리뷰인지. GraphQL 은 login `claude` + `Bot`, 웹훅은 `claude[bot]` 으로 온다.
func isClaudeBot(login: String?, typename: String? = nil) -> Bool {
    guard let name = login?.trimmed.lowercased() else { return false }
    return name == "claude" || name == "claude[bot]" || (typename == "Bot" && name.hasPrefix("claude"))
}

/// 본문이 `login` 을 멘션하는지. 코드 · 인용 줄 · 이메일 · 팀 멘션은 뺀다 (gh-webhook 의 `mentionsIn` 과 같은 기준).
func mentions(_ body: String, login: String) -> Bool {
    guard !login.isBlank else { return false }
    var text = codeBlock.replace(body.normalizedNewlines, with: " ")
    text = inlineCode.replace(text, with: " ")
    text = quoteLine.replace(text, with: " ")
    let name = NSRegularExpression.escapedPattern(for: login)
    return Pattern("(^|[^A-Za-z0-9_`/@.-])@\(name)(?![A-Za-z0-9-]|/[A-Za-z0-9])", ignoreCase: true).matches(text)
}

private let codeBlock = Pattern("```[\\s\\S]*?```")
private let inlineCode = Pattern("`[^`\\n]*`")
private let quoteLine = Pattern("(?m)^\\s*>.*$")

struct CommentThreads: Decodable, Sendable {
    var viewer: Actor
    /// 내가 쓴 이슈 · PR.
    var own: Nodes<CommentThread>
    /// 내가 댓글을 단 남의 이슈 · PR.
    var joined: Nodes<CommentThread>
}

extension GitHubClient {
    /// `sinceDate`(yyyy-MM-dd) 이후 갱신된 내 이슈 · PR 과 참여한 스레드를 한 번에 조회한다.
    func commentThreads(org: String, sinceDate: String) async throws -> CommentThreads {
        let author = "author { login avatarUrl __typename }"
        let comments = "comments(last: 20) { nodes { \(author) body createdAt url } }"
        let lines = """
        reviewThreads(last: 50) {
          nodes { comments(last: 20) { nodes { \(author) body createdAt submittedAt: publishedAt url } } }
        }
        """
        let ownReviews = "reviews(last: 20, states: [COMMENTED]) { nodes { \(author) body createdAt submittedAt url } }"
        // 리뷰만 남긴 경우도 참여로 본다 (GitHub `commenter:` 검색과 같은 기준).
        let joinedReviews = "reviews(last: 20) { nodes { \(author) createdAt submittedAt url } }"
        return try await query("""
        query($own: String!, $joined: String!) {
          viewer { login }
          own: search(query: $own, type: ISSUE, first: 30) {
            issueCount
            nodes {
              ... on Issue { \(Fields.item) \(comments) }
              ... on PullRequest { \(Fields.pullRequest) \(comments) \(ownReviews) \(lines) }
            }
          }
          joined: search(query: $joined, type: ISSUE, first: 30) {
            issueCount
            nodes {
              ... on Issue { \(Fields.item) \(comments) }
              ... on PullRequest { \(Fields.pullRequest) \(comments) \(joinedReviews) \(lines) }
            }
          }
        }
        """, variables: [
            "own": "\(dashboardScope(org)) author:@me updated:>=\(sinceDate) sort:updated-desc",
            "joined": "\(dashboardScope(org)) commenter:@me -author:@me updated:>=\(sinceDate) sort:updated-desc",
        ])
    }
}
