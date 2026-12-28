import Foundation

/// 원문 위치를 기억하는 작은 XML 트리. 문서를 다시 쓰지 않고 일부만 고칠 때 쓴다. DTD 는 받지 않는다.
final class XMLElement {
    /// 접두사를 포함한 이름.
    let name: String
    let namespace: String?
    private(set) var elements: [XMLElement] = []
    /// 태그를 포함한 전체 · 안쪽의 바이트 구간.
    private(set) var range: Range<Int>
    private(set) var content: Range<Int>
    private(set) var isSelfClosing = false
    /// 안쪽 글자를 모두 이은 것.
    private(set) var text = ""
    private let namespaces: [String: String]

    var localName: String { name.split(separator: ":").last.map(String.init) ?? name }

    private init(name: String, attributes: [(String, String)], parent: XMLElement?, range: Range<Int>) {
        self.name = name
        self.range = range
        content = range.upperBound..<range.upperBound
        var scope = parent?.namespaces ?? [:]
        for (key, value) in attributes {
            if key == "xmlns" { scope[""] = value }
            if key.hasPrefix("xmlns:") { scope[String(key.dropFirst(6))] = value }
        }
        namespaces = scope
        let parts = name.split(separator: ":")
        namespace = scope[parts.count > 1 ? String(parts[0]) : ""]
    }

    static func parse(_ source: [UInt8]) throws -> XMLElement {
        var stack: [XMLElement] = []
        var root: XMLElement?
        var at = 0

        func fail(_ reason: String = "문서가 잘렸어요") -> MeowError { MeowError("Word 문서를 읽지 못했어요 · \(reason)") }
        func string(_ range: Range<Int>) -> String { String(decoding: source[range], as: UTF8.self) }
        func starts(_ token: StaticString, _ at: Int) -> Bool {
            at + token.utf8CodeUnitCount <= source.count && token.withUTF8Buffer { source[at..<(at + $0.count)].elementsEqual($0) }
        }
        func find(_ token: StaticString, from: Int) throws -> Int {
            var i = from
            while i < source.count {
                if starts(token, i) { return i }
                i += 1
            }
            throw fail()
        }
        func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }

        while at < source.count {
            guard source[at] == UInt8(ascii: "<") else {
                let next = source[at...].firstIndex(of: UInt8(ascii: "<")) ?? source.count
                stack.last?.text += try decode(string(at..<next))
                at = next
                continue
            }
            if starts("<?", at) {
                at = try find("?>", from: at) + 2
            } else if starts("<!--", at) {
                at = try find("-->", from: at) + 3
            } else if starts("<![CDATA[", at) {
                let end = try find("]]>", from: at)
                stack.last?.text += string((at + 9)..<end)
                at = end + 3
            } else if starts("<!", at) {
                throw fail("DTD 가 있어요")
            } else if starts("</", at) {
                let end = try find(">", from: at)
                guard let open = stack.popLast(), open.name == string((at + 2)..<end).trimmed else { throw fail("태그 짝이 맞지 않아요") }
                open.content = open.content.lowerBound..<at
                open.range = open.range.lowerBound..<(end + 1)
                stack.last?.text += open.text
                at = end + 1
            } else {
                // 시작 태그
                let start = at
                at += 1
                while at < source.count, !isSpace(source[at]), source[at] != UInt8(ascii: ">"), source[at] != UInt8(ascii: "/") { at += 1 }
                let name = string((start + 1)..<at)
                var attributes: [(String, String)] = []
                var isSelfClosing = false
                while true {
                    while at < source.count, isSpace(source[at]) { at += 1 }
                    guard at < source.count else { throw fail() }
                    if source[at] == UInt8(ascii: ">") {
                        at += 1
                        break
                    }
                    if starts("/>", at) {
                        at += 2
                        isSelfClosing = true
                        break
                    }
                    let equals = try find("=", from: at)
                    let key = string(at..<equals).trimmed
                    var open = equals + 1
                    while open < source.count, isSpace(source[open]) { open += 1 }
                    guard open < source.count, source[open] == UInt8(ascii: "\"") || source[open] == UInt8(ascii: "'"),
                          let close = source[(open + 1)...].firstIndex(of: source[open]) else { throw fail("속성이 올바르지 않아요") }
                    // 이름공간 말고는 쓰지 않는다.
                    if key.hasPrefix("xmlns") { attributes.append((key, try decode(string((open + 1)..<close)))) }
                    at = close + 1
                }
                let element = XMLElement(name: name, attributes: attributes, parent: stack.last, range: start..<at)
                element.isSelfClosing = isSelfClosing
                if let parent = stack.last { parent.elements.append(element) } else if root == nil { root = element }
                if !isSelfClosing { stack.append(element) }
            }
        }
        guard stack.isEmpty, let root else { throw fail() }
        return root
    }

    private static func decode(_ text: String) throws -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var rest = text[...]
        while let amp = rest.firstIndex(of: "&") {
            guard let end = rest[amp...].firstIndex(of: ";") else { throw MeowError("Word 문서의 문자 참조를 읽지 못했어요") }
            out += rest[..<amp]
            let entity = rest[rest.index(after: amp)..<end]
            if let named = ["lt": "<", "gt": ">", "amp": "&", "quot": "\"", "apos": "'"][String(entity)] {
                out += named
            } else {
                let code = entity.hasPrefix("#x") || entity.hasPrefix("#X") ? UInt32(entity.dropFirst(2), radix: 16) : UInt32(entity.dropFirst())
                guard entity.hasPrefix("#"), let scalar = code.flatMap(Unicode.Scalar.init) else { throw MeowError("Word 문서에 모르는 문자 참조가 있어요 (&\(entity);)") }
                out.unicodeScalars.append(scalar)
            }
            rest = rest[rest.index(after: end)...]
        }
        return out + rest
    }
}
