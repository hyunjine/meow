import Foundation

/// 칩 · 레포 이름 색. 실제 색은 화면 쪽에서 시스템 색으로 옮긴다.
public enum Tint: Hashable, Sendable {
    case blue, purple, teal, orange, green, gray, red
    /// GitHub 라벨 색 (0...1).
    case rgb(Double, Double, Double)

    private static let repoPalette: [Tint] = [.blue, .purple, .teal, .orange, .green, .gray, .red]

    /// 레포 이름마다 늘 같은 색. 1.9.0 과 같은 계산(32비트 넘침 포함)이라 색이 바뀌지 않는다.
    public static func forRepo(_ name: String) -> Tint {
        let hash = name.utf16.reduce(Int32(0)) { $0 &* 31 &+ Int32($1) }
        return repoPalette[Int(hash.magnitude) % repoPalette.count]
    }

    /// `d73a4a` 같은 6자리 색. 형식이 다르면 `fallback`.
    public static func hex(_ hex: String, fallback: Tint) -> Tint {
        let value = hex.trimmed.replacing(/^#/, with: "")
        guard value.count == 6, value.allSatisfy(\.isHexDigit), let n = Int(value, radix: 16) else { return fallback }
        return .rgb(Double(n >> 16 & 0xFF) / 255, Double(n >> 8 & 0xFF) / 255, Double(n & 0xFF) / 255)
    }
}

public struct Chip: Hashable, Sendable {
    public var text: String
    public var tint: Tint
    /// 글자 앞의 색 점 (리뷰 대기 PR 탭의 CI 칩).
    public var hasDot = false
    public init(_ text: String, _ tint: Tint) {
        self.text = text
        self.tint = tint
    }
}

/// `none` 은 CI 체크 자체가 없는 PR — 칩을 그리지 않는다.
public enum CIStatus: Sendable {
    case pass, fail, pending, none

    init(rollup state: String?) {
        self = switch state {
        case nil: .none
        case "SUCCESS": .pass
        case "FAILURE", "ERROR": .fail
        default: .pending
        }
    }

    public var chip: Chip? {
        switch self {
        case .pass: Chip("CI · 통과", .green)
        case .fail: Chip("CI · 실패", .red)
        case .pending: Chip("CI · 진행 중", .orange)
        case .none: nil
        }
    }
}

/// PR 이 어느 브랜치에서(`head`) 어느 브랜치로(`base`) 요청하는지. 포크면 `head` 가 `owner:branch`.
public struct PRBranches: Hashable, Sendable {
    public static let maxHeadLength = 40

    public let head: String
    public let base: String

    public init(head: String, base: String) {
        self.head = head
        self.base = base
    }

    /// 둘 중 하나라도 비면 nil (이슈 · 브랜치 정보 없는 PR).
    public init?(headRef: String?, baseRef: String?, isCrossRepository: Bool = false, headOwner: String? = nil) {
        guard let headRef, !headRef.isBlank, let baseRef, !baseRef.isBlank else { return nil }
        if isCrossRepository, let headOwner, !headOwner.isBlank {
            head = "\(headOwner):\(headRef)"
        } else {
            head = headRef
        }
        base = baseRef
    }

    public var label: String { "\(head) → \(base)" }
}

/// `max` 자보다 길면 앞 · 뒤를 남기고 가운데를 `…` 로 줄인다 (`…` 포함 `max` 자). 앞쪽을 조금 더 남긴다.
public func middleEllipsis(_ text: String, max: Int) -> String {
    if max <= 0 { return "" }
    if text.count <= max { return text }
    if max == 1 { return "…" }
    let keep = max - 1
    let front = (keep + 1) / 2
    return "\(text.prefix(front))…\(text.suffix(keep - front))"
}

public struct PullRequest: Hashable, Sendable, Identifiable {
    public var id: String { url }
    /// `owner/name`. 필터 기준.
    public var repoFullName: String
    public var number: Int
    public var title: String
    public var author: String
    public var avatarURL: String?
    /// 실시간 알림으로 들어온 PR 은 빈 문자열.
    public var updatedAt: String
    public var isDraft: Bool
    public var ci: CIStatus
    public var labels: [Chip]
    public var url: String
    public var body: String?
    public var branches: PRBranches?

    public var repo: String { repoShortName(repoFullName) }
}

public enum ItemKind: Sendable { case issue, pullRequest }

/// 보조 탭(내 PR · 이슈 · 할당 · 멘션 · 새 댓글)의 한 줄.
public struct SectionItem: Hashable, Sendable, Identifiable {
    public var id: String { url }
    public var kind: ItemKind
    public var repoFullName: String
    public var number: Int
    public var title: String
    /// 줄에 보이는 사람. 새 댓글 탭은 글 올린 사람이 아니라 댓글 쓴 사람이다 (1.9.0 과 다름).
    public var author: String
    public var avatarURL: String?
    public var updatedAt: String
    public var labels: [Chip]
    public var url: String
    /// 라벨 앞에 붙는 상태 칩 (리뷰 상태 · CI · 댓글 출처).
    public var badges: [Chip] = []
    public var detail: String?
    public var body: String?
    /// 내 PR 의 reviewDecision. 상태 변화 알림 비교용.
    public var reviewState: String?
    public var comment: CommentMeta?
    public var branches: PRBranches?

    public var repo: String { repoShortName(repoFullName) }
}

public enum CommentSource: Sendable {
    case myIssue, myPR
    /// 내 PR 에 'Comment' 로 제출된 리뷰.
    case prReview
    /// 남의 이슈 · PR 중 내가 댓글을 단 스레드.
    case thread
    /// 내 PR 의 코드 줄 댓글.
    case lineComment
    /// 남의 PR 에서 내가 참여한 코드 줄 대화의 답글.
    case lineReply

    public var chip: Chip {
        switch self {
        case .myIssue: Chip("내 이슈", .teal)
        case .myPR: Chip("내 PR", .blue)
        case .prReview: Chip("Comment 리뷰", .purple)
        case .thread: Chip("참여한 스레드", .gray)
        case .lineComment: Chip("코드 줄 댓글", .purple)
        case .lineReply: Chip("내 댓글 답글", .blue)
        }
    }
}

public struct CommentMeta: Hashable, Sendable {
    public var source: CommentSource
    public var commenter: String
    /// 이슈 · PR url (항목 url 은 댓글 url).
    public var threadURL: String
    /// 실시간 알림은 알 수 없어 nil.
    public var createdAt: String?
    /// true 면 새 댓글 대신 멘션으로 한 번만 알린다.
    public var mentionsMe = false
}

/// `owner/name` 의 이름 부분.
public func repoShortName(_ fullName: String) -> String {
    fullName.firstIndex(of: "/").map { String(fullName[fullName.index(after: $0)...]) } ?? fullName
}

/// `owner/name` 의 owner 부분. 없으면 빈 문자열.
public func repoOwner(_ fullName: String) -> String {
    fullName.firstIndex(of: "/").map { String(fullName[..<$0]) } ?? ""
}

/// 사진이 없을 때 보일 두 글자.
public func initials(name: String? = nil, login: String) -> String {
    let source = name?.nonBlank ?? login.trimmed
    let parts = source.split { $0.isWhitespace || "._-".contains($0) }
    if parts.count >= 2 { return (String(parts[0].prefix(1)) + parts[1].prefix(1)).uppercased() }
    return source.isEmpty ? "?" : source.prefix(2).uppercased()
}

extension Sequence {
    /// `repos`(`owner/name`)에 든 레포의 항목만 남긴다. 대소문자는 구분하지 않는다.
    public func only(repos: some Sequence<String>, repoOf: (Element) -> String) -> [Element] {
        let keys = Set(repos.map { $0.lowercased() })
        return keys.isEmpty ? [] : filter { keys.contains(repoOf($0).lowercased()) }
    }
}
