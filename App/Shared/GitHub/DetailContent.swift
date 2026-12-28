import MeowCore
import SwiftUI

/// 상세의 제목 · 칩 · 칸 고르기 · 내용. 내용 칸만 스크롤한다.
struct DetailContent: View {
    let session: GitHubSession
    let item: ListItem

    private var segment: Binding<GitHubSession.Segment> {
        Binding { session.segments[item.id] ?? .body } set: { session.segments[item.id] = $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.title).font(Metric.detailTitle).lineLimit(3).textSelection(.enabled)
            if let branches = item.branches {
                FlowLayout {
                    branch(branches.head)
                    Text("→").foregroundStyle(.secondary)
                    branch(branches.base)
                }
            }
            if !item.chips.isEmpty || item.kindChip != nil {
                FlowLayout {
                    if let kind = item.kindChip { ChipView(kind, maxWidth: nil) }
                    ForEach(item.chips, id: \.self) { ChipView($0, maxWidth: nil) }
                }
            }
            if let detail = item.detail {
                Text(detail).font(Metric.meta).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
            }
            if item.discussion != nil { segments }
            ScrollView {
                content.padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading)
            }
            // 항목이나 칸을 바꾸면 맨 위부터 보인다.
            .id("\(item.id)#\(segment.wrappedValue)")
        }
        .task(id: item.discussion) {
            if let target = item.discussion { session.discussions.ensureLoaded(target) }
        }
    }

    private func branch(_ name: String) -> some View {
        Text(name)
            .font(Metric.code)
            .textSelection(.enabled)
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(.primary.opacity(0.05), in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.hairline) }
    }

    private var entry: DiscussionStore.Entry? { session.discussions.entries[item.id] }

    private var segments: some View {
        Picker("보기", selection: segment) {
            Text("본문").tag(GitHubSession.Segment.body)
            Text(counted("댓글", entry?.data?.comments.count)).tag(GitHubSession.Segment.comments)
            if item.showsReviews { Text(counted("리뷰", entry?.data?.reviews.count)).tag(GitHubSession.Segment.reviews) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        #if os(macOS)
        .frame(maxWidth: 360, alignment: .leading)
        #else
        .controlSize(.large)
        #endif
    }

    private func counted(_ label: String, _ count: Int?) -> String { count.map { "\(label) \($0)" } ?? label }

    @ViewBuilder private var content: some View {
        switch item.discussion == nil ? .body : segment.wrappedValue {
        case .body:
            if item.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                placeholder("본문이 없어요")
            } else {
                MarkdownView(item.body)
            }
        case .comments:
            loaded("댓글") { data in
                if data.comments.isEmpty { placeholder("댓글이 없어요") }
                ForEach(Array(data.comments.enumerated()), id: \.offset) { CommentRow(comment: $0.element) }
            }
        case .reviews:
            loaded("리뷰") { data in
                if data.reviews.isEmpty { placeholder("리뷰가 없어요") }
                ForEach(Array(data.reviews.enumerated()), id: \.offset) { ReviewRow(review: $0.element) }
            }
        }
    }

    @ViewBuilder private func loaded(_ name: String, @ViewBuilder rows: (Discussion) -> some View) -> some View {
        if let data = entry?.data {
            VStack(alignment: .leading, spacing: 18) { rows(data) }
        } else if let error = entry?.error, let target = item.discussion {
            VStack(spacing: 12) {
                Text("불러오지 못했어요 · \(error)").font(Metric.body).foregroundStyle(.red).lineLimit(2).textSelection(.enabled)
                Button("다시 시도") { session.discussions.reload(target) }.buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
        } else {
            LoadingLabel(text: "\(name)\(name == "댓글" ? "을" : "를") 불러오는 중…").padding(.top, 40)
        }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text).font(Metric.body).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 40)
    }
}

private struct CommentRow: View {
    let comment: Discussion.Comment

    var body: some View {
        Entry(author: comment.author, avatarURL: comment.avatarURL, time: comment.createdAt) {
            if let code = comment.code {
                ChipView(Chip(label(code), .gray), maxWidth: nil)
                if !code.snippet.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(code.snippet.enumerated()), id: \.offset) { _, line in
                            Text(line.isEmpty ? " " : line)
                                .foregroundStyle(line.hasPrefix("+") ? Color.greenText : line.hasPrefix("-") ? .red : .secondary)
                                .lineLimit(1)
                        }
                    }
                    .font(Metric.code)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.primary.opacity(0.04), in: .rect(cornerRadius: 8))
                }
            }
            MarkdownView(comment.body)
        }
    }

    private func label(_ code: Discussion.Code) -> String {
        if code.path.isEmpty { return "코드" }
        return "코드 · \(code.path)" + (code.line.map { ":\($0)" } ?? "")
    }
}

private struct ReviewRow: View {
    let review: Discussion.Review

    var body: some View {
        Entry(author: review.author, avatarURL: review.avatarURL, time: review.submittedAt, chip: review.verdict.chip) {
            if !review.body.isEmpty { MarkdownView(review.body) }
        }
    }
}

private struct Entry<Content: View>: View {
    let author: String
    let avatarURL: String?
    let time: String
    var chip: Chip?
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Avatar(login: author, url: avatarURL, size: 28)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(author).font(Metric.body.weight(.semibold)).lineLimit(1)
                    Text(MeowTime.relativeAgo(time)).font(Metric.meta).foregroundStyle(.secondary)
                    if let chip { ChipView(chip) }
                }
                .frame(minHeight: 28)
                content
            }
        }
    }
}
