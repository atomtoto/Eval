import Foundation

/// The parts of one sheet line: `body -> conversion = # comment`.
/// A comment starts at the first `#` or `//`. Before it, the first `->`, `=>` or `→`
/// introduces a display conversion: the engine evaluates the body and shows its
/// result in the unit after the arrow. A final `=` (`E =`, `v → km/h =`, or
/// `v = → km/h`) asks the line to show its value; it belongs to neither the body
/// nor the conversion. All ranges are indexes into `source`.
public struct LineSyntax: Sendable, Equatable {
    /// The line, without the characters of its formula that nobody sees or that look like another.
    public let source: String
    /// The line as it is in its sheet.
    let typed: String
    /// Text before the comment, spacing included.
    public let contentRange: Range<String.Index>
    /// Content before the conversion arrow and the result request, spacing included.
    public let bodyRange: Range<String.Index>
    /// The first arrow outside the comment.
    public let arrowRange: Range<String.Index>?
    /// Trimmed text after the first arrow, without a final request `=`; empty right
    /// after the arrow when no unit follows.
    public let conversionRange: Range<String.Index>?
    /// Arrows outside the comment. A meaningful line has at most one.
    public let arrowCount: Int
    /// The comment with its marker.
    public let commentRange: Range<String.Index>?
    /// The trailing `=` that asks for the line's value: the last non-blank character
    /// of the content before the comment, or of the body when it precedes the arrow
    /// (`v = → km/h`), provided it is not the end of a `==`.
    public let resultRequestRange: Range<String.Index>?
    /// The first `=` or `==` of the body.
    public let separatorRange: Range<String.Index>?
    /// Every `=` or `==` of the body. The engine accepts at most one.
    public let separatorCount: Int
    /// The declared name when the first separator is a single `=` after an identifier.
    public let definitionName: String?
    /// For `name = ? unit`, the text after the question mark (empty without a unit).
    /// The engine then solves for `name`; every other line has none.
    public let unknownUnit: String?

    public init(_ line: String) {
        var source = line, contentEnd = Self.contentEnd(of: source)
        let hasArrow = source[..<contentEnd].utf8.contains(UInt8(ascii: ">")) && source[..<contentEnd].contains("=>")
        if hasArrow || source[..<contentEnd].unicodeScalars.contains(where: { Self.reading(of: $0) != $0 }) {
            let formula = String(String.UnicodeScalarView(source[..<contentEnd].unicodeScalars.compactMap(Self.reading)))
                .replacingOccurrences(of: "=>", with: "→")
            source = formula + source[contentEnd...]
            contentEnd = Self.contentEnd(of: source)
        }
        self.source = source
        typed = line
        contentRange = source.startIndex..<contentEnd
        commentRange = contentEnd < source.endIndex ? contentEnd..<source.endIndex : nil

        let arrows = Self.arrows(in: source[contentRange])
        arrowRange = arrows.first
        arrowCount = arrows.count
        var request = Self.trailingRequest(in: source[..<contentEnd])
        var conversionEnd = request?.lowerBound ?? contentEnd
        if request == nil, let arrow = arrows.first {
            request = Self.trailingRequest(in: source[..<arrow.lowerBound])
            conversionEnd = contentEnd
        }
        resultRequestRange = request
        let bodyEnd = min(arrows.first?.lowerBound ?? contentEnd, request?.lowerBound ?? contentEnd)
        bodyRange = source.startIndex..<bodyEnd
        conversionRange = arrows.first.map { arrow in
            let target = source[arrow.upperBound..<max(arrow.upperBound, conversionEnd)]
            guard let start = target.firstIndex(where: { !$0.isWhitespace }),
                  let last = target.lastIndex(where: { !$0.isWhitespace }) else {
                return arrow.upperBound..<arrow.upperBound
            }
            return start..<source.index(after: last)
        }

        let separators = Self.separators(in: source[bodyRange])
        separatorRange = separators.first
        separatorCount = separators.count
        if let separator = separators.first, source[separator] == "=" {
            let name = source[..<separator.lowerBound].trimmingCharacters(in: .whitespaces)
            definitionName = ExpressionParser.isIdentifier(name) ? name : nil
        } else {
            definitionName = nil
        }
        if definitionName != nil, separators.count == 1, let separator = separators.first {
            let value = source[separator.upperBound..<bodyEnd].trimmingCharacters(in: .whitespacesAndNewlines)
            unknownUnit = value.hasPrefix("?") ? String(value.dropFirst()).trimmingCharacters(in: .whitespaces) : nil
        } else {
            unknownUnit = nil
        }
    }

    /// Where the comment starts.
    private static func contentEnd(of source: String) -> String.Index {
        let marker = source.firstIndex(of: "#") ?? source.endIndex
        return source.range(of: "//").map { min($0.lowerBound, marker) } ?? marker
    }

    /// What a character stands for in a formula copied from a web page or from a document: nothing when
    /// nobody sees it, or the sign that it looks like.
    private static func reading(of scalar: Unicode.Scalar) -> Unicode.Scalar? {
        guard scalar.value >= 0xAD else { return scalar }
        return signs[scalar] ?? (scalar.properties.isDefaultIgnorableCodePoint ? nil : scalar)
    }

    private static let signs: [Unicode.Scalar: Unicode.Scalar] = [
        "\u{2010}": "-", "\u{2011}": "-", "\u{2012}": "-", "\u{FE63}": "-", "\u{FF0D}": "-",
        "\u{2217}": "*", "\u{204E}": "*", "\u{2219}": "·", "\u{2027}": "·", "\u{A78F}": "·",
        "\u{2A2F}": "×", "\u{2715}": "×", "\u{2716}": "×", "\u{2215}": "/", "\u{2044}": "/", "\u{2236}": ":",
        "\u{21D2}": "→", "\u{27F6}": "→", "\u{2794}": "→", "\u{279C}": "→", "\u{279D}": "→", "\u{279E}": "→", "\u{27A1}": "→",
        // Signs that a page writes but does not draw: sin⁡x, 2⁢x.
        "\u{2061}": " ", "\u{2062}": "*",
    ]

    /// True when the line ends with the request `=` (`a =`, `E = 0,5 * m * v² =`).
    public var requestsResult: Bool { resultRequestRange != nil }

    /// True when the line itself asks for its value: with a final `=`, with a unit
    /// to show it in (`→ km/h`), or as an unknown to solve (`v = ? m/s`).
    public var requestsValue: Bool { requestsResult || arrowRange != nil || unknownUnit != nil }

    public var content: String { String(source[contentRange]) }
    public var body: String { String(source[bodyRange]) }
    public var conversion: String? { conversionRange.map { String(source[$0]) } }
    public var comment: String? { commentRange.map { String(source[$0]) } }
    /// `==` asks for a comparison; a single `=` declares or states an equality.
    public var isComparison: Bool { separatorRange.map { source[$0] == "==" } ?? false }

    /// The unit of an arrow written inside parentheses, as in `(E → kWh) * 2`.
    var unitInParentheses: String? {
        guard let arrowRange, let conversion, let end = conversion.firstIndex(of: ")"), !conversion[..<end].contains("("),
              source[bodyRange.lowerBound..<arrowRange.lowerBound].reduce(0, { $0 + ($1 == "(" ? 1 : $1 == ")" ? -1 : 0) }) > 0 else { return nil }
        return conversion[..<end].trimmingCharacters(in: .whitespaces)
    }

    /// Adds, replaces or removes (`nil` or blank) the display conversion, keeping
    /// the body, the spacing and the comment verbatim. A blank body gains none.
    public func replacingConversion(_ symbol: String?) -> String {
        let symbol = symbol?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bodyEnd = trimmedBody?.upperBound ?? bodyRange.lowerBound
        guard let arrowRange, let conversionRange else {
            guard !symbol.isEmpty, trimmedBody != nil else { return source }
            return Self.joined(String(source[..<bodyEnd]) + " → " + symbol, source[bodyEnd...])
        }
        if symbol.isEmpty {
            // `v = → km/h` keeps its request, which precedes the arrow.
            let kept = resultRequestRange.flatMap { $0.upperBound <= arrowRange.lowerBound ? $0.upperBound : nil } ?? bodyEnd
            let body = String(source[..<kept]), rest = source[conversionRange.upperBound...]
            // A body ending in "/" must not fuse with a "//" comment into "///".
            return body.hasSuffix("/") && rest.first == "/" ? body + " " + rest : body + rest
        }
        if conversionRange.isEmpty {
            return Self.joined(String(source[..<arrowRange.upperBound]) + " " + symbol, source[arrowRange.upperBound...])
        }
        return String(source[..<conversionRange.lowerBound]) + symbol + source[conversionRange.upperBound...]
    }

    /// The line followed by the request `=`, before any comment and after any
    /// conversion (`E → kWh =`). Lines that already request their value, notes
    /// and blank lines come back unchanged.
    public func addingResultRequest() -> String {
        let content = source[contentRange]
        guard !requestsResult, let last = content.lastIndex(where: { !$0.isWhitespace }) else { return source }
        let end = source.index(after: last)
        return String(source[..<end]) + " =" + source[end...]
    }

    /// Replaces the body's text, keeping its surrounding spacing, the conversion
    /// and the comment verbatim. Editors use it to change only the formula.
    public func replacingBody(_ body: String) -> String {
        let body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmedBody else { return Self.joined(body, source[bodyRange.upperBound...]) }
        return String(source[..<trimmedBody.lowerBound]) + body + source[trimmedBody.upperBound...]
    }

    private var trimmedBody: Range<String.Index>? {
        let body = source[bodyRange]
        guard let first = body.firstIndex(where: { !$0.isWhitespace }),
              let last = body.lastIndex(where: { !$0.isWhitespace }) else { return nil }
        return first..<source.index(after: last)
    }

    /// Keeps at least one space before a following conversion or comment.
    private static func joined(_ text: String, _ rest: Substring) -> String {
        guard let next = rest.first, !next.isWhitespace, !text.isEmpty else { return text + rest }
        return text + " " + rest
    }

    private static func arrows(in text: Substring) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(after: index)
            if text[index] == "→" {
                result.append(index..<next)
            } else if text[index] == "-", next < text.endIndex, text[next] == ">" {
                result.append(index..<text.index(after: next))
                index = text.index(after: next)
                continue
            }
            index = next
        }
        return result
    }

    /// The final `=` of `text` when it asks for a value: the last non-blank character,
    /// not the end of a `==`, `!=`, `<=` or `>=`, with something before it.
    private static func trailingRequest(in text: Substring) -> Range<String.Index>? {
        guard let last = text.lastIndex(where: { !$0.isWhitespace }), text[last] == "=",
              last > text.startIndex else { return nil }
        let before = text[..<last]
        guard let previous = before.last, !"=!<>".contains(previous),
              before.contains(where: { !$0.isWhitespace }) else { return nil }
        return last..<text.index(after: last)
    }

    /// `=` and `==` in reading order; `===` counts as `==` followed by `=`.
    static func separators(in text: Substring) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var index = text.startIndex
        while index < text.endIndex {
            var next = text.index(after: index)
            if text[index] == "=" {
                if next < text.endIndex, text[next] == "=" { next = text.index(after: next) }
                result.append(index..<next)
            }
            index = next
        }
        return result
    }
}

extension String {
    /// The lines of a sheet, whatever separates them: a text copied from a document may
    /// hold other line breaks than `\n`, which the apps would show on a single line.
    var sheetLines: [String] {
        split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    }
}
