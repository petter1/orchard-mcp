import Foundation

/// Phone number helpers shared by Contacts and Messages. Foundation only, so
/// tests can compile it on its own.
enum PhoneNumbers {
    /// Comparison key: the last nine digits, so national (079 …) and
    /// international (+41 79 …, 0041 79 …) forms meet. Shorter numbers
    /// (short codes) must match in full.
    static func key(_ value: String) -> String? {
        let digits = value.replacingOccurrences(of: "(0)", with: "").filter(\.isNumber)
        guard digits.count >= 3 else { return nil }
        return digits.count > 9 ? String(digits.suffix(9)) : digits
    }

    /// International form of `value`, or nil when it already is one or the
    /// shape is unclear. "0…" gets the country code, "00…" becomes "+…",
    /// "+41 (0)79 …" loses the "(0)", a bare "+41791234567" block gets
    /// grouped when `format` knows its shape. Numbers without a leading 0 or + (short
    /// codes, local numbers without area code) stay as they are.
    static func international(_ value: String, countryCode: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let hadTrunkMarker = trimmed.contains("(0)")
        let cleaned = trimmed.replacingOccurrences(of: "(0)", with: "")
        guard cleaned.allSatisfy({ $0.isNumber || " -./()\u{00A0}+".contains($0) }) else { return nil }
        let digits = cleaned.filter(\.isNumber)
        let code = countryCode.filter(\.isNumber)
        guard !code.isEmpty, digits.count >= 6 else { return nil }

        let full: String
        if cleaned.hasPrefix("+") {
            // Already international: only "+41 (0)79 …" or a bare "+digits"
            // block changes. Values with the user's own spacing stay.
            guard hadTrunkMarker || cleaned.dropFirst().allSatisfy(\.isNumber) else { return nil }
            full = digits
        } else if digits.hasPrefix("00") {
            full = String(digits.dropFirst(2))
        } else if digits.hasPrefix("0") {
            full = code + digits.dropFirst()
        } else {
            return nil
        }
        let formatted = format(full)
        return formatted == trimmed ? nil : formatted
    }

    /// Groups "+" and the digits by the national numbering plan where the
    /// shape is unambiguous, otherwise returns "+" and the digits as one
    /// block. Only spaces are added; the digits never change.
    ///
    /// - CH +41, 9 digits: +41 79 123 45 67
    /// - LI +423, 7 digits: +423 234 56 78
    /// - DE +49 mobile 15x/16x/17x (10–11 digits): +49 176 12345678;
    ///   Berlin 30, Hamburg 40, Frankfurt 69, Munich 89 (7–10 digits): +49 30 1234567
    /// - AT +43 mobile 6xx (10–13 digits): +43 664 1234567; Vienna 1 (5–11 digits): +43 1 5123456
    /// - FR +33, 9 digits: +33 6 12 34 56 78
    /// - IT +39 mobile 3xx, 10 digits: +39 347 123 4567
    /// - NL +31 mobile 6, 9 digits: +31 6 12345678
    /// - UK +44 mobile 7, 10 digits: +44 7700 900123
    /// - US/CA +1, 10 digits: +1 212 555 0123
    static func format(_ digitsWithCountry: String) -> String {
        for (code, groups) in plans {
            guard digitsWithCountry.hasPrefix(code) else { continue }
            let national = String(digitsWithCountry.dropFirst(code.count))
            guard let sizes = groups(national), sizes.reduce(0, +) == national.count else { break }
            var parts = ["+" + code]
            var rest = Substring(national)
            for size in sizes {
                parts.append(String(rest.prefix(size)))
                rest = rest.dropFirst(size)
            }
            return parts.joined(separator: " ")
        }
        return "+" + digitsWithCountry
    }

    /// Country code and the group sizes of its national part, or nil when the
    /// shape is unclear. Country codes are prefix-free, so at most one matches.
    private static let plans: [(String, (String) -> [Int]?)] = [
        ("41", { $0.count == 9 ? [2, 3, 2, 2] : nil }),
        ("423", { $0.count == 7 ? [3, 2, 2] : nil }),
        ("49", { n in
            let len = n.count
            if ["15", "16", "17"].contains(String(n.prefix(2))), (10...11).contains(len) { return [3, len - 3] }
            if ["30", "40", "69", "89"].contains(String(n.prefix(2))), (7...10).contains(len) { return [2, len - 2] }
            return nil
        }),
        ("43", { n in
            let len = n.count
            if n.hasPrefix("6"), (10...13).contains(len) { return [3, len - 3] }
            if n.hasPrefix("1"), (5...11).contains(len) { return [1, len - 1] }
            return nil
        }),
        ("33", { n in n.count == 9 && n.first != "0" ? [1, 2, 2, 2, 2] : nil }),
        ("39", { n in n.hasPrefix("3") && n.count == 10 ? [3, 3, 4] : nil }),
        ("31", { n in n.hasPrefix("6") && n.count == 9 ? [1, 8] : nil }),
        ("44", { n in n.hasPrefix("7") && n.count == 10 ? [4, 6] : nil }),
        ("1", { n in n.count == 10 && !["0", "1"].contains(n.first) ? [3, 3, 4] : nil }),
    ]
}
