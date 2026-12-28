import Compression
import Foundation

/// docx 를 읽고 한 항목만 바꿔 다시 묶는 최소 zip. 암호화 · zip64 · 분할은 지원하지 않는다 (Word 문서에는 없다).
struct ZipArchive {
    private struct Entry {
        let name: [UInt8]
        let method, flags, time, date: UInt16
        let crc: UInt32
        let compressedSize, size, offset: Int
    }

    private let bytes: [UInt8]
    private let entries: [Entry]

    init(_ data: Data) throws {
        let bytes = [UInt8](data)
        // 목록 끝 표시(22바이트) 뒤에 주석이 최대 64KB 올 수 있다.
        let from = max(0, bytes.count - 22 - 0xFFFF)
        guard bytes.count >= 22, let end = (from...(bytes.count - 22)).last(where: { Self.u32(bytes, $0) == 0x0605_4b50 }) else {
            throw MeowError("Word 문서가 아니에요")
        }
        let count = Int(Self.u16(bytes, end + 10))
        var at = Int(Self.u32(bytes, end + 16))
        guard at != 0xFFFF_FFFF, count != 0xFFFF else { throw MeowError("zip64 문서는 지원하지 않아요") }
        var entries: [Entry] = []
        for _ in 0..<count {
            guard at + 46 <= bytes.count, Self.u32(bytes, at) == 0x0201_4b50 else { throw MeowError("문서의 파일 목록이 올바르지 않아요") }
            let nameLength = Int(Self.u16(bytes, at + 28))
            guard at + 46 + nameLength <= bytes.count else { throw MeowError("문서가 잘렸어요") }
            let entry = Entry(
                name: Array(bytes[(at + 46)..<(at + 46 + nameLength)]), method: Self.u16(bytes, at + 10), flags: Self.u16(bytes, at + 8),
                time: Self.u16(bytes, at + 12), date: Self.u16(bytes, at + 14), crc: Self.u32(bytes, at + 16),
                compressedSize: Int(Self.u32(bytes, at + 20)), size: Int(Self.u32(bytes, at + 24)), offset: Int(Self.u32(bytes, at + 42)))
            guard entry.flags & 1 == 0 else { throw MeowError("암호화된 문서는 읽을 수 없어요") }
            entries.append(entry)
            at += 46 + nameLength + Int(Self.u16(bytes, at + 30)) + Int(Self.u16(bytes, at + 32))
        }
        self.bytes = bytes
        self.entries = entries
    }

    /// 없는 항목이면 nil.
    func read(_ name: String) throws -> [UInt8]? {
        guard let entry = entries.first(where: { $0.name == Array(name.utf8) }) else { return nil }
        let raw = try stored(entry)
        let content: [UInt8]
        switch entry.method {
        case 0: content = Array(raw)
        case 8: content = try Self.code(raw, capacity: entry.size, COMPRESSION_STREAM_DECODE)
        default: throw MeowError("지원하지 않는 압축 방식이에요 (\(entry.method))")
        }
        guard Self.crc32(content) == entry.crc else { throw MeowError("문서가 손상됐어요") }
        return content
    }

    /// 나머지 항목은 순서 · 압축된 내용 · 시각까지 그대로 둔다.
    func replacing(_ name: String, with content: [UInt8]) throws -> Data {
        var out = Data(), directory = Data()
        for entry in entries {
            var method = entry.method, crc = entry.crc, size = entry.size
            var body = try stored(entry)
            if entry.name == Array(name.utf8) {
                method = entry.method == 0 ? 0 : 8
                body = method == 0 ? content[...] : try Self.code(content[...], capacity: content.count + content.count / 100 + 1024, COMPRESSION_STREAM_ENCODE)[...]
                crc = Self.crc32(content)
                size = content.count
            }
            // 크기를 앞 머리말에 바로 적으므로 '뒤에 크기가 온다' 는 표시(비트 3)는 끈다.
            var common = Data()
            common.append16(20, entry.flags & ~8, method, entry.time, entry.date)
            common.append32(crc, UInt32(body.count), UInt32(size))
            common.append16(UInt16(entry.name.count), 0)

            let offset = UInt32(out.count)
            out.append32(0x0403_4b50)
            out.append(common)
            out.append(contentsOf: entry.name)
            out.append(contentsOf: body)

            directory.append32(0x0201_4b50)
            directory.append16(20)
            directory.append(common)
            directory.append16(0, 0, 0)
            directory.append32(0, offset)
            directory.append(contentsOf: entry.name)
        }
        let offset = UInt32(out.count)
        out.append(directory)
        out.append32(0x0605_4b50)
        out.append16(0, 0, UInt16(entries.count), UInt16(entries.count))
        out.append32(UInt32(directory.count), offset)
        out.append16(0)
        return out
    }

    private func stored(_ entry: Entry) throws -> ArraySlice<UInt8> {
        guard entry.offset + 30 <= bytes.count, Self.u32(bytes, entry.offset) == 0x0403_4b50 else { throw MeowError("문서의 파일 머리말이 올바르지 않아요") }
        let start = entry.offset + 30 + Int(Self.u16(bytes, entry.offset + 26)) + Int(Self.u16(bytes, entry.offset + 28))
        guard start + entry.compressedSize <= bytes.count else { throw MeowError("문서가 잘렸어요") }
        return bytes[start..<(start + entry.compressedSize)]
    }

    /// 머리말 없는 deflate.
    private static func code(_ input: ArraySlice<UInt8>, capacity: Int, _ operation: compression_stream_operation) throws -> [UInt8] {
        guard !input.isEmpty, capacity > 0 else { return [] }
        let coder = operation == COMPRESSION_STREAM_ENCODE ? compression_encode_buffer : compression_decode_buffer
        let output = input.withUnsafeBufferPointer { source in
            [UInt8](unsafeUninitializedCapacity: capacity) { buffer, count in
                count = coder(buffer.baseAddress!, capacity, source.baseAddress!, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard !output.isEmpty else { throw MeowError("문서의 압축을 처리하지 못했어요") }
        return output
    }

    private static let crcTable: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(~UInt32(0)) { crcTable[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }

    private static func u16(_ b: [UInt8], _ at: Int) -> UInt16 { UInt16(b[at]) | UInt16(b[at + 1]) << 8 }
    private static func u32(_ b: [UInt8], _ at: Int) -> UInt32 { UInt32(u16(b, at)) | UInt32(u16(b, at + 2)) << 16 }
}

private extension Data {
    mutating func append16(_ values: UInt16...) { for v in values { append(contentsOf: [UInt8(v & 0xFF), UInt8(v >> 8)]) } }
    mutating func append32(_ values: UInt32...) { for v in values { append16(UInt16(v & 0xFFFF), UInt16(v >> 16)) } }
}
