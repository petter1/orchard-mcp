import Foundation

/// Minimal RFC 822/MIME reader for exporting a message as PDF: finds the
/// HTML (or plain text) body and inline parts referenced by Content-ID.
/// Foundation only, so tests can compile it on its own.
struct MimePart {
    /// Header names lowercased, folded lines joined.
    let headers: [String: String]
    /// Body bytes as they appear in the source (still transfer-encoded).
    let rawBody: Data
    /// True when the source reached us as a decoded String (AppleScript
    /// `source of message`), so 8bit text is already UTF-8, not its charset.
    let bodyIsUTF8: Bool

    init(source: Data, bodyIsUTF8: Bool = true) {
        let (headerData, body) = MimePart.splitHeaderBody(source)
        self.headers = MimePart.parseHeaders(String(decoding: headerData, as: UTF8.self))
        self.rawBody = body
        self.bodyIsUTF8 = bodyIsUTF8
    }

    // MARK: Content type

    /// Lowercased media type, e.g. "text/html". Defaults to text/plain.
    var mediaType: String {
        let value = headers["content-type"] ?? "text/plain"
        return value.split(separator: ";", maxSplits: 1).first
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? "text/plain"
    }

    func parameter(_ name: String, of header: String = "content-type") -> String? {
        guard let value = headers[header] else { return nil }
        for piece in value.split(separator: ";").dropFirst() {
            let kv = piece.split(separator: "=", maxSplits: 1)
            guard kv.count == 2,
                  kv[0].trimmingCharacters(in: .whitespaces).lowercased() == name else { continue }
            return kv[1].trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return nil
    }

    var isAttachment: Bool {
        (headers["content-disposition"] ?? "").lowercased().hasPrefix("attachment")
    }

    /// Content-ID without angle brackets.
    var contentID: String? {
        headers["content-id"].map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t"))
        }
    }

    // MARK: Body

    /// Body with Content-Transfer-Encoding removed.
    var decodedBody: Data {
        switch (headers["content-transfer-encoding"] ?? "").lowercased().trimmingCharacters(in: .whitespaces) {
        case "base64":
            let compact = String(decoding: rawBody, as: UTF8.self)
                .components(separatedBy: .whitespacesAndNewlines).joined()
            return Data(base64Encoded: compact, options: .ignoreUnknownCharacters) ?? Data()
        case "quoted-printable":
            return MimePart.decodeQuotedPrintable(rawBody)
        default:
            return rawBody
        }
    }

    /// Body as text in its declared charset (UTF-8 for 8bit parts that
    /// already came through a String).
    var text: String {
        let data = decodedBody
        let encoding = (headers["content-transfer-encoding"] ?? "").lowercased()
        let isEncoded = encoding.contains("base64") || encoding.contains("quoted-printable")
        if bodyIsUTF8 && !isEncoded {
            return String(decoding: data, as: UTF8.self)
        }
        if let charset = parameter("charset") {
            let cf = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
            if cf != kCFStringEncodingInvalidId,
               let s = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))) {
                return s
            }
        }
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    /// Child parts of a multipart part, empty otherwise.
    var children: [MimePart] {
        guard mediaType.hasPrefix("multipart/"), let boundary = parameter("boundary") else { return [] }
        let delimiter = Data(("--" + boundary).utf8)
        var parts: [MimePart] = []
        var searchStart = rawBody.startIndex
        var partStart: Data.Index?
        while let range = rawBody.range(of: delimiter, in: searchStart..<rawBody.endIndex) {
            // A delimiter only counts at the start of a line.
            let atLineStart = range.lowerBound == rawBody.startIndex || rawBody[rawBody.index(before: range.lowerBound)] == 0x0A
            if !atLineStart {
                searchStart = range.upperBound
                continue
            }
            if let start = partStart {
                var end = range.lowerBound
                // Drop the line break that belongs to the delimiter.
                if end > start, rawBody[rawBody.index(before: end)] == 0x0A { end = rawBody.index(before: end) }
                if end > start, rawBody[rawBody.index(before: end)] == 0x0D { end = rawBody.index(before: end) }
                parts.append(MimePart(source: rawBody.subdata(in: start..<end), bodyIsUTF8: bodyIsUTF8))
            }
            let after = range.upperBound
            if rawBody[after...].starts(with: Data("--".utf8)) { break }
            // Skip to the next line.
            guard let newline = rawBody[after...].firstIndex(of: 0x0A) else { break }
            partStart = rawBody.index(after: newline)
            searchStart = partStart!
        }
        return parts
    }

    /// All non-multipart parts, depth first.
    var leaves: [MimePart] {
        let kids = children
        return kids.isEmpty ? [self] : kids.flatMap { $0.leaves }
    }

    // MARK: Export helpers

    /// HTML for rendering: the first HTML body part, else the first plain
    /// text part as preformatted text. `cid:` references become data URIs.
    func renderableHTML() -> String {
        let all = leaves
        let bodies = all.filter { !$0.isAttachment }
        var html: String
        if let part = bodies.first(where: { $0.mediaType == "text/html" }) {
            html = part.text
        } else if let part = bodies.first(where: { $0.mediaType == "text/plain" }) {
            html = "<pre style=\"white-space:pre-wrap;font:13px -apple-system,Helvetica,sans-serif\">\(MimePart.escapeHTML(part.text))</pre>"
        } else {
            html = ""
        }
        for part in all {
            guard let cid = part.contentID, !cid.isEmpty, html.contains("cid:\(cid)") else { continue }
            let uri = "data:\(part.mediaType);base64,\(part.decodedBody.base64EncodedString())"
            html = html.replacingOccurrences(of: "cid:\(cid)", with: uri)
        }
        return html
    }

    static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: Parsing

    private static func splitHeaderBody(_ data: Data) -> (Data, Data) {
        for separator in [Data("\r\n\r\n".utf8), Data("\n\n".utf8)] {
            if let range = data.range(of: separator) {
                return (data.subdata(in: data.startIndex..<range.lowerBound),
                        data.subdata(in: range.upperBound..<data.endIndex))
            }
        }
        return (data, Data())
    }

    private static func parseHeaders(_ text: String) -> [String: String] {
        var headers: [String: String] = [:]
        var current: (String, String)?
        for line in text.components(separatedBy: "\n") {
            let line = line.hasSuffix("\r") ? String(line.dropLast()) : line
            if let first = line.first, first == " " || first == "\t", let (name, value) = current {
                current = (name, value + " " + line.trimmingCharacters(in: .whitespaces))
                continue
            }
            if let (name, value) = current, headers[name] == nil { headers[name] = value }
            guard let colon = line.firstIndex(of: ":") else { current = nil; continue }
            current = (line[..<colon].trimmingCharacters(in: .whitespaces).lowercased(),
                       line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
        if let (name, value) = current, headers[name] == nil { headers[name] = value }
        return headers
    }

    static func decodeQuotedPrintable(_ data: Data) -> Data {
        var out = Data()
        out.reserveCapacity(data.count)
        let bytes = [UInt8](data)
        var i = 0
        func hex(_ b: UInt8) -> UInt8? {
            switch b {
            case 0x30...0x39: return b - 0x30
            case 0x41...0x46: return b - 0x37
            case 0x61...0x66: return b - 0x57
            default: return nil
            }
        }
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x3D { // "="
                if i + 1 < bytes.count, bytes[i + 1] == 0x0A { i += 2; continue }        // soft break \n
                if i + 2 < bytes.count, bytes[i + 1] == 0x0D, bytes[i + 2] == 0x0A { i += 3; continue } // soft break \r\n
                if i + 2 < bytes.count, let hi = hex(bytes[i + 1]), let lo = hex(bytes[i + 2]) {
                    out.append(hi << 4 | lo)
                    i += 3
                    continue
                }
            }
            out.append(b)
            i += 1
        }
        return out
    }
}
