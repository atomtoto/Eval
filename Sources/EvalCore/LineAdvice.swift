import Foundation

/// A line rewritten to say what was probably meant, offered as a button.
public struct LineCorrection: Hashable, Sendable, Identifiable {
    /// The part of the line that changes, as the correction writes it: `0,5 * m * v²`.
    public let text: String
    /// The whole line once corrected.
    public let source: String

    public var id: String { source }

    /// The label of its button: « Écrire 0,5 * m * v² ».
    public var title: String { localized("Écrire \(text)", en: "Write \(text)", es: "Escribir \(text)") }

    /// The label read aloud.
    public var spokenTitle: String {
        let spoken = MathSpeech.description(text) ?? text
        return localized("Écrire \(spoken)", en: "Write \(spoken)", es: "Escribir \(spoken)")
    }
}

/// How a line was read when that may not be what was meant. The value of the line does
/// not depend on it.
public struct LineAdvice: Hashable, Sendable {
    /// Nil when the message of the line already says it all.
    public let text: String?
    public let corrections: [LineCorrection]
    /// The other lines that the text names, by `EvaluatedLine.id`.
    let citedLines: [Int]

    init(_ text: String?, corrections: [LineCorrection?] = [], citedLines: [Int] = []) {
        self.text = text
        self.corrections = Array(corrections.compactMap { $0 }.prefix(2))
        self.citedLines = citedLines
    }

    init?(corrections: [LineCorrection?]) {
        guard corrections.contains(where: { $0 != nil }) else { return nil }
        self.init(nil, corrections: corrections)
    }
}

/// A replacement in a line, by characters from its start.
struct LineEdit: Equatable {
    let range: Range<Int>
    let text: String

    /// The replacements in their order, once each. Two products side by side share the sign between
    /// them: it is written once. Nil when two replacements exclude each other.
    static func inOrder(_ edits: [LineEdit], of characters: [Character]) -> [LineEdit]? {
        let sign = " * "
        var result: [LineEdit] = []
        for edit in edits.sorted(by: { ($0.range.lowerBound, $0.range.upperBound) < ($1.range.lowerBound, $1.range.upperBound) })
        where edit != result.last {
            guard let last = result.last, edit.range.lowerBound < last.range.upperBound else { result.append(edit); continue }
            guard edit.range.upperBound >= last.range.upperBound, last.text.hasSuffix(sign), edit.text.hasPrefix(sign),
                  characters[edit.range.lowerBound..<last.range.upperBound].allSatisfy(\.isWhitespace) else { return nil }
            result[result.count - 1] = LineEdit(range: last.range.lowerBound..<edit.range.upperBound,
                                                text: last.text + edit.text.dropFirst(sign.count))
        }
        return result
    }
}

/// Explains the lines whose reading may surprise: a variable read as a unit, degrees read
/// as radians, a percentage added as a number. A line gets one remark at most, and each
/// symbol is explained on the first line that needs it. A correction is offered only once
/// it has been read back, and makes sense where the sheet can tell.
final class LineAdvisor {
    let resolver: Resolver
    let names: SheetNames
    let lines: [ParsedLine]
    private let outcomes: [LineOutcome]
    private var expander: FunctionExpander
    private var explained = Set<String>()
    /// The declared names without case, accents and underscores, to find the misspelled ones.
    private(set) lazy var foldedVariables = names.variables.sorted().map { (name: $0, folded: Self.folded($0)) }
    /// The lines that ask for a name alone, such as `x =`.
    private lazy var requests = Dictionary(
        grouping: lines.indices.filter { lines[$0].requestedName != nil }, by: { lines[$0].requestedName ?? "" })
    private(set) lazy var unitsByLowercasedSymbol = Dictionary(
        UnitCatalog.all.map { ($0.id.lowercased(), $0.symbol) }, uniquingKeysWith: { first, _ in first })
    private(set) lazy var unitsByFoldedName: [String: String] = {
        var result: [String: String] = [:]
        for unit in UnitCatalog.all {
            let name = Self.folded(unit.name)
            // Année-lumière, or año luz: a word as well.
            let spellings = [name, name + "s", Self.folded(unit.plural)].flatMap { [$0, $0.filter(\.isLetter)] }
            for spelling in spellings where result[spelling] == nil { result[spelling] = unit.symbol }
        }
        return result
    }()
    private(set) lazy var prefixesByFoldedName = UnitCatalog.prefixes.map { prefix in
        (name: Self.folded(UnitCatalog.prefixNames[prefix.symbol] ?? prefix.name), symbol: prefix.symbol)
    }
    /// What each unknown word was found to stand for: the same ones come back in every line.
    var suggestedUnits: [String: String?] = [:]

    init(lines: [ParsedLine], outcomes: [LineOutcome], resolver: Resolver, names: SheetNames) {
        self.lines = lines
        self.outcomes = outcomes
        self.resolver = resolver
        self.names = names
        expander = FunctionExpander(lines: lines, names: names)
    }

    func advice(at index: Int) -> LineAdvice? {
        let (line, outcome) = (lines[index], outcomes[index])
        guard line.kind != .empty, line.kind != .comment else { return nil }
        if outcome.status == .error, let advice = correctionOfMistake(line, outcome) { return advice }
        guard line.issue == nil else { return nil }
        let rules: [() -> LineAdvice?] = [
            { self.requestedConstant(line) },
            { self.exponentialReadAsCharge(line) },
            { self.variablesReadAsUnits(line, outcome) },
            { self.productReadAsUnit(line, outcome) },
            { self.productReadAsName(line) },
            { self.unitsReadAsVariables(line, outcome) },
            { self.constantsReadForUnits(line, outcome) },
            { self.thousandsReadAsConstant(line) },
            { self.fractionBeforeUnits(line, outcome) },
            { self.productAfterDivision(line, outcome) },
            { self.pointBeforePowerOfTen(line) },
            { self.groupedThousands(line) },
            { self.addedPercentage(line) },
            { self.degreesReadAsRadians(line) },
            { self.numberAfterUnit(line) },
            { self.undeclaredUnits(line, outcome) },
            { self.undeclaredConstants(line, outcome) },
            { self.convertedTemperature(line, outcome) }
        ]
        for rule in rules {
            if let advice = rule() { return advice }
        }
        return nil
    }

    // MARK: - Reading a corrected line

    /// The line with its replacements; `shown` is the part that the button writes.
    /// Nil when the result does not read back, or no longer has a valid unit after its arrow.
    func correction(_ line: ParsedLine, _ edits: [LineEdit], showing shown: Range<Int>) -> LineCorrection? {
        let characters = Array(line.source)
        guard !edits.isEmpty, let edits = LineEdit.inOrder(edits, of: characters) else { return nil }
        func written(_ range: Range<Int>) -> String {
            var text = "", index = range.lowerBound
            for edit in edits where edit.range.lowerBound >= range.lowerBound && edit.range.upperBound <= range.upperBound {
                text += String(characters[index..<edit.range.lowerBound]) + edit.text
                index = edit.range.upperBound
            }
            return text + String(characters[index..<range.upperBound])
        }
        let source = written(0..<characters.count)
        guard source != line.source, let reading = reading(source),
              reading.conversionIssue == nil || line.conversionIssue != nil else { return nil }
        return LineCorrection(text: written(shown).trimmingCharacters(in: .whitespaces), source: source)
    }

    /// A line of this sheet with another source, or nil when it is not valid.
    func reading(_ source: String) -> ParsedLine? {
        var line = ParsedLine(id: -1, number: 0, syntax: LineSyntax(source), names: names)
        guard line.issue == nil else { return nil }
        do {
            line.left = try line.left.map { try expander.expand($0) }
            line.right = try line.right.map { try expander.expand($0) }
        } catch {
            return nil
        }
        var settled = [line]
        ParsedLine.settleCompactChains(in: &settled) { resolver.isDeclared($0) }
        return settled[0]
    }

    /// The value of a line, or nil when it has none: an error, or two sides that do not compare.
    func value(of line: ParsedLine) -> Quantity? {
        guard let left = line.left, let quantity = try? resolver.measure(left, depth: 0).quantity else { return nil }
        if let right = line.right {
            guard let other = try? resolver.measure(right, depth: 0).quantity,
                  other.dimension.isEquivalent(to: quantity.dimension) else { return nil }
        }
        do {
            _ = try line.displayUnit(for: quantity) { false }
            return quantity
        } catch {
            return nil
        }
    }

    // MARK: - Names

    /// The line that gives its meaning to a name in `line`: its declaration, or the line that asks for it.
    func origin(of name: String, in line: ParsedLine) -> ParsedLine? {
        if let declaration = resolver.declarations(of: name).first(where: { $0.id != line.id }) { return declaration }
        guard let request = requests[name]?.first(where: { lines[$0].id != line.id }), !isCatalogued(name) else { return nil }
        return lines[request]
    }

    func isCatalogued(_ name: String) -> Bool { ConstantCatalog.lookup(name) != nil }

    /// Whether a name stands for something of the sheet: declared, asked for or a parameter.
    func isOwn(_ name: String, in line: ParsedLine) -> Bool {
        line.function?.parameters.contains(name) == true || origin(of: name, in: line) != nil
    }

    /// The names that a line reads and that the sheet gives a meaning to, except `name`.
    private func readsOwnNames(_ line: ParsedLine, besides name: String) -> Bool {
        line.members.contains { member in
            member.names.contains { $0 != name && (isOwn($0, in: line) || isCatalogued($0)) }
        }
    }

    // MARK: - Variables read as units

    private enum Trigger {
        /// `0,5 m v²`, `2 m g h`: a product written without operators.
        case juxtaposed
        /// `2 A cos(ω * t)`
        case beforeCall
        /// `0,5 m * v²`
        case operated
    }

    private struct Suspect {
        let trigger: Trigger
        /// The symbols of the sheet that were read as units.
        let symbols: [String]
        let edits: [LineEdit]
        /// The product to rewrite, in characters of the line.
        let range: Range<Int>
        /// Whether the sheet or the catalogue gives a value to every symbol.
        let isComplete: Bool
    }

    /// `E = 0,5 m v²` after `m = 80 kg`: a space after a number announces a unit, so m is
    /// the metre there.
    private func variablesReadAsUnits(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        guard let (symbols, correction) = product(line, outcome) else { return nil }
        let origins = symbols.compactMap { origin(of: $0, in: line) }
        return LineAdvice(readAsUnits(symbols, origins, in: line), corrections: [correction], citedLines: origins.map(\.id))
    }

    /// A line read in a photo, with the signs that handwriting leaves out, or nil when it stays as it was read.
    func writtenProduct(at index: Int) -> String? {
        product(lines[index], outcomes[index], isScanned: true)?.correction.source
    }

    /// A line read in a photo with the signs inside its names, `m * g * h` for `mgh`, or nil when it has none.
    func separatedNames(at index: Int) -> String? {
        let (line, outcome) = (lines[index], outcomes[index])
        guard line.issue == nil else { return nil }
        return (productReadAsName(line)?.corrections.first ?? separatedUnknownNames(line)
            ?? productReadAsUnit(line, outcome)?.corrections.first)?.source
    }

    /// The line as a product of its variables, when they make more sense than the units, and
    /// the symbols that change their meaning. By hand, every number may multiply a name.
    private func product(_ line: ParsedLine, _ outcome: LineOutcome,
                         isScanned: Bool = false) -> (symbols: [String], correction: LineCorrection)? {
        let suspects = line.members.flatMap { suspects(in: $0, line, isScanned: isScanned) }
        guard !suspects.isEmpty else { return nil }
        let choices = suspects.count > 1 ? [suspects] + suspects.map { [$0] } : [suspects]
        for choice in choices {
            let range = choice.map(\.range.lowerBound).min()!..<choice.map(\.range.upperBound).max()!
            guard let correction = correction(line, choice.flatMap(\.edits), showing: range),
                  let corrected = reading(correction.source),
                  choice.allSatisfy({ isBetter(corrected, than: line, outcome, $0, isScanned: isScanned) }) else { continue }
            var symbols: [String] = []
            for symbol in choice.flatMap(\.symbols) where !symbols.contains(symbol) { symbols.append(symbol) }
            return (symbols, correction)
        }
        return nil
    }

    private func suspects(in member: ParsedMember, _ line: ParsedLine, isScanned: Bool) -> [Suspect] {
        member.parser.suffixes.compactMap { suffix in
            guard !suffix.isCompact else { return nil }
            let units = suffix.units.compactMap { member.name(at: $0) }
            let symbols = units.filter { isOwn($0, in: line) }
            guard !symbols.isEmpty else { return nil }
            let chain = member.product(from: suffix.number)
            let next = suffix.units.upperBound
            let trigger: Trigger
            if chain.factors.contains(where: { suffix.units.dropFirst().contains($0) }) {
                trigger = .juxtaposed
            } else if chain.factors.contains(next) {
                trigger = member.isCall(at: next) ? .beforeCall : .juxtaposed
            } else if isScanned || member.multipliesName(around: suffix) {
                trigger = .operated
            } else {
                return nil
            }
            // 1/2 m v² shows its 1.
            let start = member.divides(suffix.number) ? member.operandStart(before: suffix.number - 1) : suffix.number
            return Suspect(trigger: trigger, symbols: symbols,
                           edits: chain.factors.map { member.gap(before: $0, " * ") },
                           range: member.characters(start..<chain.end),
                           isComplete: units.allSatisfy { isOwn($0, in: line) || isCatalogued($0) })
        }
    }

    /// Whether the variables make more sense than the units, by the dimensions of both readings.
    private func isBetter(_ corrected: ParsedLine, than line: ParsedLine, _ outcome: LineOutcome, _ suspect: Suspect,
                          isScanned: Bool) -> Bool {
        let isLikely = suspect.isComplete && suspect.trigger != .operated
        // No value to compare.
        if line.function != nil || resolver.dependsOnUnknown(line) { return isLikely }
        guard let value = value(of: corrected) else { return isScanned && outcome.isFailure && isLikely }
        let current = outcome.isFailure ? nil : outcome.quantity?.dimension
        let (isUsual, wasUsual) = (value.dimension.isUsual, current?.isUsual ?? false)
        switch suspect.trigger {
        case .juxtaposed where suspect.isComplete:
            return isUsual || !wasUsual
        case .beforeCall:
            let isAnotherQuantity = suspect.symbols.contains { symbol in
                guard let declared = resolver.cache[symbol]?.dimension, let unit = UnitCatalog.lookup(symbol) else { return false }
                return !declared.isEquivalent(to: unit.quantity.dimension)
            }
            return !wasUsual || (isUsual && isAnotherQuantity)
        case .juxtaposed, .operated:
            // Nothing but the second gives s a meaning in `5 m s⁻¹`: m is the metre there.
            return !wasUsual && isUsual
        }
    }

    func readAsUnits(_ symbols: [String], _ origins: [ParsedLine], in line: ParsedLine) -> String {
        guard symbols.count == 1, let symbol = symbols.first else {
            let list = Self.enumeration(symbols)
            guard !origins.isEmpty else {
                return localized("\(list) sont lus comme des unités.", en: "\(list) are read as units.", es: "\(list) se leen como unidades.")
            }
            let numbers = Self.enumeration(origins.map { String($0.number) })
            return localized(
                "\(list) sont lus comme des unités, alors que ce sont des variables de la feuille (lignes \(numbers)).",
                en: "\(list) are read as units, although they are variables of the sheet (lines \(numbers)).",
                es: "\(list) se leen como unidades, aunque son variables de la hoja (líneas \(numbers)).")
        }
        let unit = UnitCatalog.lookup(symbol)?.name.lowercased() ?? symbol
        let reading = localized("\(symbol) est lu comme l’unité \(unit)", en: "\(symbol) is read as the unit \(unit)",
                                es: "\(symbol) se lee como la unidad \(unit)")
        if let function = line.function, function.parameters.contains(symbol) {
            return reading + localized(", alors que c’est un paramètre de \(function.name).", en: ", although it is a parameter of \(function.name).",
                                       es: ", aunque es un parámetro de \(function.name).")
        }
        guard let origin = origins.first else { return reading + "." }
        return reading + (origin.name == symbol
            ? localized(", alors que \(symbol) est déclaré ligne \(origin.number).", en: ", although \(symbol) is declared on line \(origin.number).",
                        es: ", aunque \(symbol) está declarado en la línea \(origin.number).")
            : localized(", alors que \(symbol) est cherché ligne \(origin.number).", en: ", although line \(origin.number) asks for \(symbol).",
                        es: ", aunque la línea \(origin.number) pide \(symbol)."))
    }

    static func enumeration(_ items: [String]) -> String {
        items.count < 2 ? items.joined() : items.dropLast().joined(separator: ", ")
            + localized(" et ", en: " and ", es: " y ") + items[items.count - 1]
    }

    // MARK: - Units read as variables or constants

    /// `v = 5m/s` in a sheet that declares m and s, or `h = 5m` in one that writes `80kg`.
    private func unitsReadAsVariables(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        guard line.right == nil, line.function == nil, let member = line.members.last,
              let attached = member.attachedUnits, attached.symbols.allSatisfy({ resolver.isDeclared($0) }) else { return nil }
        let edit = member.gap(before: attached.start, " ")
        guard let correction = correction(line, [edit], showing: member.characters),
              let corrected = reading(correction.source), let value = value(of: corrected) else { return nil }
        // V = 12V already reads the volt.
        guard line.name.map(attached.symbols.contains) != true else { return nil }
        let isSuspect = attached.symbols.count > 1 ? value.dimension.isUsual : outcome.isFailure || attachesUnits(besides: line)
        guard isSuspect else { return nil }
        let origins = attached.symbols.compactMap { origin(of: $0, in: line) }
        let numbers = Self.enumeration(origins.map { String($0.number) })
        let list = Self.enumeration(attached.symbols)
        let text = attached.symbols.count == 1
            ? localized("\(list) est lu comme la variable déclarée ligne \(numbers), car aucun espace ne le sépare du nombre.",
                        en: "\(list) is read as the variable declared on line \(numbers), because no space separates it from the number.",
                        es: "\(list) se lee como la variable declarada en la línea \(numbers), porque ningún espacio la separa del número.")
            : localized("\(list) sont lus comme les variables déclarées lignes \(numbers), car aucun espace ne les sépare du nombre.",
                        en: "\(list) are read as the variables declared on lines \(numbers), because no space separates them from the number.",
                        es: "\(list) se leen como las variables declaradas en las líneas \(numbers), porque ningún espacio las separa del número.")
        return LineAdvice(text, corrections: [correction], citedLines: origins.map(\.id))
    }

    /// Whether another declaration writes its unit without a space, as in `m = 80kg`.
    private func attachesUnits(besides line: ParsedLine) -> Bool {
        lines.contains { other in
            guard other.id != line.id, other.name != nil, let attached = other.members.last?.attachedUnits else { return false }
            return attached.symbols.contains { !resolver.isDeclared($0) }
        }
    }

    /// `m = 500g`, `t = 2h`, `1,5h + 20min`: without a space, g is gravity and h the Planck constant.
    private func constantsReadForUnits(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        guard line.right == nil, line.function == nil, let member = line.members.last else { return nil }
        let indices = member.nameIndices.filter { index in
            guard index > 0, case .number = member.tokens[index - 1].kind, !member.isSpaced(index),
                  let name = member.name(at: index) else { return false }
            return !resolver.isDeclared(name) && isCatalogued(name) && UnitCatalog.lookup(name) != nil
        }
        guard let first = indices.first, let symbol = member.name(at: first), let constant = ConstantCatalog.lookup(symbol),
              let unit = UnitCatalog.lookup(symbol),
              let spaced = correction(line, indices.map { member.gap(before: $0, " ") }, showing: member.characters),
              let corrected = reading(spaced.source), let quantity = value(of: corrected) else { return nil }
        // 1/4h is a quarter of an hour.
        let fraction = fractionBeforeUnits(corrected, LineOutcome(status: .success, quantity: quantity))?.corrections.first
        let correction = fraction ?? spaced, value = fraction.flatMap { reading($0.source) }.flatMap(value(of:)) ?? quantity
        if member.attachedUnits != nil || member.isSumOfUnits || (member.hasOnlyQuantities && value.dimension.isUsual) {
            // a = 3g is an acceleration.
            guard symbol != "g" || !["a", "g", "A", "G", "γ"].contains(where: (line.name ?? "").hasPrefix) else { return nil }
        } else {
            // In a longer formula, only if the units make more sense.
            guard outcome.isFailure || outcome.quantity?.dimension.isUsual == false, value.dimension.isUsual else { return nil }
        }
        let (constantName, unitName) = (Self.midSentence(constant.name), unit.name.lowercased())
        return LineAdvice(localized(
            "\(symbol) est lu comme une constante (\(constantName)). Pour l’unité \(unitName), laissez un espace.",
            en: "\(symbol) is read as a constant (\(constantName)). For the unit \(unitName), leave a space.",
            es: "\(symbol) se lee como una constante (\(constantName)). Para la unidad \(unitName), deja un espacio."),
            corrections: [correction])
    }

    /// `R = 10 k`: ten thousand, or 10 kΩ, rather than Boltzmann constants.
    private func thousandsReadAsConstant(_ line: ParsedLine) -> LineAdvice? {
        guard line.right == nil, line.function == nil, let member = line.members.last, !resolver.isDeclared("k"), let constant = ConstantCatalog.lookup("k"),
              !member.nameIndices.isEmpty, member.nameIndices.allSatisfy({ index in
                  // 3/2 k is a heat capacity.
                  member.name(at: index) == "k" && member.followsNumber(index) && !member.divides(index - 1)
              }) else { return nil }
        let units = [(["R", "r", "Z"], "kΩ"), (["f", "ν"], "kHz"), (["U", "V", "u"], "kV"), (["m", "M"], "kg")]
        let unit = units.first { names, _ in names.contains(where: (line.name ?? "").hasPrefix) }?.1
        let edits = member.nameIndices.map { index in
            LineEdit(range: member.gap(before: index, "").range.lowerBound..<member.characters(index..<index + 1).upperBound,
                     text: unit.map { " " + $0 } ?? " * 10^3")
        }
        guard let correction = correction(line, edits, showing: member.characters) else { return nil }
        let name = Self.midSentence(constant.name)
        return LineAdvice(localized(
            "k est lu comme une constante (\(name)). Écrivez l’unité en entier, comme 10 kΩ.",
            en: "k is read as a constant (\(name)). Write the whole unit, such as 10 kΩ.",
            es: "k se lee como una constante (\(name)). Escribe la unidad completa, como 10 kΩ."), corrections: [correction])
    }

    // MARK: - Fractions

    /// `m = 1/2 kg`: half a kilogram, rather than the inverse of 2 kg.
    private func fractionBeforeUnits(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        guard line.right == nil, line.function == nil, let member = line.members.last, let suffix = member.parser.suffixes.first,
              suffix.units.upperBound == member.tokens.count - 1, member.divides(suffix.number) else { return nil }
        let tokens = member.tokens, start = suffix.number - 2
        guard let dividend = tokens[start].literal, let divisor = tokens[suffix.number].literal,
              tokens[..<start].allSatisfy({ $0.kind == .minus || $0.kind == .plus }),
              // 3/2 kT is an energy rather than a number of kiloteslas.
              member.text(suffix.units) != "kT" else { return nil }
        let range = member.characters(start..<tokens.count - 1), fraction = member.text(start..<suffix.number + 1)
        let edit = LineEdit(range: range.lowerBound..<member.characters(suffix.units).lowerBound, text: "(\(fraction)) ")
        guard let correction = correction(line, [edit], showing: member.characters),
              let quantity = reading(correction.source).flatMap(value(of:)) else { return nil }
        // Without a value, the unit after the arrow only fits the fraction.
        if !outcome.isFailure, let current = outcome.quantity?.dimension {
            guard line.syntax.arrowRange == nil else { return nil }
            let isFraction = [dividend, divisor].allSatisfy { $0.normalized.allSatisfy(NumberLiteral.isDigit) }
                && dividend.value.truncatingRemainder(dividingBy: divisor.value) != 0
            guard !current.isUsual || (isFraction && !isInverseLikely(line, member, suffix, quantity.dimension, divisor.value)) else { return nil }
        }
        let units = member.text(suffix.units), written = member.text(start..<tokens.count - 1)
        let divided = "1/(\(member.text(suffix.number..<suffix.number + 1)) \(units))"
        let reading = dividend.value == 1 ? divided : fraction.prefix { $0 != "/" }.trimmingCharacters(in: .whitespaces) + divided.dropFirst()
        return LineAdvice(localized(
            "\(written) est lu \(reading) : une unité reste avec le nombre qui la précède.",
            en: "\(written) is read as \(reading): a unit stays with the number before it.",
            es: "\(written) se lee como \(reading): una unidad acompaña al número que la precede."), corrections: [correction])
    }

    /// Whether `f = 1/20 ms` is meant as it is read, rather than as a fraction of a unit like `t = 1/2 h`.
    private func isInverseLikely(_ line: ParsedLine, _ member: ParsedMember, _ suffix: ExpressionParser.UnitSuffix, _ dimension: Dimension,
                                 _ divisor: Double) -> Bool {
        let name = line.name ?? ""
        func starts(with names: [String]) -> Bool { names.contains(where: name.hasPrefix) }
        if dimension.isEquivalent(to: .time) {
            if starts(with: ["t", "T", "τ", "Δt", "dt", "δt", "d"]) { return false }
            // An hour is no period, but 1/50 s alone may be a frequency.
            return divisor > 10 || !name.isEmpty || !suffix.units.allSatisfy { ["h", "min", "jour"].contains(member.name(at: $0).flatMap(UnitCatalog.lookup)?.id) }
        }
        if divisor > 10 { return true }
        if dimension.isEquivalent(to: .length) { return starts(with: ["V", "C", "c", "D", "δ", "P", "φ", "k", "σ", "ν"]) }
        if dimension.isEquivalent(to: .length.scaled(by: 3)) { return starts(with: ["n", "N", "c", "C"]) }
        if dimension.isEquivalent(to: .amount) { return starts(with: ["N"]) }
        // An inverse of ohms, of hertz or of siemens is as usual as they are.
        return name.isEmpty || !starts(with: ["R", "r", "Z", "f", "ν", "G"])
    }

    /// `h/2pi`, `-b/2a`, `E/2(R + r)`: only the number divides.
    func productAfterDivision(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        let members = line.members.map { (member: $0, divisors: $0.divisors) }.filter { !$0.divisors.isEmpty }
        guard !members.isEmpty else { return nil }
        let current = outcome.isFailure ? nil : outcome.quantity?.dimension
        let isCalculated = line.function == nil && !resolver.dependsOnUnknown(line)
        for (member, candidates) in members {
            let divisors = candidates.filter { divisor in
                let hasPi = ["π", "pi"].contains(member.name(at: divisor.number + 1))
                // 1/2m*v² and 4/3π*r³ are read as they are meant, unless the units say otherwise.
                return divisor.dividend == .quantity || (divisor.dividend == .one && hasPi) || (isCalculated && current?.isUsual != true)
            }
            guard let first = divisors.first else { continue }
            var corrections: [(correction: LineCorrection, isUsual: Bool)] = []
            for choice in divisors.count > 1 ? [divisors, [first]] : [divisors] {
                for level in 0..<(choice.map(\.ends.count).max() ?? 0) {
                    let edits = choice.flatMap { member.parentheses(from: $0.number, to: $0.ends[min(level, $0.ends.count - 1)]) }
                    let shown = choice[0].start..<(choice.map { $0.ends[min(level, $0.ends.count - 1)] }.max() ?? 0)
                    guard let correction = correction(line, edits, showing: member.characters(shown)) else { continue }
                    let value = reading(correction.source).flatMap(value(of:))
                    guard !isCalculated || value != nil else { continue }
                    corrections.append((correction, value?.dimension.isUsual == true))
                }
                if !corrections.isEmpty { break }
            }
            let usual = corrections.filter(\.isUsual)
            if isCalculated {
                guard !corrections.isEmpty, !usual.isEmpty || (current?.isUsual != true && first.dividend != .number) else { continue }
            }
            // The product attached to the number, or all of it.
            let sensible = usual.isEmpty ? corrections : usual
            guard let shortest = sensible.first, let longest = sensible.last else { continue }
            let chosen = [shortest] + (sensible.count > 1 ? [longest] : [])
            let number = member.text(first.number..<first.number + 1), written = member.text(first.number..<first.ends[0])
            return LineAdvice(localized(
                "Dans /\(written), seul \(number) est au dénominateur.",
                en: "In /\(written), only \(number) is in the denominator.",
                es: "En /\(written), solo \(number) está en el denominador."), corrections: chosen.map(\.correction))
        }
        return nil
    }

    /// A catalogue name inside a sentence: « vitesse de la lumière », « constante de Planck »,
    /// “Planck constant”. English titles capitalize every word.
    private static func midSentence(_ name: String) -> String {
        guard EvalLanguage.current == .english else { return name.prefix(1).lowercased() + name.dropFirst() }
        return name.split(separator: " ").map { word in
            ["Planck", "Boltzmann"].contains { word.contains($0) } ? String(word) : word.lowercased()
        }.joined(separator: " ")
    }

    // MARK: - Numbers

    /// `5.10^3`: the point that multiplies at school makes a decimal here.
    private func pointBeforePowerOfTen(_ line: ParsedLine) -> LineAdvice? {
        guard EvalLanguage.decimalSeparator == "," else { return nil }
        for member in line.members {
            for (index, token) in member.tokens.enumerated() {
                guard let literal = token.literal, !literal.hasDecimalComma, literal.normalized.hasSuffix(".10"),
                      member.tokens[index + 1].kind == .power else { continue }
                let whole = String(literal.normalized.dropLast(3))
                let range = member.characters(index..<member.operandEnd(from: index))
                let edit = LineEdit(range: member.characters(index..<index + 1), text: whole + "*10")
                guard let correction = correction(line, [edit], showing: range) else { return nil }
                return LineAdvice(localized(
                    "Ici, \(whole).10 est le nombre décimal \(whole),10.",
                    en: "Here, \(whole).10 is the decimal number \(whole).10.",
                    es: "Aquí, \(whole).10 es el número decimal \(whole),10."), corrections: [correction])
            }
        }
        return nil
    }

    /// `1,500` where the comma groups thousands, `1.500` where the point does.
    private func groupedThousands(_ line: ParsedLine) -> LineAdvice? {
        let hasDecimalPoint = EvalLanguage.decimalSeparator == "."
        guard hasDecimalPoint || EvalLanguage.current == .spanish else { return nil }
        for member in line.members {
            for (index, token) in member.tokens.enumerated() {
                guard let literal = token.literal, literal.hasDecimalComma == hasDecimalPoint,
                      literal.groupSeparator == nil, literal.fraction == nil else { continue }
                let parts = literal.normalized.split(separator: ".")
                guard parts.count == 2, (1...3).contains(parts[0].count), parts[0].first != "0", parts[1].count == 3,
                      parts[1].allSatisfy(NumberLiteral.isDigit),
                      let correction = correction(line, [LineEdit(range: member.characters(index..<index + 1), text: parts.joined())],
                                                  showing: member.characters) else { continue }
                let (written, value) = (member.text(index..<index + 1), QuantityFormatter.number(literal.value))
                return LineAdvice(localized(
                    "\(written) est lu comme \(value).",
                    en: "\(written) is read as \(value), because Eval also accepts a comma as a decimal separator.",
                    es: "\(written) se lee como \(value), porque Eval también admite \(hasDecimalPoint ? "la coma" : "el punto") como separador decimal."),
                    corrections: [correction])
            }
        }
        return nil
    }

    /// `1 m 80`: a product, unless the second number has its unit too.
    private func numberAfterUnit(_ line: ParsedLine) -> LineAdvice? {
        for member in line.members {
            for suffix in member.parser.suffixes where suffix.units.count == 1 {
                let next = suffix.units.upperBound
                guard let decimals = member.tokens[next].literal?.normalized, decimals.allSatisfy(NumberLiteral.isDigit),
                      let whole = member.tokens[suffix.number].literal?.normalized, whole.allSatisfy(NumberLiteral.isDigit),
                      let symbol = member.name(at: suffix.units.lowerBound), member.endsProduct(at: next + 1) else { continue }
                let range = member.characters(suffix.number..<next + 1)
                let correction = Self.decimalPlaces[symbol] == decimals.count
                    ? correction(line, [LineEdit(range: range, text: whole + EvalLanguage.decimalSeparator + decimals + " " + symbol)],
                                 showing: range) : nil
                let written = member.text(suffix.number..<next + 1)
                return LineAdvice(localized(
                    "\(written) est lu comme un produit : \(whole) \(symbol) × \(decimals).",
                    en: "\(written) is read as a product: \(whole) \(symbol) × \(decimals).",
                    es: "\(written) se lee como un producto: \(whole) \(symbol) × \(decimals)."), corrections: [correction])
            }
        }
        return nil
    }

    /// How many digits follow a unit in everyday writing: 1 m 80, 2 kg 500.
    static let decimalPlaces = ["m": 2, "L": 2, "l": 2, "km": 3, "kg": 3]

    // MARK: - Percentages and angles

    /// `200 + 10 %` adds 0.1; a pocket calculator adds 20.
    private func addedPercentage(_ line: ParsedLine) -> LineAdvice? {
        guard line.right == nil, let member = line.members.last, let sign = member.lastSign,
              let percentage = percentage(member, sign + 1..<member.tokens.count - 1),
              self.percentage(member, 0..<sign) == nil else { return nil }
        let (left, right) = (member.text(0..<sign), member.text(sign + 1..<member.tokens.count - 1))
        guard let whole = reading(left).flatMap(value(of:)), !whole.dimension.isDimensionless || abs(whole.value) > 1 else { return nil }
        let grouped = member.hasSign(in: 0..<sign) ? "(\(left))" : left
        let operation = member.text(sign..<sign + 1)
        let edit = LineEdit(range: member.characters, text: "\(grouped) * (1 \(operation) \(right))")
        guard let correction = correction(line, [edit], showing: member.characters) else { return nil }
        let number = QuantityFormatter.number(percentage)
        return LineAdvice(localized(
            "\(right) vaut \(number) : ce n’est pas une part de \(left).",
            en: "\(right) is \(number), not a share of \(left).",
            es: "\(right) vale \(number): no es una parte de \(left)."), corrections: [correction])
    }

    /// The value of `10 %`, or of a name declared as such; nil for anything else.
    private func percentage(_ member: ParsedMember, _ range: Range<Int>) -> Double? {
        let tokens = member.tokens[range]
        if range.count == 2, let number = tokens.first?.literal?.value, member.name(at: range.lowerBound + 1) == "%" { return number / 100 }
        guard range.count == 1, let name = member.name(at: range.lowerBound), resolver.declarations(of: name).count == 1,
              let declared = resolver.declarations(of: name).first?.members.last, declared.tokens.count == 3 else { return nil }
        return percentage(declared, 0..<2)
    }

    /// `sin(30)`, or `sin(theta)` after `theta = 30`: angles are in radians unless a unit says otherwise.
    private func degreesReadAsRadians(_ line: ParsedLine) -> LineAdvice? {
        var edits: [LineEdit] = [], shown: Range<Int>?, angle = ""
        for member in line.members {
            for call in member.trigonometricCalls {
                let text = member.text(call.argument)
                guard looksLikeDegrees(member, call.argument, text) else { continue }
                let degrees = call.argument.count == 1 ? text + "°" : "(\(text))°"
                edits.append(LineEdit(range: member.characters(call.argument),
                                      text: call.hasParentheses || call.argument.count == 1 ? degrees : "(\(degrees))"))
                shown = shown ?? member.characters(call.whole)
                if angle.isEmpty { angle = text }
            }
        }
        guard let shown, let correction = correction(line, edits, showing: shown) else { return nil }
        return LineAdvice(localized(
            "L’angle \(angle) est lu en radians, pas en degrés.",
            en: "The angle \(angle) is read in radians, not in degrees.",
            es: "El ángulo \(angle) se lee en radianes, no en grados."), corrections: [correction])
    }

    /// Whole multiples of 15 up to 360, made of plain numbers and of names declared as such.
    private func looksLikeDegrees(_ member: ParsedMember, _ argument: Range<Int>, _ text: String) -> Bool {
        for index in argument {
            guard let name = member.name(at: index) else { continue }
            guard resolver.declarations(of: name).count == 1,
                  resolver.declarations(of: name).first?.left?.isNumericExpression == true else { return false }
        }
        guard let angle = reading(text).flatMap(value(of:)), angle.dimension.isDimensionless else { return false }
        let value = abs(angle.value)
        return value == value.rounded() && (15...360).contains(value) && value.truncatingRemainder(dividingBy: 15) == 0
    }

    // MARK: - Symbols that the sheet does not declare

    /// `P * V = n * R * T` where nothing declares T: the tesla.
    private func undeclaredUnits(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        let hasNoDimension = !outcome.isFailure && outcome.quantity?.dimension.isDimensionless == true
        guard !hasNoDimension else { return nil }
        for member in line.members {
            for symbol in member.possibleUnits {
                guard symbol.count == 1, !explained.contains(symbol), !resolver.isDeclared(symbol), !isOwn(symbol, in: line),
                      !isCatalogued(symbol), let unit = UnitCatalog.lookup(symbol),
                      readsOwnNames(line, besides: symbol) else { continue }
                explained.insert(symbol)
                let correction = inOtherCase(symbol, in: line, outcome)
                let advice = localized(
                    "\(symbol) est lu comme l’unité \(unit.name.lowercased()), car la feuille ne déclare pas \(symbol).",
                    en: "\(symbol) is read as the unit \(unit.name.lowercased()), because the sheet does not declare \(symbol).",
                    es: "\(symbol) se lee como la unidad \(unit.name.lowercased()), porque la hoja no declara \(symbol).")
                return LineAdvice(line.kind != .equation || correction != nil ? advice : advice + localized(
                    " Pour calculer \(symbol), ajoutez une ligne \(symbol) =.",
                    en: " To calculate \(symbol), add a line \(symbol) =.",
                    es: " Para calcular \(symbol), añade una línea \(symbol) =."), corrections: [correction])
            }
        }
        return nil
    }

    /// Letters that name a constant when nothing declares them, and often something else.
    private static let ambiguousConstants: Set<String> = ["c", "e", "h", "k", "R", "σ", "sigma", "α", "alpha", "τ", "tau"]

    /// `Q = m * c * ΔT` where nothing declares c: the speed of light.
    private func undeclaredConstants(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        guard line.requestedName == nil else { return nil }
        let isOdd = outcome.isFailure || outcome.quantity?.dimension.isUsual == false
        for member in line.members {
            for name in member.names where Self.ambiguousConstants.contains(name) {
                // An angle α in a formula is hardly ever the fine-structure constant.
                guard isOdd || name == "α" || name == "alpha", !explained.contains(name), !isOwn(name, in: line),
                      let constant = ConstantCatalog.lookup(name),
                      outcome.isFailure || member.names.contains(where: { isOwn($0, in: line) }),
                      !(name == "e" && member.isSquared("e")),
                      !isUsedSensibly(name) else { continue }
                explained.insert(name)
                let constantName = Self.midSentence(constant.name)
                return LineAdvice(localized(
                    "\(name) est lu comme une constante (\(constantName)), car la feuille ne déclare pas \(name).",
                    en: "\(name) is read as a constant (\(constantName)), because the sheet does not declare \(name).",
                    es: "\(name) se lee como una constante (\(constantName)), porque la hoja no declara \(name)."),
                    corrections: [inOtherCase(name, in: line, outcome)])
            }
        }
        return nil
    }

    /// `V` instead of `v`: a letter that the sheet declares in the other case, or a constant when
    /// the line gives no usual quantity. Both cases often have a meaning, so it is offered only
    /// if the line then gives one.
    func inOtherCase(_ name: String, in line: ParsedLine, _ outcome: LineOutcome) -> LineCorrection? {
        let other = name.first?.isUppercase == true ? name.lowercased() : name.uppercased()
        let isOdd = outcome.isFailure || outcome.quantity?.dimension.isUsual == false
        guard name.count == 1, other != name, resolver.isDeclared(other) || (isOdd && isCatalogued(other)) else { return nil }
        for member in line.members {
            let edits = member.nameIndices.filter { member.name(at: $0) == name }.map { index in
                LineEdit(range: member.characters(index..<index + 1), text: other)
            }
            // 2 pi r is no number of gas constants.
            guard let correction = correction(line, edits, showing: member.characters),
                  let value = reading(correction.source).flatMap(value(of:)), value.dimension.isUsual,
                  resolver.isDeclared(other) || ConstantCatalog.lookup(other)?.quantity.dimension != value.dimension else { continue }
            return correction
        }
        return nil
    }

    /// `e^2 =`: the square of the elementary charge.
    private func exponentialReadAsCharge(_ line: ParsedLine) -> LineAdvice? {
        guard let correction = exponential(line), let constant = ConstantCatalog.lookup("e") else { return nil }
        let name = Self.midSentence(constant.name)
        return LineAdvice(localized(
            "e est lu comme une constante (\(name)). Pour l’exponentielle, écrivez exp(…).",
            en: "e is read as a constant (\(name)). For the exponential, write exp(…).",
            es: "e se lee como una constante (\(name)). Para la exponencial, escribe exp(…)."), corrections: [correction])
    }

    /// `c =` after `2c = 6`: c is the speed of light, and the equation does not hold.
    private func requestedConstant(_ line: ParsedLine) -> LineAdvice? {
        guard let name = line.requestedName, line.syntax.arrowRange == nil, !resolver.isDeclared(name),
              let constant = ConstantCatalog.lookup(name), let request = line.syntax.resultRequestRange,
              let equation = zip(lines, outcomes).first(where: { equation, outcome in
                  equation.kind == .equation && outcome.status == .error && equation.members.contains { $0.names.contains(name) }
              })?.0 else { return nil }
        let start = line.source.distance(from: line.source.startIndex, to: request.lowerBound)
        guard let correction = correction(line, [LineEdit(range: start..<start + 1, text: "= ?")], showing: 0..<start + 1) else { return nil }
        let constantName = Self.midSentence(constant.name)
        return LineAdvice(localized(
            "\(name) est lu comme une constante (\(constantName)), et non comme l’inconnue de la ligne \(equation.number).",
            en: "\(name) is read as a constant (\(constantName)), not as the unknown of line \(equation.number).",
            es: "\(name) se lee como una constante (\(constantName)), no como la incógnita de la línea \(equation.number)."),
            corrections: [correction], citedLines: [equation.id])
    }

    /// Whether another line of the sheet uses the constant and gives a quantity that has a name.
    private func isUsedSensibly(_ name: String) -> Bool {
        name != "α" && name != "alpha" && zip(lines, outcomes).contains { line, outcome in
            guard !outcome.isFailure, let dimension = outcome.quantity?.dimension, dimension.isUsual,
                  !dimension.isDimensionless, line.requestedName == nil else { return false }
            return line.members.contains { $0.names.contains(name) }
        }
    }

    // MARK: - Temperatures

    /// `Q / (m * c) → °C` may be a difference, which only the kelvin shows without doubt.
    private func convertedTemperature(_ line: ParsedLine, _ outcome: LineOutcome) -> LineAdvice? {
        guard let unit = outcome.displayUnit, unit.offset != 0, !outcome.inheritsDisplayUnit, line.unknown == nil,
              let expression = line.left, resolver.temperatureKind(expression) == .unclear else { return nil }
        let zero = QuantityFormatter.number(unit.offset, significantDigits: QuantityFormatter.preciseDigits)
        return LineAdvice(localized(
            "Converti comme une température (0 \(unit.symbol) = \(zero) K). Pour un écart, affichez-le en K.",
            en: "Converted as a temperature (0 \(unit.symbol) = \(zero) K). For a difference, show it in K.",
            es: "Convertido como una temperatura (0 \(unit.symbol) = \(zero) K). Para una diferencia, muéstrala en K."))
    }
}

// MARK: - Usual quantities

extension Dimension {
    /// The dimensions that formulas usually give. Those that a symbol read as a unit makes,
    /// such as m³/s² for `0,5 m v²`, are left out even when they have a use.
    private static let usual: [Dimension] = [
        "kg", "m", "s", "A", "K", "mol", "cd", "Hz", "N", "Pa", "J", "W", "C", "V", "F", "Ω", "S", "Wb", "T", "H", "kat", "lx",
        "m/s", "m/s²", "m²", "m³", "1/m", "1/s²", "kg/m³", "kg/m²", "kg/m", "kg*m/s", "kg*m²", "kg*m²/s", "N/m", "Pa*s",
        "V/m", "C/m²", "C/m³", "J/K", "J/(kg*K)", "J/mol", "J/(mol*K)", "W/m²", "W/(m*K)", "W/(m²*K)", "W/K", "K/W", "m³/s", "kg/s",
        "mol/m³", "kg/mol", "m³/mol", "Ω*m", "S/m", "A/m", "A/m²", "C*m", "1/m³", "K/m", "K/s", "mol/s", "1/mol", "N*m²/kg²",
        "N*m²/C²", "F/m", "H/m", "m*K", "J*s"
    ].compactMap { NotebookEngine.unitQuantity(of: $0)?.dimension }

    var isUsual: Bool { isDimensionless || Self.usual.contains { $0.isEquivalent(to: self) } }
}
