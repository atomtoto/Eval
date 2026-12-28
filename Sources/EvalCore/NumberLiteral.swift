import Foundation

/// A number as it is written in a sheet: `2,5`, `1e-3`, `2 500`, `1,234.56`, `½`.
///
/// Comma and point are both decimal separators. Groups of three digits are accepted
/// when nothing else can be meant: separated by a space or an apostrophe (`2 500`,
/// `1 234 567,8`), or by a comma or point that repeats or that another decimal
/// separator follows (`1,234,567`, `1.234,56`). A lone `1,500` stays 1.5.
///
/// A class keeps the parser's tokens small, and its recursion within a 512 KB stack.
final class NumberLiteral: Sendable {
    let value: Double
    /// The number without separators, with a decimal point: `1234.56`, `1.5e-3`.
    /// Trailing zeros are kept, since they carry the precision that was typed.
    let normalized: String
    /// The characters of the literal, up to `end` (excluded).
    let range: Range<Int>
    /// Whether the decimal separator is a comma, as in 2,3.
    let hasDecimalComma: Bool
    /// What separates the groups of three digits, if anything does.
    let groupSeparator: Character?
    /// The vulgar fraction that ends the number: `½` in `2½`.
    let fraction: Character?

    init(value: Double, normalized: String, range: Range<Int>, hasDecimalComma: Bool = false,
         groupSeparator: Character? = nil, fraction: Character? = nil) {
        self.value = value
        self.normalized = normalized
        self.range = range
        self.hasDecimalComma = hasDecimalComma
        self.groupSeparator = groupSeparator
        self.fraction = fraction
    }

    enum Failure: Error, Equatable {
        /// A separator without any digit.
        case noDigits
        /// A second decimal separator, at this offset.
        case secondSeparator(Int)
        case outOfRange
    }

    static func isDigit(_ character: Character) -> Bool { "0123456789".contains(character) }

    /// The separators of groups that cannot be decimal: spaces of any width and apostrophes.
    static func isNeutralSeparator(_ character: Character) -> Bool {
        character == " " || character == "\u{00A0}" || character == "\u{202F}" || character == "\u{2009}"
            || character == "'" || character == "’"
    }

    /// The narrow space that shows groups of digits, whatever separated them.
    static let displayedSeparator = "\u{202F}"

    private static let fractions: [Character: Double] = [
        "½": 1.0 / 2, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "¼": 1.0 / 4, "¾": 3.0 / 4,
        "⅕": 1.0 / 5, "⅖": 2.0 / 5, "⅗": 3.0 / 5, "⅘": 4.0 / 5, "⅙": 1.0 / 6, "⅚": 5.0 / 6,
        "⅐": 1.0 / 7, "⅛": 1.0 / 8, "⅜": 3.0 / 8, "⅝": 5.0 / 8, "⅞": 7.0 / 8, "⅑": 1.0 / 9, "⅒": 1.0 / 10
    ]

    /// Whether a number starts at `index`: a digit, a decimal point, a comma before a digit or a fraction.
    static func starts(at index: Int, in characters: [Character]) -> Bool {
        let character = characters[index]
        return isDigit(character) || character == "." || isDecimalComma(at: index, in: characters)
            || fractions[character] != nil
    }

    /// A comma is decimal only before a digit: 2,5 is a number, max(2, 3) has a comma.
    static func isDecimalComma(at index: Int, in characters: [Character]) -> Bool {
        index + 1 < characters.count && characters[index] == "," && isDigit(characters[index + 1])
    }

    /// Reads the number that starts at `start`, where `starts(at:in:)` is true.
    static func scan(_ characters: [Character], at start: Int) throws -> NumberLiteral {
        if let fraction = fractions[characters[start]] {
            return NumberLiteral(value: fraction, normalized: String(fraction), range: start..<start + 1,
                                 fraction: characters[start])
        }
        var index = start
        var whole = "", decimals = ""
        var groupSeparator: Character?
        var separator: Character?
        if let grouped = grouped(characters, at: start) {
            (whole, groupSeparator, index) = (grouped.digits, grouped.separator, grouped.end)
        } else {
            while index < characters.count, isDigit(characters[index]) {
                whole.append(characters[index])
                index += 1
            }
        }
        if index < characters.count, characters[index] == "." || isDecimalComma(at: index, in: characters),
           characters[index] != groupSeparator, !multiplies(at: index, in: characters) {
            separator = characters[index]
            index += 1
            while index < characters.count, isDigit(characters[index]) {
                decimals.append(characters[index])
                index += 1
            }
            if let (digits, end) = groupedDecimals(characters, after: index, first: decimals) {
                decimals += digits
                index = end
            }
        }
        guard !whole.isEmpty || !decimals.isEmpty else { throw Failure.noDigits }
        var normalized = whole + (separator == nil ? "" : "." + decimals)
        if index < characters.count, characters[index] == "." || isDecimalComma(at: index, in: characters),
           !multiplies(at: index, in: characters), !(separator != nil && startsPowerOfTen(at: index, in: characters)) {
            throw Failure.secondSeparator(index)
        }
        // 2½, but not 2,5½.
        if separator == nil, index < characters.count, let fraction = fractions[characters[index]] {
            guard let value = Double(whole).map({ $0 + fraction }), value.isFinite else { throw Failure.outOfRange }
            return NumberLiteral(value: value, normalized: String(value), range: start..<index + 1,
                                 groupSeparator: groupSeparator, fraction: characters[index])
        }
        if let exponent = exponent(at: index, in: characters) {
            normalized += exponent.text
            index = exponent.end
        }
        guard let value = Double(normalized), value.isFinite else { throw Failure.outOfRange }
        return NumberLiteral(value: value, normalized: normalized, range: start..<index,
                             hasDecimalComma: separator == ",", groupSeparator: groupSeparator)
    }

    /// `5,2.10^-3` and `5,2.10⁻³`: after a decimal number, a point before 10 and a power
    /// multiplies, as it is written at school. After a whole number, `5.10^3` stays the
    /// power of a decimal, which an advice on the line explains.
    static func startsPowerOfTen(at index: Int, in characters: [Character]) -> Bool {
        guard index + 3 < characters.count, characters[index] == ".",
              characters[index + 1] == "1", characters[index + 2] == "0" else { return false }
        return "^⁰¹²³⁴⁵⁶⁷⁸⁹⁻⁺".contains(characters[index + 3])
    }

    /// `U.I`, `4180 J.kg⁻¹.K⁻¹`: a point before a name or a parenthesis multiplies.
    static func multiplies(at index: Int, in characters: [Character]) -> Bool {
        guard index + 1 < characters.count, characters[index] == "." else { return false }
        // 2.e3 is 2000.
        if index > 0, isDigit(characters[index - 1]), exponent(at: index + 1, in: characters) != nil { return false }
        return characters[index + 1] == "(" || ExpressionParser.isIdentifierStart(characters[index + 1])
    }

    /// An e/E is a scientific exponent only when followed by digits: `e-3` in 1e-3.
    private static func exponent(at index: Int, in characters: [Character]) -> (text: String, end: Int)? {
        guard index < characters.count, characters[index] == "e" || characters[index] == "E" else { return nil }
        var end = index + 1
        var text = "e"
        if end < characters.count, "+-−–".contains(characters[end]) {
            text += characters[end] == "+" ? "+" : "-"
            end += 1
        }
        guard end < characters.count, isDigit(characters[end]) else { return nil }
        while end < characters.count, isDigit(characters[end]) {
            text.append(characters[end])
            end += 1
        }
        return (text, end)
    }

    /// The digits of a whole part written in groups of three, or nil when it is not.
    private static func grouped(_ characters: [Character], at start: Int) -> (digits: String, separator: Character, end: Int)? {
        var index = start
        var digits = ""
        while index < characters.count, isDigit(characters[index]) {
            digits.append(characters[index])
            index += 1
        }
        guard (1...3).contains(digits.count), digits.first != "0", index < characters.count else { return nil }
        let separator = characters[index]
        guard isNeutralSeparator(separator) || separator == "," || separator == "." else { return nil }
        var groups = 0
        while index + 3 < characters.count, characters[index] == separator,
              characters[index + 1...index + 3].allSatisfy(isDigit),
              index + 4 == characters.count || !isDigit(characters[index + 4]) {
            digits += String(characters[index + 1...index + 3])
            index += 4
            groups += 1
        }
        guard groups > 0 else { return nil }
        if separator == "," || separator == "." {
            // 1,500 is 1.5: only a second group or the other separator tells them apart.
            let other: Character = separator == "," ? "." : ","
            let isDecimal = index + 1 < characters.count && characters[index] == other && isDigit(characters[index + 1])
            guard groups > 1 || isDecimal else { return nil }
        }
        return (digits, separator, index)
    }

    /// The other groups of decimals written like tables of constants do: `602 176 634` in
    /// 1,602 176 634, or `383 7139` in 9.109 383 7139. Groups have three digits; the last
    /// may be of another length once two full groups precede it.
    private static func groupedDecimals(_ characters: [Character], after start: Int,
                                        first: String) -> (digits: String, end: Int)? {
        guard first.count == 3, start < characters.count, isNeutralSeparator(characters[start]) else { return nil }
        let separator = characters[start]
        var index = start
        var digits = "", groups = 1
        while index + 1 < characters.count, characters[index] == separator, isDigit(characters[index + 1]) {
            var end = index + 1
            while end < characters.count, isDigit(characters[end]) { end += 1 }
            let count = end - index - 1
            guard count == 3 || (groups > 1 && count <= 4) else { break }
            digits += String(characters[index + 1..<end])
            index = end
            groups += 1
            if count != 3 { break }
        }
        return digits.isEmpty ? nil : (digits, index)
    }

    /// The literal as the formula draws it: in the language's decimal separator, with a
    /// narrow space between the groups when some were typed, and × 10ⁿ apart.
    var displayed: (mantissa: String, exponent: Int?) {
        if let fraction {
            // Maybe more than an integer holds.
            let whole = String(format: "%.0f", value.rounded(.down))
            return ((whole == "0" ? "" : Self.grouping(whole, isGrouped: groupSeparator != nil)) + String(fraction), nil)
        }
        let parts = normalized.split(separator: "e", omittingEmptySubsequences: false)
        let digits = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        var mantissa = Self.grouping(String(digits[0]), isGrouped: groupSeparator != nil)
        if digits.count == 2 { mantissa += EvalLanguage.decimalSeparator + digits[1] }
        return (mantissa, parts.count == 2 ? Int(parts[1]) : nil)
    }

    private static func grouping(_ digits: String, isGrouped: Bool) -> String {
        isGrouped ? Self.grouping(digits, separator: displayedSeparator) : digits
    }

    /// Digits in groups of three from the right: 1234567 gives 1 234 567.
    static func grouping(_ digits: String, separator: String) -> String {
        var result = ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index).isMultiple(of: 3) { result += separator }
            result.append(digit)
        }
        return result
    }
}
