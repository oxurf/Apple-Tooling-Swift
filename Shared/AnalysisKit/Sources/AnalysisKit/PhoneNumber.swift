import Foundation

/// A phone number reduced to its digits, so that different spellings of it compare equal.
struct PhoneNumber {
    private let digits: String
    private let isInternational: Bool

    /// `nil` unless the whole text is a phone number.
    init?(_ text: String) {
        var source = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{00A0}", with: " ")
        guard source.range(of: #"^\+?[0-9(). -]+$"#, options: .regularExpression) != nil else { return nil }
        // "+44 (0)20 ..." spells out a trunk prefix that is not dialled.
        source = source.replacingOccurrences(of: "(0)", with: "")
        var digits = source.filter(\.isNumber)
        var isInternational = source.hasPrefix("+")
        if !isInternational, digits.hasPrefix("00") {
            isInternational = true
            digits.removeFirst(2)
        } else if !isInternational, digits.hasPrefix("0") {
            digits.removeFirst()
        }
        guard digits.count >= 7 else { return nil }
        self.digits = digits
        self.isInternational = isInternational
    }

    func isIdentical(to other: PhoneNumber) -> Bool { digits == other.digits }

    /// Whether this has extra leading digits without a "+" or "00" to mark them as a country code.
    func hasUnmarkedPrefix(over other: PhoneNumber) -> Bool {
        !isInternational && digits.count > other.digits.count
    }

    /// Also true when only one of the two spells out the country code.
    func matches(_ other: PhoneNumber) -> Bool {
        if isIdentical(to: other) { return true }
        if isInternational && other.isInternational { return false }
        let (short, long) = digits.count < other.digits.count ? (self, other) : (other, self)
        // Up to three digits of country code, plus the trunk "0" that some countries keep.
        return !short.isInternational && short.digits.count >= 8
            && (1...4).contains(long.digits.count - short.digits.count)
            && long.digits.hasSuffix(short.digits)
    }
}
