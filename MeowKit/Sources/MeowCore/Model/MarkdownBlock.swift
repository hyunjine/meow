import Foundation

/// GitHub 마크다운을 화면에 그릴 블록으로 나눈 것. 해석은 Foundation 의 GFM 파서에 맡긴다.
public indirect enum MarkdownBlock: Equatable, Sendable {
    case heading(Int, AttributedString)
    case paragraph(AttributedString)
    case image(url: String, alt: String)
    case code(String)
    case quote([MarkdownBlock])
    case list([Item])
    case table(header: [AttributedString], rows: [[AttributedString]])
    case divider

    public struct Item: Equatable, Sendable {
        public enum Marker: Equatable, Sendable {
            case bullet
            case number(Int)
            /// 읽기 전용 체크박스.
            case task(Bool)
        }

        public var marker: Marker
        public var blocks: [MarkdownBlock]
    }

    public static func parse(_ raw: String) -> [MarkdownBlock] {
        let source = GitHubMarkdown.preprocess(raw)
        guard !source.isBlank else { return [] }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        guard let text = try? AttributedString(markdown: autolinked(source), options: options) else { return [.paragraph(AttributedString(source))] }
        // 바깥 블록이 먼저 오도록 뒤집어 둔다.
        let leaves = text.runs[\.presentationIntent].map { intent, range in
            Leaf(path: Array((intent?.components ?? []).reversed()), text: AttributedString(text[range]))
        }
        return blocks(leaves[...], depth: 0)
    }

    private struct Leaf {
        var path: [PresentationIntent.IntentType]
        var text: AttributedString
    }

    private static func blocks(_ leaves: ArraySlice<Leaf>, depth: Int) -> [MarkdownBlock] {
        groups(leaves, depth: depth).flatMap { group -> [MarkdownBlock] in
            guard let first = group.first, first.path.count > depth else { return group.flatMap { inline($0.text) } }
            switch first.path[depth].kind {
            case .header(let level): return [.heading(level, group.map(\.text).reduce(AttributedString(), +))]
            case .codeBlock:
                let code = group.map { String($0.text.characters) }.joined()
                return [.code(code.hasSuffix("\n") ? String(code.dropLast()) : code)]
            case .thematicBreak: return [.divider]
            case .blockQuote: return [.quote(blocks(group, depth: depth + 1))]
            case .unorderedList: return [.list(items(group, depth: depth + 1, ordered: false))]
            case .orderedList: return [.list(items(group, depth: depth + 1, ordered: true))]
            case .table(let columns): return [table(group, depth: depth + 1, columns: columns.count)]
            default: return group.flatMap { inline($0.text) }
            }
        }
    }

    /// 같은 블록에 속한 이웃끼리 묶는다.
    private static func groups(_ leaves: ArraySlice<Leaf>, depth: Int) -> [ArraySlice<Leaf>] {
        var result: [ArraySlice<Leaf>] = []
        var start = leaves.startIndex
        func identity(_ index: Int) -> Int? { leaves[index].path.count > depth ? leaves[index].path[depth].identity : nil }
        for index in leaves.indices where index > start && identity(index) != identity(start) {
            result.append(leaves[start..<index])
            start = index
        }
        if start < leaves.endIndex { result.append(leaves[start...]) }
        return result
    }

    private static func items(_ leaves: ArraySlice<Leaf>, depth: Int, ordered: Bool) -> [Item] {
        groups(leaves, depth: depth).map { group in
            var blocks = blocks(group, depth: depth + 1)
            var marker = Item.Marker.bullet
            if ordered, let path = group.first?.path, path.count > depth, case .listItem(let ordinal) = path[depth].kind { marker = .number(ordinal) }
            // 파서가 체크박스를 글자로 남겨 두어 여기서 떼어 낸다.
            if case .paragraph(var text)? = blocks.first {
                let prefix = String(text.characters.prefix(4))
                if let checked = ["[ ] ": false, "[x] ": true, "[X] ": true][prefix] {
                    text.removeSubrange(text.startIndex..<text.index(text.startIndex, offsetByCharacters: 4))
                    blocks[0] = .paragraph(text)
                    marker = .task(checked)
                }
            }
            return Item(marker: marker, blocks: blocks)
        }
    }

    private static func table(_ leaves: ArraySlice<Leaf>, depth: Int, columns: Int) -> MarkdownBlock {
        var header = [AttributedString](repeating: "", count: columns)
        var rows: [[AttributedString]] = []
        for group in groups(leaves, depth: depth) {
            guard let path = group.first?.path, path.count > depth else { continue }
            var cells = [AttributedString](repeating: "", count: columns)
            for leaf in group where leaf.path.count > depth + 1 {
                // 빈 칸은 조각이 없어 열 번호로 자리를 찾는다.
                if case .tableCell(let column) = leaf.path[depth + 1].kind, column < columns { cells[column] += leaf.text }
            }
            if case .tableHeaderRow = path[depth].kind { header = cells } else { rows.append(cells) }
        }
        return .table(header: header, rows: rows)
    }

    /// 문단 안의 이미지는 따로 떼어 블록으로 만든다.
    private static func inline(_ text: AttributedString) -> [MarkdownBlock] {
        var result: [MarkdownBlock] = []
        var pending = AttributedString()
        func flush() {
            if !String(pending.characters).isBlank { result.append(.paragraph(pending)) }
            pending = AttributedString()
        }
        for run in text.runs {
            if let url = run.imageURL {
                flush()
                result.append(.image(url: url.absoluteString, alt: String(text[run.range].characters)))
            } else {
                pending += AttributedString(text[run.range])
            }
        }
        flush()
        return result
    }

    /// 그냥 적힌 주소도 GitHub 처럼 눌리게 한다. 코드 · 이미 링크인 것은 건드리지 않는다.
    private static func autolinked(_ source: String) -> String {
        var fenced = false
        return source.components(separatedBy: "\n").map { line in
            if fence.matches(line) {
                fenced.toggle()
                return line
            }
            guard !fenced, line.contains("http"), !line.contains("`"), !line.hasPrefix("    ") else { return line }
            return bareURL.replace(line) { "\($0[1])<\($0[2])>" }
        }.joined(separator: "\n")
    }

    private static let fence = Pattern(#"^\s*(?:`{3,}|~{3,})"#)
    private static let bareURL = Pattern(#"(^|[\s(（:])(https?://[^\s<>()]*[^\s<>().,;:!?'"*_~\]])(?=$|[\s).,;:!?])"#)
}
