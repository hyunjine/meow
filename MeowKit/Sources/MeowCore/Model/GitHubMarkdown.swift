import Foundation

/// GitHub 본문(GFM)을 마크다운 렌더러가 그릴 수 있게 다듬는다.
/// HTML 주석을 지우고, 흔한 태그는 마크다운으로, 나머지 태그는 내용만 남긴다. 코드 블록 · 인라인 코드는 건드리지 않는다.
public enum GitHubMarkdown {
    public static func preprocess(_ raw: String) -> String {
        splitByCodeFence(raw.normalizedNewlines)
            .map { $0.isCode ? $0.text : transformProse($0.text) }
            .joined()
            .trimmed
    }

    /// 알림 미리보기용 — 마크다운 기호를 걷어낸 평문.
    public static func plainText(_ raw: String) -> String {
        preprocess(raw)
            .components(separatedBy: "\n")
            .filter { !fenceOpen.matches($0) }
            .map { line in
                var line = mdImage.replace(line) { $0[1] }
                line = mdLink.replace(line) { $0[1] }
                line = linePrefix.replace(line, with: "")
                return emphasis.replace(line, with: "")
            }
            .joined(separator: "\n")
            .trimmed
    }

    private struct Segment {
        let text: String
        let isCode: Bool
    }

    /// 펜스 코드 블록(``` / ~~~)과 그 밖의 본문을 나눈다. 닫히지 않은 펜스는 끝까지 코드로 본다.
    private static func splitByCodeFence(_ text: String) -> [Segment] {
        var segments: [Segment] = []
        var prose = "", code = ""
        var fence: String?
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            let withNewline = index == 0 ? line : "\n" + line
            if let marker = fence {
                code += withNewline
                let trimmed = line.trimmed
                if trimmed.count >= marker.count, trimmed.allSatisfy({ $0 == marker.first }) {
                    segments.append(Segment(text: code, isCode: true))
                    code = ""
                    fence = nil
                }
            } else if let open = fenceOpen.firstGroups(line) {
                if !prose.isEmpty { segments.append(Segment(text: prose, isCode: false)) }
                prose = ""
                fence = open[1]
                code += withNewline
            } else {
                prose += withNewline
            }
        }
        if !code.isEmpty { segments.append(Segment(text: code, isCode: true)) }
        if !prose.isEmpty { segments.append(Segment(text: prose, isCode: false)) }
        return segments
    }

    /// 인라인 코드는 자리표시자로 잠시 빼 두었다가 되돌린다.
    private static func transformProse(_ text: String) -> String {
        var codeSpans: [String] = []
        var s = inlineCode.replace(text) { match in
            codeSpans.append(match[0])
            return "\(placeholder)\(codeSpans.count - 1)\(placeholder)"
        }
        s = htmlComment.replace(s, with: "")
        s = imgTag.replace(s) { image($0[0]) }
        s = aTag.replace(s) { match in
            let href = attribute("href", in: match[1])?.nonBlank
            let label = anyTag.replace(match[2], with: "").nonBlank ?? href ?? ""
            return href.map { "[\(label)](\(destination($0)))" } ?? label
        }
        s = summaryTag.replace(s) { "\n\n**\(anyTag.replace($0[1], with: "").trimmed)**\n\n" }
        s = headingTag.replace(s) { match in
            "\n\n\(String(repeating: "#", count: Int(match[1]) ?? 1)) \(anyTag.replace(match[2], with: "").trimmed)\n\n"
        }
        s = boldTag.replace(s, with: "**")
        s = italicTag.replace(s, with: "*")
        s = codeTag.replace(s, with: "`")
        s = hrTag.replace(s, with: "\n\n---\n\n")
        s = blockTag.replace(s, with: "\n\n")
        s = s.components(separatedBy: "\n").map { line in
            // 표 행 안의 <br> 은 줄을 끊으면 표가 깨지므로 공백으로.
            brTag.replace(line, with: line.trimmed.hasPrefix("|") ? " " : "  \n")
        }.joined(separator: "\n")
        s = anyTag.replace(s, with: "")
        s = blankLines.replace(s, with: "\n\n")
        return placeholderRef.replace(s) { match in
            Int(match[1]).flatMap { codeSpans.indices.contains($0) ? codeSpans[$0] : nil } ?? match[0]
        }
    }

    private static func image(_ tag: String) -> String {
        guard let src = attribute("src", in: tag)?.nonBlank else { return "" }
        let alt = (attribute("alt", in: tag) ?? "").filter { !"[]".contains($0) }.trimmed
        return "![\(alt)](\(destination(src)))"
    }

    /// 공백 · 괄호가 든 주소는 `<...>` 로 감싸 링크가 깨지지 않게 한다.
    private static func destination(_ url: String) -> String {
        let url = url.trimmed
        return url.contains { $0.isWhitespace || "()".contains($0) } ? "<\(url)>" : url
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = Pattern(#"\b\#(name)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#, ignoreCase: true)
        return pattern.firstGroups(tag).map { $0.dropFirst().first { !$0.isEmpty } ?? "" }
    }

    private static let placeholder = "\u{E000}"
    private static let placeholderRef = Pattern("\u{E000}(\\d+)\u{E000}")
    private static let fenceOpen = Pattern(#"^\s*(`{3,}|~{3,}).*$"#)
    private static let inlineCode = Pattern(#"(`+)(?:(?!\1).)+?\1"#)
    private static let blankLines = Pattern(#"\n[ \t]*\n(?:[ \t]*\n)+"#)
    private static let htmlComment = Pattern(#"<!--[\s\S]*?(?:-->|\z)"#)
    private static let imgTag = Pattern(#"<img\b[^>]*>"#, ignoreCase: true)
    private static let aTag = Pattern(#"<a\b([^>]*)>([\s\S]*?)</a\s*>"#, ignoreCase: true)
    private static let summaryTag = Pattern(#"<summary\b[^>]*>([\s\S]*?)</summary\s*>"#, ignoreCase: true)
    private static let headingTag = Pattern(#"<h([1-6])\b[^>]*>([\s\S]*?)</h\1\s*>"#, ignoreCase: true)
    private static let boldTag = Pattern(#"</?(?:b|strong)\s*>"#, ignoreCase: true)
    private static let italicTag = Pattern(#"</?(?:i|em)\s*>"#, ignoreCase: true)
    private static let codeTag = Pattern(#"</?code\s*>"#, ignoreCase: true)
    private static let hrTag = Pattern(#"<hr\b[^>]*/?>"#, ignoreCase: true)
    private static let blockTag = Pattern(#"</?(?:p|div|details|blockquote)\b[^>]*>"#, ignoreCase: true)
    private static let brTag = Pattern(#"<br\s*/?>"#, ignoreCase: true)
    private static let anyTag = Pattern(#"</?[a-zA-Z][a-zA-Z0-9-]*(?:\s[^<>]*)?/?>"#)
    private static let mdImage = Pattern(#"!\[([^\]]*)\]\([^)]*\)"#)
    private static let mdLink = Pattern(#"\[([^\]]*)\]\([^)]*\)"#)
    private static let linePrefix = Pattern(#"^\s*(?:#{1,6}\s+|>\s?|[-*+]\s+\[[ xX]\]\s+|[-*+]\s+|\d+\.\s+)"#)
    private static let emphasis = Pattern(#"\*\*|__|`"#)
}
