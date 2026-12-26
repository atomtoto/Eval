import Foundation

/// An expression of a line with the tokens it was read from.
struct ParsedMember {
    let text: String
    /// The position of `text` in the line, in characters.
    let offset: Int
    let sheetNames: SheetNames
    var parser: ExpressionParser

    var tokens: [ExpressionParser.Token] { parser.tokens }

    /// The whole member, in characters of the line.
    var characters: Range<Int> { offset..<offset + text.count }

    /// Tokens as characters of the line.
    func characters(_ range: Range<Int>) -> Range<Int> {
        guard let last = range.last else { return offset + tokens[range.lowerBound].start..<offset + tokens[range.lowerBound].start }
        return offset + tokens[range.lowerBound].start..<offset + tokens[last].end
    }

    func text(_ range: Range<Int>) -> String {
        let characters = characters(range)
        return String(Array(text)[characters.lowerBound - offset..<characters.upperBound - offset])
    }

    /// Replaces what separates a token from the one before.
    func gap(before index: Int, _ text: String) -> LineEdit {
        LineEdit(range: offset + tokens[index - 1].end..<offset + tokens[index].start, text: text)
    }

    func name(at index: Int) -> String? {
        guard tokens.indices.contains(index), case .identifier(let name) = tokens[index].kind else { return nil }
        return name
    }

    func isSpaced(_ index: Int) -> Bool { index > 0 && tokens[index].start > tokens[index - 1].end }

    // MARK: Names

    /// The tokens read as names: neither units after a number, nor functions, nor signs.
    var nameIndices: [Int] {
        tokens.indices.filter { index in
            guard let name = name(at: index) else { return false }
            return name != "√" && !ExpressionParser.isUnitSign(name) && !parser.unitTokens.contains(index) && !isCall(at: index)
        }
    }

    var names: [String] { nameIndices.compactMap { name(at: $0) } }

    /// The names that may turn out to be units, when a formula uses them as variables:
    /// not `5 * m`, but T in `n * R * T`, and m in `0,5 m v²`.
    var possibleUnits: [String] {
        var indices = nameIndices.filter { index in
            guard index > 0 else { return true }
            if case .number = tokens[index - 1].kind { return false }
            guard index > 1, [.multiply, .divide].contains(tokens[index - 1].kind), case .number = tokens[index - 2].kind else { return true }
            return false
        }
        for suffix in parser.suffixes where !suffix.isCompact && startsFactor(suffix.units.upperBound) {
            indices += suffix.units.filter { name(at: $0) != nil }
        }
        return indices.sorted().compactMap { name(at: $0) }
    }

    /// Whether a power follows a name: `e²` is the square of the elementary charge.
    func isSquared(_ name: String) -> Bool {
        nameIndices.contains { self.name(at: $0) == name && tokens[$0 + 1].kind == .power }
    }

    /// Whether a name is the function of a call, with or without parentheses.
    func isCall(at index: Int) -> Bool {
        guard let name = name(at: index) else { return false }
        let next = tokens[index + 1].kind
        if next == .leftParenthesis {
            return ExpressionParser.function(named: name) != nil || sheetNames.functions[name] != nil
        }
        guard name != "√", let function = ExpressionParser.function(named: name), function.arity.lowerBound == 1,
              !sheetNames.variables.contains(name) else { return false }
        if case .number = next { return true }
        if case .identifier = next { return isSpaced(index + 1) }
        return next == .power || next == .bar
    }

    // MARK: Operands

    private func startsFactor(_ index: Int) -> Bool {
        switch tokens[index].kind {
        case .number, .identifier, .leftParenthesis: return true
        default: return false
        }
    }

    /// The token after the operand that starts at `index`: a number, a name, a call or a
    /// group in parentheses, with its power.
    func operandEnd(from index: Int) -> Int {
        guard index < tokens.count - 1 else { return tokens.count - 1 }
        var end = index + 1
        if tokens[index].kind == .leftParenthesis {
            end = closing(index) + 1
        } else if isCall(at: index) {
            if tokens[end].kind == .power { end = operandEnd(from: end + 1) }
            if tokens[end].kind == .leftParenthesis {
                end = closing(end) + 1
            } else {
                end = operandEnd(from: end)
                while startsFactor(end), !isSpaced(end) { end = operandEnd(from: end) }
            }
        } else if name(at: index) == "√" {
            end = operandEnd(from: end)
        }
        while end < tokens.count - 1, tokens[end].kind == .factorial { end += 1 }
        if end < tokens.count - 1, tokens[end].kind == .power {
            end += 1
            while tokens[end].kind == .minus || tokens[end].kind == .plus { end += 1 }
            end = operandEnd(from: end)
        }
        return min(end, tokens.count - 1)
    }

    /// The parenthesis that closes the one at `index`, or the last token.
    private func closing(_ index: Int) -> Int {
        var depth = 0
        for position in index..<tokens.count {
            if tokens[position].kind == .leftParenthesis { depth += 1 }
            if tokens[position].kind == .rightParenthesis {
                depth -= 1
                if depth == 0 { return position }
            }
        }
        return tokens.count - 2
    }

    /// The factors written one after the other without an operator: the first token of
    /// each one after the operand at `start`, and the token after the last.
    func product(from start: Int) -> (factors: [Int], end: Int) {
        var factors: [Int] = []
        var end = operandEnd(from: start)
        while startsFactor(end) {
            factors.append(end)
            end = operandEnd(from: end)
        }
        return (factors, end)
    }

    /// Whether `*` or `/` ties the number and its units to a name: `0,5 m * v²`.
    func multipliesName(around suffix: ExpressionParser.UnitSuffix) -> Bool {
        let candidates = Set(nameIndices)
        func finds(_ range: some Sequence<Int>, opening: ExpressionParser.TokenKind, closing: ExpressionParser.TokenKind) -> Bool {
            var depth = 0
            for index in range {
                if tokens[index].kind == opening { depth += 1 }
                if tokens[index].kind == closing { depth -= 1 }
                if depth < 0 || (depth == 0 && [.plus, .minus, .semicolon, .end].contains(tokens[index].kind)) { return false }
                if candidates.contains(index) { return true }
            }
            return false
        }
        return finds(suffix.units.upperBound..<tokens.count, opening: .leftParenthesis, closing: .rightParenthesis)
            || finds((0..<suffix.number).reversed(), opening: .rightParenthesis, closing: .leftParenthesis)
    }

    // MARK: Shapes

    /// The units of a member that is only a number with units attached, such as `5m/s` or `80kg`.
    var attachedUnits: (symbols: [String], start: Int)? {
        let start = tokens.firstIndex { $0.kind != .minus && $0.kind != .plus } ?? 0
        guard case .number = tokens[start].kind, name(at: start + 1) != nil, !isSpaced(start + 1) else { return nil }
        let units = start + 1..<tokens.count - 1
        let isChain = parser.suffixes.contains { $0.isCompact && $0.units == units }
        guard isChain || units.count == 1 else { return nil }
        let symbols = units.compactMap { name(at: $0) }
        guard symbols.allSatisfy({ UnitCatalog.lookup($0) != nil && !ExpressionParser.isUnitSign($0) }) else { return nil }
        return (symbols, units.lowerBound)
    }

    /// The last `+` or `-` between two terms outside parentheses.
    var lastSign: Int? { signs(in: 0..<tokens.count - 1).last }

    func hasSign(in range: Range<Int>) -> Bool { !signs(in: range).isEmpty }

    private func signs(in range: Range<Int>) -> [Int] {
        var depth = 0
        return range.filter { index in
            switch tokens[index].kind {
            case .leftParenthesis: depth += 1
            case .rightParenthesis: depth -= 1
            case .plus, .minus:
                guard depth == 0, index > 0 else { return false }
                switch tokens[index - 1].kind {
                case .number, .identifier, .rightParenthesis, .factorial, .bar: return true
                default: return false
                }
            default: break
            }
            return false
        }
    }

    func endsProduct(at index: Int) -> Bool {
        [.end, .plus, .minus, .rightParenthesis, .semicolon].contains(tokens[index].kind)
    }

    struct Call {
        let whole: Range<Int>
        let argument: Range<Int>
        let hasParentheses: Bool
    }

    /// The calls of sin, cos and tan.
    var trigonometricCalls: [Call] {
        tokens.indices.compactMap { index in
            guard let name = name(at: index), ["sin", "cos", "tan"].contains(name), isCall(at: index) else { return nil }
            var start = index + 1
            if tokens[start].kind == .power { start = operandEnd(from: start + 1) }
            if tokens[start].kind == .leftParenthesis {
                let end = closing(start)
                guard start + 1 < end else { return nil }
                return Call(whole: index..<end + 1, argument: start + 1..<end, hasParentheses: true)
            }
            let end = operandEnd(from: index)
            return start < end ? Call(whole: index..<end, argument: start..<end, hasParentheses: false) : nil
        }
    }
}

// MARK: - Mistakes

extension LineAdvisor {
    /// What to write instead of a line that has no value, when the sheet or the notation tells.
    func correctionOfMistake(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        if let correction = equationInsteadOfDuplicate(line) ?? joinedName(line) ?? declarationInsteadOfComparison(line)
            ?? repairedSyntax(line) ?? exponential(line) {
            return LineAdvice(corrections: [correction])
        }
        return LineAdvice(corrections: respelledNames(line, outcome) + [respelledTarget(line)])
    }

    private func characters(_ range: Range<String.Index>, in line: ParsedLine) -> Range<Int> {
        let source = line.source
        let start = source.distance(from: source.startIndex, to: range.lowerBound)
        return start..<start + source.distance(from: range.lowerBound, to: range.upperBound)
    }

    private func body(of line: ParsedLine) -> Range<Int> { characters(line.syntax.bodyRange, in: line) }

    /// `E = 0,5 * m * v²` beside `E = 1000 J` states an equation.
    private func equationInsteadOfDuplicate(_ line: ParsedLine) -> LineCorrection? {
        guard let name = line.name, line.issue == nil, line.unknown == nil, resolver.declarations(of: name).count > 1,
              line.literalUnit == nil, line.left?.isNumericExpression == false, let separator = line.syntax.separatorRange else { return nil }
        var edits = [LineEdit(range: characters(separator, in: line), text: "==")]
        // An equality has no value to show.
        if let request = line.syntax.resultRequestRange { edits.append(LineEdit(range: characters(request, in: line), text: "")) }
        return correction(line, edits, showing: body(of: line))
    }

    /// `vitesse moyenne = 12 m/s`
    private func joinedName(_ line: ParsedLine) -> LineCorrection? {
        guard let joined = line.joinedName, let separator = line.syntax.separatorRange else { return nil }
        let left = characters(line.source.startIndex..<separator.lowerBound, in: line)
        let start = line.source.prefix(while: \.isWhitespace).count
        return correction(line, [LineEdit(range: start..<left.upperBound, text: joined + " ")], showing: body(of: line))
    }

    /// `m == 80 kg` where nothing declares m.
    private func declarationInsteadOfComparison(_ line: ParsedLine) -> LineCorrection? {
        guard line.syntax.isComparison, line.syntax.separatorCount == 1, line.members.count == 2, let separator = line.syntax.separatorRange,
              ExpressionParser.isIdentifier(line.members[0].text), !resolver.isDeclared(line.members[0].text),
              let right = line.right, AdjustableVariable.isLiteralWithUnits(right) else { return nil }
        return correction(line, [LineEdit(range: characters(separator, in: line), text: "=")], showing: body(of: line))
    }

    /// `max(2, 3)` or a parenthesis that nothing closes.
    private func repairedSyntax(_ line: ParsedLine) -> LineCorrection? {
        guard line.issue != nil, let member = line.members.last else { return nil }
        let tokens = member.tokens
        var edits: [LineEdit] = []
        for (index, token) in tokens.enumerated() where token.kind == .comma {
            edits.append(LineEdit(range: member.characters(index..<index + 1), text: ";"))
        }
        // max(2,3) reads a decimal number.
        if edits.isEmpty, let start = tokens.indices.first(where: { index in
            member.name(at: index).flatMap { ExpressionParser.function(named: $0) }.map { $0.arity.lowerBound > 1 } == true
                && tokens[index + 1].kind == .leftParenthesis
        }), start + 3 < tokens.count, let literal = tokens[start + 2].literal, literal.hasDecimalComma,
           tokens[start + 3].kind == .rightParenthesis {
            let written = member.text(start + 2..<start + 3)
            edits.append(LineEdit(range: member.characters(start + 2..<start + 3), text: written.replacingOccurrences(of: ",", with: "; ")))
        }
        let depth = tokens.reduce(0) { $0 + ($1.kind == .leftParenthesis ? 1 : $1.kind == .rightParenthesis ? -1 : 0) }
        let end = member.characters.upperBound
        if (1...5).contains(depth) { edits.append(LineEdit(range: end..<end, text: String(repeating: ")", count: depth))) }
        if depth == -1, tokens[tokens.count - 2].kind == .rightParenthesis { edits.append(LineEdit(range: end - 1..<end, text: "")) }
        return correction(line, edits, showing: member.characters)
    }

    /// `e^(-t / tau)`, where e is the elementary charge. `e²` stays the square of the charge
    /// beside other names, as in `e²/(4π * epsilon_0)`.
    func exponential(_ line: ParsedLine) -> LineCorrection? {
        guard !resolver.isDeclared("e") else { return nil }
        for member in line.members {
            for index in member.nameIndices where member.name(at: index) == "e" && member.tokens[index + 1].kind == .power {
                let exponent = index + 2..<member.operandEnd(from: index)
                guard !exponent.isEmpty else { continue }
                if !exponent.contains(where: { member.name(at: $0) != nil }), member.names.count > 1 { continue }
                let written = member.text(exponent)
                let argument = member.tokens[exponent.lowerBound].kind == .leftParenthesis ? written : "(\(written))"
                return correction(line, [LineEdit(range: member.characters(index..<exponent.upperBound), text: "exp" + argument)],
                                  showing: member.characters)
            }
        }
        return nil
    }

    // MARK: Unknown names

    /// What the first name without a meaning was probably meant to be.
    private func respelledNames(_ line: ParsedLine, _ outcome: LineOutcome) -> [LineCorrection?] {
        for member in line.members {
            for index in member.nameIndices {
                guard let name = member.name(at: index), !isKnown(name, in: line) else { continue }
                if let correction = inOtherCase(name, in: line, outcome) { return [correction] }
                return edits(for: name, at: index, in: member).map { correction(line, [$0], showing: member.characters) }
                    + [conversionWord(name, at: index, in: member, line)]
            }
        }
        return []
    }

    private func isKnown(_ name: String, in line: ParsedLine) -> Bool {
        if line.function?.parameters.contains(name) == true || !resolver.declarations(of: name).isEmpty
            || ConstantCatalog.lookup(name) != nil || UnitCatalog.lookup(name) != nil { return true }
        // A name asked for is known when an equation contains it.
        return resolver.isDeclared(name) && resolver.solutionExists(for: name)
    }

    private func edits(for name: String, at index: Int, in member: ParsedMember) -> [LineEdit] {
        let range = member.characters(index..<index + 1)
        func followsNumber() -> Bool {
            guard index > 0, case .number = member.tokens[index - 1].kind else { return false }
            return true
        }
        // 5 x 10^3 and 5x10^3
        if followsNumber(), name.lowercased().hasPrefix("x"), name.dropFirst().allSatisfy(NumberLiteral.isDigit) {
            let start = member.gap(before: index, "").range.lowerBound
            if name.count > 1 { return [LineEdit(range: start..<range.upperBound, text: "*" + name.dropFirst())] }
            if case .number = member.tokens[index + 1].kind {
                return [LineEdit(range: start..<member.gap(before: index + 1, "").range.upperBound, text: "*")]
            }
        }
        // Words of a name written with spaces: vitesse moyenne for vitesse_moyenne.
        for start in stride(from: index, through: max(0, index - 4), by: -1) where member.name(at: start) != nil {
            var joined = member.name(at: start) ?? "", end = start + 1
            while let word = member.name(at: end), end < start + 6 {
                joined += "_" + word
                end += 1
                if end > index, names.variables.contains(joined) { return [LineEdit(range: member.characters(start..<end), text: joined)] }
            }
        }
        if let similar = similarName(name) { return [LineEdit(range: range, text: similar)] }
        let digits = String(name.reversed().prefix(while: NumberLiteral.isDigit).reversed())
        let stem = String(name.dropLast(digits.count))
        if !digits.isEmpty, UnitCatalog.lookup(stem) != nil {
            // 1m80, then m2 for m².
            if followsNumber(), let whole = member.tokens[index - 1].literal, Self.decimalPlaces[stem] == digits.count {
                return [LineEdit(range: member.characters(index - 1..<index + 1),
                                 text: whole.normalized + EvalLanguage.decimalSeparator + digits + " " + stem)]
            }
            if let power = ["2": "²", "3": "³", "4": "⁴"][digits] { return [LineEdit(range: range, text: stem + power)] }
        }
        // sinθ, ln2
        for function in ["sin", "cos", "tan", "ln", "log", "sqrt", "exp"] where name.hasPrefix(function) {
            let argument = String(name.dropFirst(function.count))
            if argument.allSatisfy(NumberLiteral.isDigit) || resolver.isDeclared(argument) || ConstantCatalog.lookup(argument) != nil {
                return [LineEdit(range: range, text: "\(function)(\(argument))")]
            }
        }
        return unitSuggestion(for: name).map { [LineEdit(range: range, text: (followsNumber() && !member.isSpaced(index) ? " " : "") + $0)] } ?? []
    }

    /// `E en kJ`
    private func conversionWord(_ name: String, at index: Int, in member: ParsedMember, _ line: ParsedLine) -> LineCorrection? {
        guard ["en", "in", "to", "vers", "a"].contains(name), index > 0, index + 1 < member.tokens.count - 1, line.syntax.arrowRange == nil else { return nil }
        let range = member.gap(before: index, "").range.lowerBound..<member.gap(before: index + 1, "").range.upperBound
        return correction(line, [LineEdit(range: range, text: " → ")], showing: body(of: line))
    }

    /// A declared name that differs by its case, its accents, its underscores, its subscripts or one letter.
    private func similarName(_ name: String) -> String? {
        let folded = Self.folded(name)
        if name.count > 1, let same = foldedVariables.first(where: { $0.folded == folded }) { return same.name }
        guard name.count >= 4 else { return nil }
        let letters = Array(folded)
        return foldedVariables.first { $0.name.count >= 4 && Self.differsByOneLetter(letters, Array($0.folded)) }?.name
    }

    private static let everydaySymbols = [
        "sec": "s", "secs": "s", "mn": "min", "mins": "min", "hrs": "h", "kgs": "kg", "kmh": "km/h", "kph": "km/h", "°K": "K",
        "cc": "cm³"
    ]

    /// The symbol that a misspelled unit stands for: `Kg`, `kw`, `secondes`, `kmh`.
    private func unitSuggestion(for word: String) -> String? {
        if let symbol = Self.everydaySymbols[word] ?? Self.everydaySymbols[word.lowercased()] { return symbol }
        if word.count > 1, let symbol = unitsByLowercasedSymbol[word.lowercased()] { return symbol }
        guard word.count > 2 else { return nil }
        return unitsByFoldedName[Self.folded(word)]
    }

    static func folded(_ name: String) -> String {
        // The compatibility mapping writes v₀ as v0.
        name.replacingOccurrences(of: "_", with: "").precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// One letter added, removed or replaced, or two neighbours swapped.
    static func differsByOneLetter(_ a: [Character], _ b: [Character]) -> Bool {
        let (short, long) = a.count <= b.count ? (a, b) : (b, a)
        guard long.count - short.count <= 1 else { return false }
        let prefix = zip(short, long).prefix { $0 == $1 }.count
        if long.count > short.count { return Array(short[prefix...]) == Array(long[(prefix + 1)...]) }
        guard prefix < short.count else { return true }
        if Array(short[(prefix + 1)...]) == Array(long[(prefix + 1)...]) { return true }
        return prefix + 1 < short.count && short[prefix] == long[prefix + 1] && short[prefix + 1] == long[prefix]
            && Array(short[(prefix + 2)...]) == Array(long[(prefix + 2)...])
    }

    /// `E → kj`
    private func respelledTarget(_ line: ParsedLine) -> LineCorrection? {
        guard let target = line.target else { return nil }
        var edits: [LineEdit] = []
        for index in target.tokens.indices {
            guard let name = target.name(at: index), UnitCatalog.lookup(name) == nil, ConstantCatalog.lookup(name) == nil else { continue }
            guard let unit = unitSuggestion(for: name) else { return nil }
            edits.append(LineEdit(range: target.characters(index..<index + 1), text: unit))
        }
        return correction(line, edits, showing: body(of: line).lowerBound..<target.characters.upperBound)
    }
}
