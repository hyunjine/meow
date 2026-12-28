import Foundation

/// Word 문서 본문의 첫 표.
struct DocxTable: Equatable {
    /// 표 앞의 첫 번째 비어 있지 않은 문단.
    let title: String?
    /// `rows[줄][칸]` = 그 칸의 문단들.
    let rows: [[[String]]]

    private static let documentPath = "word/document.xml"

    init(docx: Data) throws { try self.init(xml: Self.document(ZipArchive(docx))) }

    init(xml: [UInt8]) throws {
        let body = try Self.body(xml)
        let table = try Self.table(body)
        title = body.elements.prefix { $0 !== table }.filter { $0.isWord("p") }.compactMap { $0.paragraphText.nonBlank }.first
        rows = table.elements.filter { $0.isWord("tr") }.map { row in
            row.elements.filter { $0.isWord("tc") }.map(\.cellParagraphs)
        }
    }

    /// 한 줄에서 정한 칸의 문단만 바꾼다. 문서를 다시 쓰지 않고 그 칸의 원문만 갈아 끼워, 나머지는 바이트까지 그대로 남는다.
    static func replacing(docx: Data, row: Int, cells: [Int: [String]]) throws -> Data {
        let zip = try ZipArchive(docx)
        return try zip.replacing(documentPath, with: replacing(xml: document(zip), row: row, cells: cells))
    }

    static func replacing(xml: [UInt8], row: Int, cells: [Int: [String]]) throws -> [UInt8] {
        let rows = try table(body(xml)).elements.filter { $0.isWord("tr") }
        guard rows.indices.contains(row) else { throw MeowError("표에 \(row)번째 행이 없어요") }
        let columns = rows[row].elements.filter { $0.isWord("tc") }
        let edits = try cells.map { column, lines in
            guard columns.indices.contains(column) else { throw MeowError("행에 \(column)번째 칸이 없어요") }
            return (columns[column], lines)
        }
        // 뒤 칸부터 바꿔야 앞 칸의 위치가 어긋나지 않는다.
        var out = xml
        for (cell, lines) in edits.sorted(by: { $0.0.range.lowerBound > $1.0.range.lowerBound }) {
            out.replaceSubrange(cell.range, with: replacement(xml, cell, lines))
        }
        return out
    }

    /// 칸 속성은 그대로 두고, 첫 문단의 문단 · 글자 서식을 줄마다 되풀이한다.
    private static func replacement(_ source: [UInt8], _ cell: XMLElement, _ lines: [String]) -> [UInt8] {
        let prefix = cell.name.contains(":") ? cell.name.split(separator: ":")[0] + ":" : ""
        let template = cell.elements.first { $0.isWord("p") }
        let paragraphStyle = template?.elements.first { $0.isWord("pPr") }
        // 글자 서식은 첫 글자 묶음에서, 없으면 문단 기호에서 가져온다.
        let textStyle = template?.firstDescendant("r")?.elements.first { $0.isWord("rPr") } ?? paragraphStyle?.elements.first { $0.isWord("rPr") }
        let paragraphXML = paragraphStyle.map { Array(source[$0.range]) } ?? []
        let textXML = textStyle.map { withoutChangeTracking(source, $0) } ?? []

        var out: [UInt8]
        if cell.isSelfClosing {
            out = Array(String(decoding: source[cell.range], as: UTF8.self).dropLast(2).description.trimmed.utf8) + Array(">".utf8)
        } else {
            out = Array(source[cell.range.lowerBound..<cell.content.lowerBound])
        }
        for properties in cell.elements where properties.isWord("tcPr") { out += source[properties.range] }
        // 칸에는 문단이 적어도 하나 있어야 한다.
        for line in lines.isEmpty ? [""] : lines {
            out += Array("<\(prefix)p>".utf8) + paragraphXML
            if !line.isEmpty {
                out += Array("<\(prefix)r>".utf8) + textXML
                out += Array("<\(prefix)t xml:space=\"preserve\">\(escaped(line))</\(prefix)t></\(prefix)r>".utf8)
            }
            out += Array("</\(prefix)p>".utf8)
        }
        return out + (cell.isSelfClosing ? Array("</\(cell.name)>".utf8) : Array(source[cell.content.upperBound..<cell.range.upperBound]))
    }

    /// 서식에서 변경 추적 표시를 뺀다. 남겨 두면 새 글이 '추가됨' 으로 보인다.
    private static func withoutChangeTracking(_ source: [UInt8], _ style: XMLElement) -> [UInt8] {
        var out: [UInt8] = []
        var at = style.range.lowerBound
        for child in style.elements where ["ins", "del", "moveFrom", "moveTo", "rPrChange"].contains(where: child.isWord) {
            out += source[at..<child.range.lowerBound]
            at = child.range.upperBound
        }
        return out + source[at..<style.range.upperBound]
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func document(_ zip: ZipArchive) throws -> [UInt8] {
        guard let xml = try zip.read(documentPath) else { throw MeowError("Word 문서의 본문이 없어요") }
        return xml
    }

    private static func body(_ xml: [UInt8]) throws -> XMLElement {
        guard let body = try XMLElement.parse(xml).elements.first(where: { $0.isWord("body") }) else { throw MeowError("Word 문서의 본문이 없어요") }
        return body
    }

    private static func table(_ body: XMLElement) throws -> XMLElement {
        guard let table = body.elements.first(where: { $0.isWord("tbl") }) else { throw MeowError("문서에 표가 없어요") }
        return table
    }
}

private extension XMLElement {
    static let word = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    static let compatibility = "http://schemas.openxmlformats.org/markup-compatibility/2006"

    func isWord(_ name: String) -> Bool { localName == name && namespace == Self.word }

    /// 안쪽 표 · 묶음의 문단까지.
    var cellParagraphs: [String] {
        elements.flatMap { child in child.isWord("p") ? [child.paragraphText] : child.isWord("tcPr") ? [] : child.cellParagraphs }
    }

    var paragraphText: String {
        elements.map { child in
            if child.localName == "Fallback", child.namespace == Self.compatibility { return "" } // 같은 내용이 두 번 나오지 않게
            if ["del", "delText", "pPr", "rPr"].contains(where: child.isWord) { return "" }
            if child.isWord("t") { return child.text }
            if child.isWord("tab") { return "\t" }
            if child.isWord("br") || child.isWord("cr") { return "\n" }
            return child.paragraphText
        }.joined()
    }

    func firstDescendant(_ name: String) -> XMLElement? {
        for child in elements {
            if child.isWord(name) { return child }
            if let found = child.firstDescendant(name) { return found }
        }
        return nil
    }
}
