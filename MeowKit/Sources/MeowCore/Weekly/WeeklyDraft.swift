import Foundation

/// 초안 재료 한 건. 실적이면 머지한 PR, 계획이면 할당된 열린 이슈나 내 열린 PR.
public struct DraftItem: Equatable, Sendable {
    let repo: String
    let number: Int
    let title: String
    /// 머지 시각이나 마지막 갱신 시각.
    let date: String
    var labels: [String] = []
    var milestone: String?
    var isPullRequest = false

    /// `[Feat] 로그인 추가 (#12)` · `[#78] feat: 로그인 추가` → `로그인 추가`
    var cleanTitle: String {
        var text = Self.issueRef.replace(title, with: "")
        for pattern in [Self.brackets, Self.prefix, Self.brackets] { text = pattern.replace(text, with: "") }
        return text.nonBlank ?? title.trimmed
    }

    private static let issueRef = Pattern(#"\s*\(#\d+\)"#)
    private static let brackets = Pattern(#"^\s*(\[[^\]]*\]\s*)+"#)
    private static let prefix = Pattern(
        #"^(feat|fix|chore|docs|refactor|style|perf|test|build|ci|setting|hotfix|release)(\([^)]*\))?!?\s*:\s*"#, ignoreCase: true)
}

/// 표 칸에 넣을 초안. 줄은 `• {레포}` 와 그 아래 `- {요약}`.
public struct WeeklyDraft: Equatable, Sendable {
    let lines: [String]
    /// 요약하지 못해 제목으로 채웠으면 false.
    let isSummarized: Bool
}

public protocol DraftBuilding: Sendable {
    func mergedPRs(_ period: DateRange) async throws -> [DraftItem]
    func planItems() async throws -> [DraftItem]
    /// - Parameter refresh: 같은 재료로 만든 지난 요약을 쓰지 않고 새로 만든다.
    func draft(_ kind: DraftKind, period: DateRange, items: [DraftItem], refresh: Bool) async -> WeeklyDraft
}

public enum DraftKind: String, Sendable {
    case result, plan

    static let maxItems = 5
    private static let maxPlanInput = 30

    /// 요약 없이 제목만으로 만든 초안. 최근 다섯 건만 남긴다.
    func fallback(_ items: [DraftItem]) -> [String] {
        let recent = switch self {
        case .result: Array(items.sorted { $0.date < $1.date }.suffix(Self.maxItems))
        case .plan: Array(items.sorted { $0.date > $1.date }.prefix(Self.maxItems))
        }
        return Self.grouped(recent) { "- \($0.cleanTitle)" }
    }

    func prompt(_ items: [DraftItem]) -> String {
        switch self {
        case .result:
            return """
            아래는 이번 주에 머지한 PR 목록이에요(레포별로 묶음).
            이걸 한국어 주간 업무 실적으로 요약해 주세요.

            규칙:
            - 반드시 아래 형식만 출력: `• {레포 이름}` 줄 다음에 그 레포의 `- {한국어 요약}` 줄들.
            - `-` 줄은 모든 레포를 합쳐 최대 \(Self.maxItems) 줄. 관련 PR 은 한 줄로 합치고, 넘치면 의존성 업데이트 · CI 수정 같은 사소한 작업은 뺀다.
            - 한국어 주간 보고 말투의 간결한 명사형 종결(예: "베타 로그인 이메일 선택 드롭다운 추가", "~ 개선", "~ 수정").
            - 레포 이름은 그대로 쓴다.
            - 설명 · 머리말 · 맺음말 · 코드 블록 · 다른 마크다운 없이 위 형식의 줄만 출력.

            PR 목록:
            \(Self.grouped(items) { "- \($0.cleanTitle)" }.joined(separator: "\n"))
            """
        case .plan:
            let recent = Array(items.sorted { $0.date > $1.date }.prefix(Self.maxPlanInput))
            let lines = Self.grouped(recent) { item in
                "- \(item.cleanTitle)" + (item.labels.isEmpty ? "" : " [\(item.labels.joined(separator: ", "))]")
                    + (item.milestone.map { " (마일스톤: \($0))" } ?? "") + (item.isPullRequest ? " (진행 중 PR)" : "")
            }
            return """
            아래는 나에게 할당된 열린 이슈와 내가 올린 진행 중 PR 목록이에요(레포별로 묶음, 최근 갱신 순).
            이걸 한국어 다음 주 업무 계획으로 정리해 주세요.

            규칙:
            - 반드시 아래 형식만 출력: `• {레포 이름}` 줄 다음에 그 레포의 `- {한국어 계획}` 줄들.
            - `-` 줄은 모든 레포를 합쳐 최대 \(Self.maxItems) 줄. 관련 이슈 · PR 은 한 줄로 합친다.
            - 최근 갱신된 항목과 Fix · Feat 라벨 항목을 우선하고, 넘치면 오래되거나 사소한 항목은 뺀다.
            - "(진행 중 PR)" 항목은 이미 작업 중이니 "~ 마무리" 처럼 쓴다.
            - 다음 주 계획을 적는 한국어 주간 보고 말투의 간결한 명사형 종결(예: "결제 화면 리뉴얼 구현", "~ 대응", "~ 마무리").
            - 레포 이름은 그대로 쓴다.
            - 설명 · 머리말 · 맺음말 · 코드 블록 · 다른 마크다운 없이 위 형식의 줄만 출력.

            항목 목록:
            \(lines.joined(separator: "\n"))
            """
        }
    }

    /// 요약 결과에서 `•` · `-` 줄만 남긴다. 형식이 맞지 않으면 nil.
    static func parse(_ raw: String?) -> [String]? {
        var groups: [(repo: String, items: [String])] = []
        var count = 0
        for line in (raw ?? "").normalizedLines.map(\.trimmed) {
            if line.hasPrefix("•") {
                if let repo = line.dropFirst().description.nonBlank { groups.append(("• \(repo)", [])) }
            } else if line.hasPrefix("-"), !line.hasPrefix("--"), let text = line.dropFirst().description.nonBlank {
                guard !groups.isEmpty else { return nil }
                if count < maxItems {
                    groups[groups.count - 1].items.append("- \(text)")
                    count += 1
                }
            }
        }
        return count == 0 ? nil : groups.filter { !$0.items.isEmpty }.flatMap { [$0.repo] + $0.items }
    }

    private static func grouped(_ items: [DraftItem], line: (DraftItem) -> String) -> [String] {
        items.map(\.repo).uniqued().flatMap { repo in ["• \(repo)"] + items.filter { $0.repo == repo }.map(line) }
    }
}

/// GitHub 활동으로 초안을 만든다. 이슈는 PR 과 1:1 이라 실적에는 넣지 않는다.
public actor DraftBuilder: DraftBuilding {
    private let github: GitHubClient
    private let org: String
    private let summarize: @Sendable (String) async -> String?
    /// 재료 → 성공한 요약.
    private var cache: [String: [String]] = [:]

    /// - Parameter summarize: 지시문을 받아 요약을 돌려준다. 못 하면 nil.
    public init(github: GitHubClient, org: String, summarize: @escaping @Sendable (String) async -> String?) {
        self.github = github
        self.org = org
        self.summarize = summarize
    }

    public func mergedPRs(_ period: DateRange) async throws -> [DraftItem] {
        // 날짜만 쓰면 UTC 라 하루 경계가 9시간 어긋난다.
        let range = "\(period.start)T00:00:00+09:00..\(period.endInclusive)T23:59:59+09:00"
        var items: [DraftItem] = []
        var variables = ["q": "org:\(org) author:@me is:pr is:merged merged:\(range)"]
        for _ in 0..<5 {
            let search = try await github.query(Self.mergedQuery, variables: variables, as: MergedData.self).search
            items += search.nodes.compactMap { $0.item(\.mergedAt) }
            guard search.pageInfo.hasNextPage, let cursor = search.pageInfo.endCursor else { break }
            variables["after"] = cursor
        }
        return items.sorted { $0.date < $1.date }
    }

    public func planItems() async throws -> [DraftItem] {
        let data = try await github.query(Self.planQuery, variables: [
            "issues": "org:\(org) assignee:@me is:issue is:open sort:updated-desc",
            "prs": "org:\(org) author:@me is:pr is:open draft:false sort:updated-desc",
        ], as: PlanData.self)
        let prs = data.prs.nodes.compactMap { $0.item(\.updatedAt) }.map { item in
            var item = item
            item.isPullRequest = true
            return item
        }
        return (data.issues.nodes.compactMap { $0.item(\.updatedAt) } + prs).sorted { $0.date > $1.date }
    }

    public func draft(_ kind: DraftKind, period: DateRange, items: [DraftItem], refresh: Bool) async -> WeeklyDraft {
        guard !items.isEmpty else { return WeeklyDraft(lines: [], isSummarized: false) }
        let key = "\(kind.rawValue)|\(period.start)|\(period.endInclusive)|"
            + items.map { "\($0.isPullRequest)\($0.repo)#\($0.number):\($0.title):\($0.labels.sorted())" }.sorted().joined(separator: "|")
        if !refresh, let lines = cache[key] { return WeeklyDraft(lines: lines, isSummarized: true) }
        guard let lines = DraftKind.parse(await summarize(kind.prompt(items))) else {
            return WeeklyDraft(lines: kind.fallback(items), isSummarized: false)
        }
        cache[key] = lines
        return WeeklyDraft(lines: lines, isSummarized: true)
    }

    private struct Node: Decodable {
        struct Name: Decodable { let name: String? }
        struct Names: Decodable { let nodes: [Name] }
        struct Milestone: Decodable { let title: String? }
        let number: Int?
        let title, mergedAt, updatedAt: String?
        let repository: Name?
        let labels: Names?
        let milestone: Milestone?

        func item(_ date: KeyPath<Node, String?>) -> DraftItem? {
            guard let number, let title else { return nil }
            return DraftItem(repo: repository?.name ?? "", number: number, title: title, date: self[keyPath: date] ?? "",
                             labels: labels?.nodes.compactMap(\.name) ?? [], milestone: milestone?.title)
        }
    }

    private struct Nodes: Decodable { let nodes: [Node] }
    private struct PlanData: Decodable { let issues, prs: Nodes }
    private struct MergedData: Decodable {
        struct Search: Decodable {
            struct PageInfo: Decodable {
                let hasNextPage: Bool
                let endCursor: String?
            }
            let pageInfo: PageInfo
            let nodes: [Node]
        }
        let search: Search
    }

    private static let mergedQuery = """
    query($q: String!, $after: String) {
      search(query: $q, type: ISSUE, first: 100, after: $after) {
        pageInfo { hasNextPage endCursor }
        nodes { ... on PullRequest { number title mergedAt repository { name } } }
      }
    }
    """

    private static let planQuery = """
    query($issues: String!, $prs: String!) {
      issues: search(query: $issues, type: ISSUE, first: 30) {
        nodes { ... on Issue { number title updatedAt repository { name } labels(first: 5) { nodes { name } } milestone { title } } }
      }
      prs: search(query: $prs, type: ISSUE, first: 30) {
        nodes { ... on PullRequest { number title updatedAt repository { name } labels(first: 5) { nodes { name } } milestone { title } } }
      }
    }
    """
}

#if os(macOS)
/// 로컬 Claude Code CLI 로 요약한다. 없거나 실패하거나 60초를 넘기면 nil.
public enum ClaudeCLI {
    @Sendable public static func summarize(_ prompt: String) async -> String? {
        let environment = ProcessInfo.processInfo.environment
        let folders = [NSHomeDirectory() + "/.local/bin"] + (environment["PATH"]?.split(separator: ":").map(String.init) ?? [])
            + ["/opt/homebrew/bin", "/usr/local/bin"]
        guard let path = folders.map({ $0 + "/claude" }).first(where: FileManager.default.isExecutableFile) else { return nil }
        // 프로젝트 설정(CLAUDE.md)을 읽지 않도록 임시 폴더에서 실행한다.
        let result = try? await Subprocess.run(path, ["-p", "--model", "haiku", "--output-format", "text", prompt],
                                               directory: .temporaryDirectory, timeout: .seconds(60))
        guard let result, result.status == 0 else { return nil }
        return result.output.nonBlank
    }
}
#endif
