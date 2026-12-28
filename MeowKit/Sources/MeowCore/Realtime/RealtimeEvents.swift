import Foundation

/// gh-webhook 이 실시간 채널로 보내는 내용을 `Notice` 로 바꾼다. 나에게 온 것이 아니거나 모르는 종류면 nil.
public enum RealtimeEvent {
    public static func notice(event: String, payload: Data, login: String) -> Notice? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        switch event {
        case "review_request":
            guard let row = try? decoder.decode(ReviewRequestRow.self, from: payload),
                  row.requestedReviewer.equalsIgnoringCase(login) else { return nil }
            return .reviewRequested(row.pullRequest)
        case "notify":
            guard let row = try? decoder.decode(NotifyRow.self, from: payload),
                  row.targetLogin.equalsIgnoringCase(login) else { return nil }
            return row.notice
        default:
            return nil
        }
    }
}

private struct ReviewRequestRow: Decodable {
    var requestedReviewer: String
    var prUrl: String
    var prNumber: Int
    var prTitle: String
    var repoFullName: String
    var author: String?
    var isDraft: Bool?
    var labels: [LabelNode]?

    var pullRequest: PullRequest {
        let fallback = Tint.forRepo(repoShortName(repoFullName))
        return PullRequest(
            repoFullName: repoFullName, number: prNumber, title: prTitle, author: author ?? "unknown", updatedAt: "",
            isDraft: isDraft ?? false, ci: .pending,
            labels: (labels ?? []).prefix(4).map { Chip($0.name, .hex($0.color, fallback: fallback)) }, url: prUrl)
    }
}

private struct NotifyRow: Decodable {
    var kind: String
    var targetLogin: String
    var repoFullName: String
    var number: Int
    var title: String
    var url: String
    var actor: String?
    var excerpt: String?
    var reviewState: String?

    var notice: Notice? {
        // 서버가 이미 보낸 것이라도 claude[bot] 의 댓글 · 리뷰는 알리지 않는다.
        if isClaudeBot(login: actor) { return nil }
        let author = actor ?? "unknown"
        var item = SectionItem(
            kind: url.contains("/pull/") ? .pullRequest : .issue, repoFullName: repoFullName, number: number, title: title,
            author: author, updatedAt: "", labels: [], url: url, body: excerpt)
        let source: CommentSource? = switch kind {
        case "new_comment": .myIssue
        case "pr_comment": .myPR
        case "pr_review_comment": .prReview
        case "thread_comment": .thread
        case "line_comment": .lineComment
        case "line_reply": .lineReply
        default: nil
        }
        if let source {
            item.detail = "@\(author) 님의 \(source == .prReview ? "리뷰 의견" : "댓글")"
            let thread = url.firstIndex(of: "#").map { String(url[..<$0]) } ?? url
            item.comment = CommentMeta(source: source, commenter: author, threadURL: thread)
            return .newComment(item)
        }
        switch (kind, reviewState) {
        case ("mentioned", _): return .mentioned(item)
        case ("assigned", _): return .assigned(item)
        case ("pr_review", "approved"):
            item.reviewState = "APPROVED"
            return .myPRReviewed(item, approved: true)
        case ("pr_review", "changes_requested"):
            item.reviewState = "CHANGES_REQUESTED"
            return .myPRReviewed(item, approved: false)
        default: return nil
        }
    }
}
