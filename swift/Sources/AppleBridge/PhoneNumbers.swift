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
    /// "+41 (0)79 …" loses the "(0)". Numbers without a leading 0 or + (short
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
            guard hadTrunkMarker else { return nil }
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

    /// "+41 79 123 45 67" for Swiss numbers with nine national digits,
    /// otherwise "+" and the digits as one block.
    static func format(_ digitsWithCountry: String) -> String {
        if digitsWithCountry.hasPrefix("41"), digitsWithCountry.count == 11 {
            let n = Array(digitsWithCountry.dropFirst(2))
            return "+41 \(String(n[0..<2])) \(String(n[2..<5])) \(String(n[5..<7])) \(String(n[7..<9]))"
        }
        return "+" + digitsWithCountry
    }
}
