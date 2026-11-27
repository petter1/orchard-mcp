import Foundation

/// Reads the text of a Messages `attributedBody` blob without instantiating
/// archived objects. Messages writes an NSAttributedString with NSArchiver
/// (typedstream); a few rows use NSKeyedArchiver. Unknown shapes return nil
/// instead of a guess. Layout learned from anipottsbuilds/imessage-mcp (MIT),
/// src/archive.ts. Foundation only, so tests can compile it on its own.
enum MessageText {
    static let maxBlobBytes = 4 * 1024 * 1024

    /// The two root prefixes Messages writes: an NSAttributedString or an
    /// NSMutableAttributedString whose string is an NSString or NSMutableString,
    /// up to the '+' that precedes the UTF-8 text.
    private static let typedstreamRoots: [[UInt8]] = [
        "040b73747265616d747970656481e803840140848484124e5341747472696275746564537472696e67008484084e534f626a656374008592848484084e53537472696e67019484012b",
        "040b73747265616d747970656481e803840140848484194e534d757461626c6541747472696275746564537472696e67008484124e5341747472696275746564537472696e67008484084e534f626a6563740085928484840f4e534d757461626c65537472696e67018484084e53537472696e67019584012b",
    ].map(bytes(hex:))

    static func decode(_ blob: Data) -> String? {
        guard blob.count <= maxBlobBytes else { return nil }
        let bytes = [UInt8](blob)
        return decodeTypedstream(bytes) ?? decodeKeyed(blob)
    }

    /// Text of a message row: the plain `text` column when it has content,
    /// else the decoded attributedBody. U+FFFC alone marks an attachment.
    static func text(column: String?, attributedBody: Data?) -> String? {
        if let column = column, !column.isEmpty, column != "\u{FFFC}" { return column }
        if let blob = attributedBody, let decoded = decode(blob) {
            let cleaned = decoded.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? nil : cleaned
        }
        return nil
    }

    private static func decodeTypedstream(_ bytes: [UInt8]) -> String? {
        guard bytes.count >= 24,
              let root = typedstreamRoots.first(where: { bytes.count >= $0.count && Array(bytes[0..<$0.count]) == $0 }),
              let encoded = length(bytes, at: root.count),
              encoded.length >= 0, encoded.length <= maxBlobBytes else { return nil }
        if encoded.length == 0, encoded.next == bytes.count - 2,
           bytes[encoded.next] == 0x86, bytes[encoded.next + 1] == 0x86 {
            return ""
        }
        guard encoded.next + encoded.length < bytes.count else { return nil }
        var cursor = encoded.next + encoded.length
        guard cursor + 5 < bytes.count,
              Array(bytes[cursor...(cursor + 5)]) == [0x86, 0x84, 0x02, 0x69, 0x49, 0x01],
              let run = length(bytes, at: cursor + 6) else { return nil }
        cursor = run.next
        guard cursor < bytes.count - 2, bytes[cursor] == 0x92, bytes[bytes.count - 1] == 0x86,
              let text = String(bytes: bytes[encoded.next..<(encoded.next + encoded.length)], encoding: .utf8) else {
            return nil
        }
        // The run length counts UTF-16 units of the first attribute run.
        let units = text.utf16.count
        guard run.length >= 0, run.length <= units, !(units > 0 && run.length == 0) else { return nil }
        return text
    }

    private static func length(_ bytes: [UInt8], at offset: Int) -> (length: Int, next: Int)? {
        guard offset < bytes.count else { return nil }
        let marker = bytes[offset]
        if marker <= 0x7f { return (Int(marker), offset + 1) }
        if marker == 0x81, offset + 2 < bytes.count {
            return (Int(bytes[offset + 1]) | Int(bytes[offset + 2]) << 8, offset + 3)
        }
        if marker == 0x82, offset + 4 < bytes.count {
            let value = Int32(bitPattern: UInt32(bytes[offset + 1]) | UInt32(bytes[offset + 2]) << 8
                | UInt32(bytes[offset + 3]) << 16 | UInt32(bytes[offset + 4]) << 24)
            return value >= 0 ? (Int(value), offset + 5) : nil
        }
        return nil
    }

    /// NSKeyedArchiver fallback with secure coding: only NSAttributedString
    /// and the classes it is allowed to contain are decoded.
    private static func decodeKeyed(_ blob: Data) -> String? {
        guard blob.starts(with: Data("bplist00".utf8)) else { return nil }
        let value = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: blob)
        return value?.string
    }

    private static func bytes(hex: String) -> [UInt8] {
        var out: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            out.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        return out
    }
}
