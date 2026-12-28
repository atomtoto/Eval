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
            // 20 °c names no unit.
            if ExpressionParser.isUnitSign(name) { return UnitCatalog.lookup(name) == nil }
            return name != "√" && !parser.unitTokens.contains(index) && !isCall(at: index)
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
        for suffix in parser.suffixes where (!suffix.isCompact || suffix.units.count == 1) && startsFactor(suffix.units.upperBound) {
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
              !sheetNames.isVariable(name) else { return false }
        if case .number = next { return true }
        if case .identifier = next { return isSpaced(index + 1) }
        return next == .power || next == .bar
    }

    // MARK: Operands

    func startsFactor(_ index: Int) -> Bool {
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

    /// Whether a `/` comes before a token.
    func divides(_ index: Int) -> Bool { index > 1 && tokens[index - 1].kind == .divide }

    /// The first token of the operand that ends before `index`: a number, a name or a group in parentheses.
    func operandStart(before index: Int) -> Int {
        var depth = 0
        for position in (0..<index).reversed() {
            if tokens[position].kind == .rightParenthesis { depth += 1 }
            if tokens[position].kind == .leftParenthesis { depth -= 1 }
            if depth == 0 { return position }
        }
        return 0
    }

    /// A number after a `/` with a factor attached, 2 in `h/2pi` or in `(a + b)/2c`: nothing else divides.
    struct Divisor {
        /// `mean` is a sum over 2, as in the area (a + b)/2 * h.
        enum Dividend { case one, number, mean, quantity }
        /// The token of the number, and the first one of the dividend.
        let number: Int, start: Int
        let dividend: Dividend
        /// The tokens after `2pi`, then after each factor that follows, as in `2pi * d`.
        let ends: [Int]
    }

    var divisors: [Divisor] {
        tokens.indices.compactMap { index in
            guard case .number = tokens[index].kind, divides(index), startsFactor(index + 1), !parser.unitTokens.contains(index + 1),
                  !isSpaced(index + 1) || ["π", "pi"].contains(name(at: index + 1)) else { return nil }
            var end = operandEnd(from: index + 1)
            while startsFactor(end), !isSpaced(end) { end = operandEnd(from: end) }
            var ends = [end]
            while tokens[end].kind == .multiply || startsFactor(end), ends.count < 8 {
                end = operandEnd(from: tokens[end].kind == .multiply ? end + 1 : end)
                ends.append(end)
            }
            let start = productStart(before: index - 1)
            let isSum = tokens[start].kind == .leftParenthesis && closing(start) == index - 2 && tokens[start + 1].kind != .minus
            let terms = isSum ? signs(in: start + 1..<index - 2).map { tokens[$0].kind } : []
            let dividend: Divisor.Dividend
            if tokens[start..<index - 1].contains(where: { token in
                guard case .identifier(let name) = token.kind else { return false }
                return ExpressionParser.function(named: name) == nil
            }) {
                dividend = tokens[index].literal?.value == 2 && !terms.isEmpty && terms.allSatisfy { $0 == .plus } ? .mean : .quantity
            } else {
                dividend = start == index - 2 && tokens[start].literal?.value == 1 ? .one : .number
            }
            return Divisor(number: index, start: start, dividend: dividend, ends: ends)
        }
    }

    /// The parentheses that put all the tokens up to `end` under the bar.
    func parentheses(from number: Int, to end: Int) -> [LineEdit] {
        let range = characters(number..<end)
        return [LineEdit(range: range.lowerBound..<range.lowerBound, text: "("), LineEdit(range: range.upperBound..<range.upperBound, text: ")")]
    }

    /// The first token of the product that ends before `index`.
    private func productStart(before index: Int) -> Int {
        var depth = 0
        for position in (0..<index).reversed() {
            switch tokens[position].kind {
            case .rightParenthesis: depth += 1
            case .leftParenthesis:
                if depth == 0 { return position + 1 }
                depth -= 1
            case .plus, .minus:
                // Not the sign of 10^-3.
                let isSign = position > 0 && [.power, .multiply, .divide].contains(tokens[position - 1].kind)
                if depth == 0, !isSign { return position + 1 }
            case .semicolon where depth == 0: return position + 1
            default: break
            }
        }
        return 0
    }

    /// The parenthesis that closes the one at `index`, or the last token.
    func closing(_ index: Int) -> Int {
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

    /// Whether the member only adds numbers followed by a unit, as `1h + 30min` does.
    var isSumOfUnits: Bool {
        tokens.indices.dropLast().allSatisfy { index in
            switch tokens[index].kind {
            case .plus, .minus: return true
            case .number: return name(at: index + 1) != nil
            case .identifier: return followsNumber(index)
            default: return false
            }
        }
    }

    /// Whether numbers and their units make the whole member, as in `500g/2`.
    var hasOnlyQuantities: Bool { nameIndices.allSatisfy(followsNumber) }

    func followsNumber(_ index: Int) -> Bool {
        guard index > 0, case .number = tokens[index - 1].kind else { return false }
        return true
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
        guard let advice = firstMistake(line, outcome) else { return nil }
        var written = Set<String>()
        return LineAdvice(advice.text, corrections: advice.corrections.map { completed($0, outcome) }
            .filter { written.insert($0.source).inserted }, citedLines: advice.citedLines)
    }

    /// A correction may leave another mistake, as `5 m en km` for `5 mètres en km`: one tap corrects
    /// them all, when nothing unknown is left in the end.
    private func completed(_ correction: LineCorrection, _ outcome: LineOutcome) -> LineCorrection {
        var source = correction.source
        for _ in 0..<4 {
            guard let line = reading(source), hasUnknownName(line) || (line.target != nil && value(of: line) == nil),
                  let next = firstMistake(line, outcome)?.corrections.first, !Self.isTitle(next) else { break }
            source = next.source
        }
        // 1/2π√(LC) lacks its parentheses too.
        if let line = reading(source), let quantity = value(of: line),
           let grouped = productAfterDivision(line, LineOutcome(status: .success, quantity: quantity))?.corrections, grouped.count == 1 {
            source = grouped[0].source
        }
        guard source != correction.source, let line = reading(source), !hasUnknownName(line) else { return correction }
        return LineCorrection(text: String(Array(line.source)[formula(of: line)]).trimmingCharacters(in: .whitespaces), source: source)
    }

    private static func isTitle(_ correction: LineCorrection) -> Bool { correction.source.first { !$0.isWhitespace } == "#" }

    /// Whether a name of the line, or of its unit after the arrow, has no meaning.
    private func hasUnknownName(_ line: ParsedLine) -> Bool {
        line.members.contains { !unknownNames(of: $0, in: line).isEmpty }
            || line.target?.names.contains { UnitCatalog.lookup($0) == nil && ConstantCatalog.lookup($0) == nil } == true
    }

    private func firstMistake(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        if let advice = productReadAsName(line) { return advice }
        let title = titleWithoutMark(line, unknownWords: 2)
        // 20 pour cent de 50 is no title, unlike 3 années lumière de distance.
        if let correction = unitsInTwoWords(line), title == nil || reading(completed(correction, outcome).source).map(hasUnknownName) == false {
            return LineAdvice(corrections: [correction])
        }
        if let correction = separatedUnknownNames(line) ?? equationInsteadOfDuplicate(line) ?? joinedName(line)
            ?? declarationInsteadOfComparison(line) ?? withoutListMark(line) ?? unitNamedLikeLine(line)
            ?? numberOfUnits(line) ?? repairedSyntax(line) ?? exponential(line) {
            return LineAdvice(corrections: [correction])
        }
        if let title { return title }
        if let correction = replacedSigns(line) { return LineAdvice(corrections: [correction]) }
        let corrections = respelledNames(line, outcome) + [respelledTarget(line), temperatureLetters(line)]
        // 2 kilogrammes de farine is a title rather than 2 kg de farine.
        if corrections.allSatisfy({ $0.flatMap { reading($0.source) }.map(hasUnknownName) != false }),
           let title = titleWithoutMark(line, unknownWords: 1) { return title }
        return LineAdvice(corrections: corrections)
    }

    private func characters(_ range: Range<String.Index>, in line: ParsedLine) -> Range<Int> {
        let source = line.source
        let start = source.distance(from: source.startIndex, to: range.lowerBound)
        return start..<start + source.distance(from: range.lowerBound, to: range.upperBound)
    }

    private func body(of line: ParsedLine) -> Range<Int> { characters(line.syntax.bodyRange, in: line) }

    /// The line without its comment and its final `=`.
    private func formula(of line: ParsedLine) -> Range<Int> {
        let content = characters(line.syntax.contentRange, in: line), request = line.syntax.resultRequestRange.map { characters($0, in: line) }
        guard let request, request.upperBound > (line.target?.characters.upperBound ?? 0) else { return content }
        return content.lowerBound..<request.lowerBound
    }

    /// `E = 0,5 * m * v²` beside `E = 1000 J` states an equation, unless both cannot be equal.
    private func equationInsteadOfDuplicate(_ line: ParsedLine) -> LineCorrection? {
        guard let name = line.name, line.issue == nil, line.unknown == nil, resolver.declarations(of: name).count == 2,
              let other = resolver.declarations(of: name).first(where: { $0.id != line.id }), other.issue == nil,
              line.literalUnit == nil, line.left?.isNumericExpression == false, let separator = line.syntax.separatorRange else { return nil }
        if let left = value(of: line), let right = value(of: other), !left.dimension.isEquivalent(to: right.dimension) { return nil }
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
        // Question 1 a) is a title.
        guard titleWithoutMark(line, unknownWords: 1) == nil else { return nil }
        return correction(line, edits, showing: member.characters)
    }

    /// `e^(-t / tau)`, where e is the elementary charge. `e²` stays the square of the charge
    /// beside other names, as in `e²/(4π * epsilon_0)`.
    func exponential(_ line: ParsedLine) -> LineCorrection? {
        guard !resolver.isDeclared("e") else { return nil }
        for member in line.members {
            for index in member.nameIndices where member.name(at: index) == "e" {
                // ln(e)
                if index > 1, member.tokens[index - 1].kind == .leftParenthesis, member.tokens[index + 1].kind == .rightParenthesis,
                   let function = member.name(at: index - 2), ["ln", "log", "log10"].contains(function), member.isCall(at: index - 2) {
                    return correction(line, [LineEdit(range: member.characters(index..<index + 1), text: "exp(1)")], showing: member.characters)
                }
                guard member.tokens[index + 1].kind == .power else { continue }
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

    /// What the names without a meaning were probably meant to be, all at once: 5 mètres/seconde.
    private func respelledNames(_ line: ParsedLine, _ outcome: LineOutcome) -> [LineCorrection?] {
        for member in line.members {
            let unknown = unknownNames(of: member, in: line)
            guard let index = unknown.first, let name = member.name(at: index) else { continue }
            if let correction = inOtherCase(name, in: line, outcome) { return [correction] }
            let others = unknown.dropFirst().compactMap { edits(for: $0, in: member, line).first }
            let corrections = edits(for: index, in: member, line).compactMap { edit in
                correction(line, Self.disjoint([edit] + others), showing: member.characters)
            }
            // 10 kn → km/h are knots, not kilonewtons.
            let working = corrections.count > 1 ? corrections.filter { reading($0.source).flatMap(value(of:)) != nil } : []
            return working.isEmpty ? corrections : working
        }
        return []
    }

    private func unknownNames(of member: ParsedMember, in line: ParsedLine) -> [Int] {
        member.nameIndices.filter { index in member.name(at: index).map { !isKnown($0, in: line) } ?? false }
    }

    /// The replacements that do not touch those before them.
    private static func disjoint(_ edits: [LineEdit]) -> [LineEdit] {
        edits.reduce(into: []) { kept, edit in
            if !kept.contains(where: { $0.range.overlaps(edit.range) || $0.range == edit.range }) { kept.append(edit) }
        }
    }

    private func isKnown(_ name: String, in line: ParsedLine) -> Bool {
        if line.function?.parameters.contains(name) == true || !resolver.declarations(of: name).isEmpty
            || ConstantCatalog.lookup(name) != nil || UnitCatalog.lookup(name) != nil { return true }
        // A name asked for is known when an equation contains it.
        return resolver.isDeclared(name) && resolver.solutionExists(for: name)
    }

    private func edits(for index: Int, in member: ParsedMember, _ line: ParsedLine) -> [LineEdit] {
        guard let name = member.name(at: index) else { return [] }
        let range = member.characters(index..<index + 1), followsNumber = member.followsNumber(index)
        // 5 x 10^3 and 5x10^3
        if followsNumber, name.lowercased().hasPrefix("x"), name.dropFirst().allSatisfy(NumberLiteral.isDigit) {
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
        if let word = wordOfUnit(name, at: index, in: member, line) { return [word] }
        if let product = separated(at: index, in: member, line) { return [product] }
        if let call = everydayFunction(name, at: index, in: member) { return [call] }
        // 20 % of 50
        if ["de", "du", "des", "del", "of"].contains(name), member.name(at: index - 1) == "%", member.startsFactor(index + 1) {
            return [LineEdit(range: member.gap(before: index, "").range.lowerBound..<member.gap(before: index + 1, "").range.upperBound, text: " * ")]
        }
        let digits = String(name.reversed().prefix(while: NumberLiteral.isDigit).reversed())
        let stem = String(name.dropLast(digits.count))
        if !digits.isEmpty, UnitCatalog.lookup(stem) != nil {
            // 1m80, then m2 for m².
            if followsNumber, let whole = member.tokens[index - 1].literal, Self.decimalPlaces[stem] == digits.count {
                return [LineEdit(range: member.characters(index - 1..<index + 1),
                                 text: whole.normalized + EvalLanguage.decimalSeparator + digits + " " + stem)]
            }
            if let power = ["2": "²", "3": "³", "4": "⁴"][digits] { return [LineEdit(range: range, text: stem + power)] }
        }
        // sinθ, ln2
        for function in member.tokens[index + 1].kind == .leftParenthesis ? [] : ["sin", "cos", "tan", "ln", "log", "sqrt", "exp"] where name.hasPrefix(function) {
            let argument = String(name.dropFirst(function.count))
            if argument.allSatisfy(NumberLiteral.isDigit) || resolver.isDeclared(argument) || ConstantCatalog.lookup(argument) != nil {
                return [LineEdit(range: range, text: "\(function)(\(argument))")]
            }
        }
        let units = [unitSuggestion(for: name), unitWord(at: index, in: member), name == "j" ? "J" : nil].compactMap { $0 }
        return units.map { LineEdit(range: range, text: (followsNumber && !member.isSpaced(index) ? " " : "") + $0) }
    }

    /// `4,2 années-lumière`, `10 kilowatts heures`, `760 mm Hg`, `50 kilomètres-heure` or `5 N-m`.
    private func unitsInTwoWords(_ line: ParsedLine) -> LineCorrection? {
        for member in line.members {
            let edits = member.tokens.indices.compactMap { unitInTwoWords(at: $0, in: member, line) }
            if let correction = correction(line, edits, showing: member.characters) { return correction }
        }
        return nil
    }

    private func unitInTwoWords(at index: Int, in member: ParsedMember, _ line: ParsedLine) -> LineEdit? {
        guard member.followsNumber(index), let first = member.name(at: index) else { return nil }
        let isHyphenated = member.tokens[index + 1].kind == .minus && !member.isSpaced(index + 1) && !member.isSpaced(index + 2)
        let next = isHyphenated ? index + 2 : index + 1
        guard let second = member.name(at: next), !isOwn(first, in: line), !isOwn(second, in: line), !Self.linkingWords.contains(second) else { return nil }
        // 5 M g is rather a product of names than 5 Mg.
        guard isHyphenated || (member.isSpaced(next) && min(first.count, second.count) > 1
                               && (!isKnown(first, in: line) || !isKnown(second, in: line))) else { return nil }
        func edit(_ text: String) -> LineEdit {
            LineEdit(range: member.gap(before: index, "").range.upperBound..<member.characters(next..<next + 1).upperBound,
                     text: (member.isSpaced(index) ? "" : " ") + text)
        }
        let units = [index, next].compactMap { unit(at: $0, in: member) }
        // The first word may take its plural too: kilowatts-heures.
        let joined = [first + second, (first.last == "s" ? String(first.dropLast()) : first) + second].lazy.compactMap { self.unitSuggestion(for: $0) }.first
        if let joined, let dimension = UnitCatalog.lookup(joined)?.quantity.dimension,
           units.count < 2 || dimension.isEquivalent(to: units[0].quantity.dimension + units[1].quantity.dimension) { return edit(joined) }
        guard isHyphenated || units.count == 2, let base = units.first?.symbol else { return nil }
        if let power = Self.powerWords[second] { return edit(base + power) }
        guard units.count == 2 else { return nil }
        // Kilomètres-heure and tours-minute are speeds.
        let isSpeed = units[1].quantity.dimension.isEquivalent(to: .time) && (units[0].quantity.dimension.isEquivalent(to: .length) || units[0].id == "tr")
        guard isSpeed || isHyphenated else { return nil }
        // A foot-pound is an energy.
        return edit(base + (isSpeed ? "/" : "*") + (units[0].id == "ft" && units[1].id == "lb" ? "lbf" : units[1].symbol))
    }

    private static let divisionWords = ["par", "per", "por"]
    /// The words between two quantities that make a ratio, as in 6 L aux 100 km.
    private static let ratioWords = divisionWords + ["pour", "aux", "for", "para"]
    private static let conversionWords = ["en", "in", "to", "vers", "a", "à", "into", "as"]
    /// The words between two units.
    private static let linkingWords = Set(divisionWords + conversionWords)
    private static let powerWords = [
        "carré": "²", "carrés": "²", "squared": "²", "cuadrado": "²", "cuadrados": "²",
        "cube": "³", "cubes": "³", "cubed": "³", "cúbico": "³", "cúbicos": "³"
    ]

    /// `5 mètres par seconde`, `12 mètres carrés`, `2 min et 30 s`, `100 kilo ohms` or `E en kJ`.
    private func wordOfUnit(_ name: String, at index: Int, in member: ParsedMember, _ line: ParsedLine) -> LineEdit? {
        guard index > 0 else { return nil }
        let start = member.gap(before: index, "").range.lowerBound
        if let power = Self.powerWords[name], member.name(at: index - 1) != nil || member.followsNumber(index) {
            return LineEdit(range: start..<member.characters(index..<index + 1).upperBound, text: power)
        }
        // 2 minutes et 30 secondes: units that do not get smaller, as in 10 N et 5 N, would be multiplied.
        if ["et", "and", "y"].contains(name), member.followsNumber(index - 1), member.followsNumber(index + 2),
           let first = unit(at: index - 1, in: member)?.quantity, let last = unit(at: index + 2, in: member)?.quantity,
           !first.dimension.isDimensionless, first.dimension.isEquivalent(to: last.dimension), last.value < first.value,
           ![.power, .multiply, .divide].contains(member.tokens[index + 3].kind) {
            return LineEdit(range: start..<member.gap(before: index + 1, "").range.upperBound, text: " ")
        }
        // 100 m en 12 s is a speed, and 6 L par 100 km a ratio.
        if case .number = member.tokens[index + 1].kind, let first = unit(at: index - 1, in: member)?.quantity.dimension,
           let last = unit(at: index + 2, in: member)?.quantity.dimension,
           member.tokens[max(index - 2, 0)].kind == .divide || (!first.isEquivalent(to: last) && (first - last).isUsual),
           Self.ratioWords.contains(name) || (["en", "in"].contains(name) && last.isEquivalent(to: .time)) {
            return LineEdit(range: start..<member.gap(before: index + 1, "").range.upperBound, text: "/")
        }
        guard let next = member.name(at: index + 1) else { return nil }
        if member.isSpaced(index + 1), name.count > 3, let unit = unitSuggestion(for: name + next) {
            return LineEdit(range: member.characters(index..<index + 2), text: unit)
        }
        guard UnitCatalog.lookup(next) != nil || unitSuggestion(for: next) != nil else { return nil }
        let isConversion = Self.conversionWords.contains(name) && line.syntax.arrowRange == nil && member.tokens[..<index].allSatisfy { $0.kind != .leftParenthesis }
        guard isConversion || Self.divisionWords.contains(name) else { return nil }
        return LineEdit(range: start..<member.gap(before: index + 1, "").range.upperBound, text: isConversion ? " → " : "/")
    }

    /// The unit at `index`, by its name or by the one that corrects it.
    private func unit(at index: Int, in member: ParsedMember) -> UnitDefinition? {
        member.name(at: index).flatMap { UnitCatalog.lookup($0) ?? unitSuggestion(for: $0).flatMap(UnitCatalog.lookup) }
    }

    /// The unit of `2 t`, `5 j` or `3 in`: symbols that are left to variables, but that only a unit explains
    /// after a number. Such a unit is a word, which takes a plural.
    private func unitWord(at index: Int, in member: ParsedMember) -> String? {
        guard member.followsNumber(index), !member.startsFactor(index + 1) || member.name(at: index + 1).map(Self.linkingWords.contains) == true else { return nil }
        let inch = UnitCatalog.localizedSymbol("pouce")
        guard let symbol = member.name(at: index), symbol != "psi" else { return "lbf/\(inch)²" }
        guard let id = ["t": "tonne", "d": "jour", "j": "jour", "in": "pouce", "kn": "nœud", "kt": "nœud"][symbol] else { return nil }
        let word = UnitCatalog.localizedSymbol(id)
        guard member.endsProduct(at: index + 1), let count = member.tokens[index - 1].literal?.value, MathSpeech.isPlural(count) else { return word }
        return [word + "s", word + "es"].first { UnitCatalog.lookup($0)?.id == id } ?? word
    }

    /// Functions under another name: `sen(30°)` in Spain, `tg` and `ch` at school, `Sin` after a capital.
    private static let everydayFunctions = [
        "sen": "sin", "tg": "tan", "arcsen": "asin", "arctg": "atan", "sh": "sinh", "ch": "cosh", "th": "tanh", "lg": "log",
        "racine": "sqrt", "raiz": "sqrt", "raíz": "sqrt", "sqr": "sqrt"
    ]

    /// `log2(8)` as `log(8; 2)`, or `sen(30°)` as `sin(30°)`.
    private func everydayFunction(_ name: String, at index: Int, in member: ParsedMember) -> LineEdit? {
        guard member.tokens[index + 1].kind == .leftParenthesis else { return nil }
        let lowercased = name.lowercased()
        if let function = Self.everydayFunctions[lowercased] ?? (ExpressionParser.function(named: lowercased) != nil ? lowercased : nil) {
            return LineEdit(range: member.characters(index..<index + 1), text: function)
        }
        // log2, log_2 or log₂
        let base = lowercased.dropFirst(3).drop { $0 == "_" }.compactMap(\.wholeNumberValue)
        guard lowercased.hasPrefix("log"), !base.isEmpty, base.count >= lowercased.count - 4 else { return nil }
        let end = member.closing(index + 1)
        guard index + 2 < end else { return nil }
        return LineEdit(range: member.characters(index..<end + 1),
                        text: "log(\(member.text(index + 2..<end)); \(base.map(String.init).joined()))")
    }

    /// A declared name that differs by its case, its accents, its underscores, its subscripts or one letter.
    private func similarName(_ name: String) -> String? {
        let folded = Self.folded(name)
        if name.count > 1, let same = foldedVariables.first(where: { $0.folded == folded }) { return same.name }
        guard name.count >= 4 else { return nil }
        let letters = Array(folded)
        return foldedVariables.first { $0.name.count >= 4 && Self.differsByOneLetter(letters, Array($0.folded)) }?.name
    }

    /// Everyday abbreviations and words, without accents.
    private static let everydaySymbols = [
        "kilo": "kg", "kilos": "kg", "kgs": "kg", "gr": "g", "grs": "g", "lbs": "lb", "sec": "s", "secs": "s", "seg": "s", "segs": "s",
        "mn": "min", "mins": "min", "hrs": "h", "mile": "mi", "miles": "mi", "micron": "µm", "microns": "µm", "kmh": "km/h", "kph": "km/h",
        "cc": "cm³", "amp": "A", "amps": "A", "pourcent": "%", "percent": "%",
        "atmosphere": "atm", "atmospheres": "atm", "atmosfera": "atm", "atmosferas": "atm"
    ]

    /// The symbol that a misspelled unit stands for: `Kg`, `kw`, `secondes`, `kmh`.
    private func unitSuggestion(for word: String) -> String? {
        if let known = suggestedUnits[word] { return known }
        let suggestion = unit(named: word)
        suggestedUnits[word] = .some(suggestion)
        return suggestion
    }

    private func unit(named word: String) -> String? {
        let name = Self.folded(word)
        if let symbol = Self.everydaySymbols[name] { return symbol }
        // An « année-lumière »; the word means "to the" in Spanish.
        if name == "al", EvalLanguage.current == .french { return "ly" }
        if word.count > 1, let symbol = unitsByLowercasedSymbol[word.lowercased()] { return symbol }
        guard word.count > 2 else { return nil }
        // metres and litres, beside meters and liters.
        if let symbol = unitsByFoldedName[name] ?? unitsByFoldedName[name.replacingOccurrences(of: "tre", with: "ter")] { return symbol }
        // centilitres, or kilohms, whose prefix loses its last letter.
        for prefix in prefixesByFoldedName where name.hasPrefix(prefix.name.dropLast()) {
            for start in [prefix.name.count, prefix.name.count - 1] {
                guard let base = unitsByFoldedName[String(name.dropFirst(start))], UnitCatalog.lookup(prefix.symbol + base) != nil,
                      start < prefix.name.count ? base == "Ω" : name.hasPrefix(prefix.name) else { continue }
                return prefix.symbol + base
            }
        }
        return nil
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

    /// `25 C → F`: coulombs that cannot be farads are degrees.
    private func temperatureLetters(_ line: ParsedLine) -> LineCorrection? {
        guard let target = line.target, let member = line.members.last, target.tokens.count == 2,
              let (index, unit) = member.tokens.indices.dropLast().last.flatMap({ index in member.name(at: index).map { (index, $0) } }),
              member.followsNumber(index), let shown = target.name(at: 0), shown != unit,
              [unit, shown].allSatisfy(["C", "F", "K", "°C", "°F"].contains) else { return nil }
        let edits = [(unit, member.characters(index..<index + 1)), (shown, target.characters)].filter { ["C", "F"].contains($0.0) }
            .map { LineEdit(range: $0.1, text: "°" + $0.0) }
        guard let correction = correction(line, edits, showing: body(of: line).lowerBound..<target.characters.upperBound),
              reading(correction.source).flatMap(value(of:)) != nil else { return nil }
        return correction
    }
}

// MARK: - Products without signs

extension LineAdvisor {
    /// The names that a word is made of, where the sheet gives a meaning to one of them at least:
    /// m, g and h for `mgh`. The longest come first, and a function may end a call, as in `Acos(ω * t)`.
    private func factors(of word: String, in line: ParsedLine, isCalled: Bool = false) -> [String]? {
        let letters = Array(word)
        guard (2...12).contains(letters.count) else { return nil }
        func split(from start: Int, after found: [String]) -> [String]? {
            guard start < letters.count else { return found }
            guard found.count < 4 else { return nil }
            for end in (start + 1...letters.count).reversed() where end - start < letters.count {
                let piece = String(letters[start..<end])
                guard !found.contains(piece), isOwn(piece, in: line) || isCatalogued(piece)
                        || (isCalled && end == letters.count && ExpressionParser.function(named: piece) != nil) else { continue }
                if let factors = split(from: end, after: found + [piece]) { return factors }
            }
            return nil
        }
        return split(from: 0, after: []).flatMap { factors in factors.contains { isOwn($0, in: line) } ? factors : nil }
    }

    /// E = mc² or kT, before the sheet says what m or T are.
    private func factorsOfKnownFormula(_ word: String, in line: ParsedLine) -> [String]? {
        let letters = word.map(String.init)
        // ch is a horsepower, or a hyperbolic cosine.
        guard (2...3).contains(letters.count), UnitCatalog.lookup(word) == nil, Self.everydaySymbols[word] == nil, word != "ch",
              Set(letters).count == letters.count,
              letters.contains(where: { ["c", "g", "h", "k", "G", "R"].contains($0) }),
              letters.allSatisfy({ isOwn($0, in: line) || isCatalogued($0) || UnitCatalog.lookup($0) != nil }) else { return nil }
        return letters
    }

    /// Writes the signs of a product read as one name: ` * m * v` for mv in `1/2 mv²`, and `(m * g)` for mg
    /// in `E/mg`, where the product is one operand.
    private func separated(at index: Int, in member: ParsedMember, _ line: ParsedLine) -> LineEdit? {
        let tokens = member.tokens, isCalled = tokens[index + 1].kind == .leftParenthesis
        guard let name = member.name(at: index), wordOfUnit(name, at: index, in: member, line) == nil,
              let factors = factors(of: name, in: line, isCalled: isCalled) ?? factorsOfKnownFormula(name, in: line) else { return nil }
        // In 1/2 mv², m and v are declared; in 5 Kg, g is only a constant. 2gr is the product of g and r.
        if member.followsNumber(index), UnitCatalog.lookup(name) == nil, unitSuggestion(for: name) != nil,
           name != "gr" || member.isSpaced(index), !factors.allSatisfy({ isOwn($0, in: line) }) { return nil }
        let endsWithCall = isCalled && !isOwn(factors[factors.count - 1], in: line)
            && ExpressionParser.function(named: factors[factors.count - 1]) != nil
        var range = member.characters(index..<index + 1), text = factors.joined(separator: " * "), next = index + 1
        if index > 1, member.name(at: index - 2) == "√", member.followsNumber(index), !member.isSpaced(index) {
            // √2gh: the root covers it all.
            next = member.operandEnd(from: index)
            text = "(" + member.text(index - 1..<index) + " * " + text + member.text(index + 1..<next) + ")"
            range = member.characters(index - 1..<next)
        } else if isOneOperand(at: index, in: member) {
            next = endsWithCall ? member.closing(index + 1) + 1 : member.operandEnd(from: index)
            text = "(" + text + member.text(index + 1..<next) + ")"
            range = member.characters(index..<next)
        } else if index > 0, ![.plus, .minus, .multiply, .leftParenthesis, .semicolon, .bar].contains(tokens[index - 1].kind) {
            text = " * " + text
            range = member.gap(before: index, "").range.lowerBound..<range.upperBound
        }
        if !endsWithCall, member.startsFactor(next), member.name(at: next).map(Self.conversionWords.contains) != true {
            text += " * "
            range = range.lowerBound..<member.gap(before: next, "").range.upperBound
        }
        return LineEdit(range: range, text: text)
    }

    /// Whether a name is a whole divisor, exponent, radicand or argument: `E/mg`, `x^ab`, `√gh`, `sin ωt`.
    private func isOneOperand(at index: Int, in member: ParsedMember) -> Bool {
        guard index > 0 else { return false }
        switch member.tokens[index - 1].kind {
        case .divide, .power: return true
        case .plus, .minus: return index > 1 && member.tokens[index - 2].kind == .power
        case .identifier(let name): return name == "√" || member.isCall(at: index - 1)
        default: return false
        }
    }

    /// The line with the signs of all the products that it reads as unknown names.
    func separatedUnknownNames(_ line: ParsedLine) -> LineCorrection? {
        for member in line.members {
            let unknown = unknownNames(of: member, in: line).filter { index in member.name(at: index).flatMap(similarName) == nil }
            let edits = unknown.compactMap { separated(at: $0, in: member, line) }
            guard let plain = correction(line, edits, showing: member.characters) else { continue }
            // Q/4πr² divides by all of 4πr², whereas 1/2mv² is half of mv² and 4/3πr³ a volume.
            let parentheses = member.divisors.filter { divisor in
                guard unknown.contains(divisor.number + 1), let name = member.name(at: divisor.number + 1) else { return false }
                return divisor.dividend == .quantity || divisor.dividend == .one && ["π", "pi"].contains(where: name.hasPrefix)
            }.flatMap { member.parentheses(from: $0.number, to: $0.ends[0]) }
            guard !parentheses.isEmpty, let grouped = correction(line, edits + parentheses, showing: member.characters) else { return plain }
            func isUsual(_ correction: LineCorrection) -> Bool { reading(correction.source).flatMap(value(of:))?.dimension.isUsual == true }
            return isUsual(plain) && !isUsual(grouped) ? plain : grouped
        }
        return nil
    }

    /// `P = mg`: with no number before it, mg is rather the product of m and g than a milligram.
    func productReadAsUnit(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        let isUsual = !outcome.isFailure && outcome.quantity?.dimension.isUsual != false
        for member in line.members {
            let afterNumbers = member.parser.suffixes.filter { $0.units.count == 1 }.map(\.units.lowerBound)
            for index in member.nameIndices + afterNumbers {
                guard let name = member.name(at: index), UnitCatalog.lookup(name) != nil, !isOwn(name, in: line), !isCatalogued(name),
                      factors(of: name, in: line) != nil, let edit = separated(at: index, in: member, line) else { continue }
                if member.followsNumber(index) {
                    // 5 mg is a mass, but 3/2 kT is no magnetic field, and 2Gm/r counts no gigametres.
                    guard !UnitCatalog.isEveryday(name) || (!isUsual && member.isSpaced(index)) || member.divides(index - 1) else { continue }
                } else if index > 0 {
                    switch member.tokens[index - 1].kind {
                    // E/kWh is a number of kWh, and x kg a mass.
                    case .divide where isUsual, .identifier, .rightParenthesis: continue
                    case .multiply where isUsual && name.count > 2: continue
                    default: break
                    }
                }
                guard let correction = correction(line, [edit], showing: member.characters) else { continue }
                if line.function == nil, !resolver.dependsOnUnknown(line) {
                    guard let value = reading(correction.source).flatMap(value(of:)), value.dimension.isUsual else { continue }
                }
                return LineAdvice(readAsUnits([name], [], in: line), corrections: [correction])
            }
        }
        return nil
    }

    /// `PV = nRT` in a sheet that declares P and V: an equation rather than a variable named PV.
    func productReadAsName(_ line: ParsedLine) -> LineAdvice? {
        guard let name = line.name, line.unknown == nil, !line.syntax.requestsValue, let separator = line.syntax.separatorRange,
              let factors = factors(of: name, in: line), factors.allSatisfy({ isOwn($0, in: line) }),
              let member = line.members.last, !member.names.contains(where: factors.contains),
              !lines.contains(where: { $0.id != line.id && ($0.name == name || $0.members.contains { $0.names.contains(name) }) }) else { return nil }
        let left = characters(line.source.startIndex..<separator.lowerBound, in: line)
        let start = line.source.prefix(while: \.isWhitespace).count
        let edits = [LineEdit(range: start..<left.upperBound, text: factors.joined(separator: " * ") + " ")]
            + unknownNames(of: member, in: line).compactMap { separated(at: $0, in: member, line) }
        guard let correction = correction(line, edits, showing: body(of: line)), let equation = reading(correction.source) else { return nil }
        // ab = 5 cm beside a = 3 cm and b = 4 cm is no product.
        if let right = equation.right, AdjustableVariable.isLiteralWithUnits(right), value(of: equation) == nil { return nil }
        return LineAdvice(localized("\(name) est lu comme un seul nom.", en: "\(name) is read as one name.",
                                    es: "\(name) se lee como un solo nombre."), corrections: [correction])
    }
}

// MARK: - Lines that are no formulas

extension LineAdvisor {
    /// `(E → kWh) * prix`: the number of kWh that was meant is E/(1 kWh).
    private func numberOfUnits(_ line: ParsedLine) -> LineCorrection? {
        guard let unit = line.syntax.unitInParentheses, let arrow = line.syntax.arrowRange, NotebookEngine.unitQuantity(of: unit) != nil,
              !["°C", "°F"].contains(UnitCatalog.lookup(unit)?.id) else { return nil }
        let source = Array(line.source), arrowRange = characters(arrow, in: line)
        var depth = 0
        guard let open = source[..<arrowRange.lowerBound].indices.reversed().first(where: { index in
            depth += source[index] == ")" ? 1 : source[index] == "(" ? -1 : 0
            return depth < 0
        }), let close = source[arrowRange.upperBound...].firstIndex(of: ")") else { return nil }
        let value = String(source[(open + 1)..<arrowRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        let operand = ExpressionParser.isSingleOperand(value) ? value : "(\(value))"
        return correction(line, [LineEdit(range: open..<close + 1, text: "(\(operand)/(1 \(unit)))")], showing: 0..<source.count)
    }

    /// `a) v = 5 m/s`, `1. v = 5 m/s`, `• v = 5 m/s` or `⇒ v = 5 m/s`, copied from an exercise or from notes.
    private func withoutListMark(_ line: ParsedLine) -> LineCorrection? {
        let formula = formula(of: line)
        guard line.source[line.syntax.contentRange].contains("="),
              let mark = line.source.range(of: #"^\s*(\d{1,2}[.)]|[a-zA-Z]\)|[-•*–→])\s+(?=\p{L})"#, options: .regularExpression)
                  .map({ characters($0, in: line) }), mark.upperBound < formula.upperBound,
              let correction = correction(line, [LineEdit(range: mark, text: "")], showing: mark.upperBound..<formula.upperBound) else { return nil }
        // 1. v and - v are products too: the line must have a value without its mark.
        guard line.issue != nil || reading(correction.source).flatMap(value(of:)) != nil else { return nil }
        return correction
    }

    /// `d = 3 d`: the days of a line that is named d.
    private func unitNamedLikeLine(_ line: ParsedLine) -> LineCorrection? {
        guard let name = line.name, let member = line.members.last,
              let index = member.nameIndices.first(where: { member.name(at: $0) == name }), let unit = unitWord(at: index, in: member) else { return nil }
        return correction(line, [LineEdit(range: member.characters(index..<index + 1), text: (member.isSpaced(index) ? "" : " ") + unit)],
                          showing: member.characters)
    }

    /// `12 €`, `6 : 2`, `5 — 3`, `[(a + b) * c]/2`, `∛8`, `masse : 80 kg`, or signs at
    /// the ends of a line: `=3 + 4`, as in a spreadsheet, `m = 80 kg.` and `m = 80;`. As in an exercise,
    /// `2 + 3 = ?` asks for a value and `5 km = ? m` for a conversion.
    private func replacedSigns(_ line: ParsedLine) -> LineCorrection? {
        guard line.issue != nil else { return nil }
        let body = body(of: line), source = Array(line.source)
        var edits: [LineEdit] = []
        if let first = body.first(where: { !source[$0].isWhitespace }), source[first] == "=",
           let start = (first + 1..<body.upperBound).first(where: { !source[$0].isWhitespace }), source[start] != "=",
           let last = body.last(where: { !source[$0].isWhitespace }) {
            edits.append(LineEdit(range: first..<start, text: ""))
            if !line.syntax.requestsValue { edits.append(LineEdit(range: last + 1..<last + 1, text: " =")) }
        } else if let equals = line.syntax.separatorRange.map({ characters($0, in: line) }), line.syntax.separatorCount == 1,
                  let blank = body.suffix(from: equals.upperBound).first(where: { !source[$0].isWhitespace }), "?…".contains(source[blank]) {
            let unit = body.suffix(from: blank).first { !"?….".contains(source[$0]) && !source[$0].isWhitespace }
            edits.append(unit.map { LineEdit(range: equals.lowerBound..<$0, text: "→ ") } ?? LineEdit(range: equals.upperBound..<body.upperBound, text: ""))
        } else if let last = body.last(where: { !source[$0].isWhitespace }), ".,;".contains(source[last]),
                  let end = body.prefix(upTo: last).last(where: { !source[$0].isWhitespace }) {
            edits.append(LineEdit(range: end + 1..<last + 1, text: ""))
        }
        for index in body {
            switch source[index] {
            case "[", "{": edits.append(LineEdit(range: index..<index + 1, text: "("))
            case "]", "}": edits.append(LineEdit(range: index..<index + 1, text: ")"))
            case "—", "―": edits.append(LineEdit(range: index..<index + 1, text: "-"))
            case ":" where index + 1 < body.upperBound && source[index + 1] == "=": edits.append(LineEdit(range: index..<index + 1, text: ""))
            case ":":
                let name = String(source[body.lowerBound..<index]).trimmingCharacters(in: .whitespaces)
                let isDeclaration = line.syntax.separatorRange == nil && ExpressionParser.isIdentifier(name) && !isOwn(name, in: line)
                edits.append(LineEdit(range: index..<index + 1, text: isDeclaration ? "=" : "/"))
            case "∛", "∜":
                let isCube = source[index] == "∛", start = index + 1
                guard start < body.upperBound else { return nil }
                var end = start, depth = 0
                repeat {
                    depth += source[end] == "(" ? 1 : source[end] == ")" ? -1 : 0
                    end += 1
                } while end < body.upperBound && (depth > 0 || (source[start] != "(" && MathSerialization.isOperandCharacter(source[end])))
                var radicand = String(source[start..<end])
                if radicand.hasPrefix("("), radicand.hasSuffix(")") { radicand = String(radicand.dropFirst().dropLast()) }
                edits.append(LineEdit(range: index..<end, text: isCube ? "cbrt(\(radicand))" : "root(\(radicand); 4)"))
            case let sign where sign.isCurrencySymbol:
                // $5, or 5 €
                let before = source[body.lowerBound..<index].last { !$0.isWhitespace }
                var (start, end) = (index, index + 1)
                if before?.isNumber == true {
                    while start > body.lowerBound, source[start - 1].isWhitespace { start -= 1 }
                } else {
                    while end < body.upperBound, source[end].isWhitespace { end += 1 }
                }
                edits.append(LineEdit(range: start..<end, text: ""))
            default: break
            }
        }
        guard let correction = correction(line, Self.disjoint(edits), showing: body), let corrected = reading(correction.source),
              corrected.members.allSatisfy({ unknownNames(of: $0, in: corrected).isEmpty }) else { return nil }
        return correction
    }

    /// `Chute libre` or `Calcul de l’énergie`: words that a # turns into a title.
    private func titleWithoutMark(_ line: ParsedLine, unknownWords: Int) -> LineAdvice? {
        let text = line.source.trimmingCharacters(in: .whitespaces)
        guard line.syntax.separatorRange == nil, !line.syntax.requestsValue, line.syntax.commentRange == nil,
              text.allSatisfy({ $0.isLetter || $0.isNumber || $0.isWhitespace || ExpressionParser.isPrime($0) || ":,.;?!()«»“”\"-–—•".contains($0) }),
              unknownWords > 1 || !text.contains(where: { "-–—(".contains($0) }) else { return nil }
        let words = text.split { !$0.isLetter && !$0.isNumber && !ExpressionParser.isPrime($0) }.map(String.init)
        // 90 kilomètres par heure is no title.
        let isQuantity = words.first?.allSatisfy(\.isNumber) == true
        let unknown = words.filter { word in
            word.count > 3 && word.allSatisfy { $0.isLetter || ExpressionParser.isPrime($0) } && !isKnown(word, in: line)
                && ExpressionParser.function(named: word) == nil && !(isQuantity && unitSuggestion(for: word) != nil)
        }
        guard unknown.count >= unknownWords else { return nil }
        guard let shown = line.source.range(of: text, options: .literal).map({ characters($0, in: line) }),
              let correction = correction(line, [LineEdit(range: shown.lowerBound..<shown.lowerBound, text: "# ")], showing: shown) else { return nil }
        return LineAdvice(localized("Un titre commence par #, et une note par //.", en: "A title starts with #, and a note with //.",
                                    es: "Un título empieza por #, y una nota por //."), corrections: [correction])
    }
}
