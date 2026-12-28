import Foundation

public enum LineKind: String, Sendable, Codable {
    case expression, definition, equation, comment, empty
}

public enum LineStatus: String, Sendable, Codable {
    case success, error, neutral
}

public struct EvaluatedLine: Identifiable, Sendable {
    public let id: Int
    public let source: String
    public let kind: LineKind
    public let quantity: Quantity?
    public let message: String?
    public let status: LineStatus
    public let dimensionMessage: String?
    /// The unit requested with `->` or `→`; the quantity itself stays in SI.
    public let displayUnit: DisplayUnit?
    /// True when `dimensionMessage` reports a dimension that was actually checked
    /// (a sum, a comparison or an equality), as opposed to merely derived.
    public let isHomogeneous: Bool
    /// True when the line asks to show its value: a final `=` (`E =`, `v → km/h =`),
    /// a display unit (`→ km/h`) or an unknown (`v = ? m/s`). A request on an
    /// equality is ignored, and comments and blank lines never request one.
    public let requestsValue: Bool
    /// The declared names this line reads, directly or through other declarations
    /// and the relations of unknowns. Constants and units that nothing declares
    /// are not listed, nor is the name a declaration defines. Empty for a sheet
    /// over the size limit.
    public let dependencies: Set<String>
    /// For `x =` after an equation in x that nothing declares: every real solution,
    /// when there are several or an exact form. `quantity` is the one the sheet uses.
    public let solutions: EquationSolutions?
    /// The rank of the line among those that are not blank, from 1: the number that
    /// messages use. Nil for a blank line.
    public let number: Int?
    /// How the line was read when that may not be what was meant, with corrections.
    /// Present on lines with a value as on lines with an error.
    public let advice: LineAdvice?
    /// The other lines that `message` or `advice` names, by `id`.
    public let citedLines: [Int]
    /// True when `displayUnit` is not written on this line: `v =` shows its value in the
    /// unit of `v = 90 km/h`.
    public let inheritsDisplayUnit: Bool
    /// The function that the line defines, as in `f(x) = x² + 1`. It has no value.
    public let function: SheetFunction?
}

public struct ResolvedVariable: Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let quantity: Quantity
}

public struct NotebookEvaluation: Sendable {
    public let lines: [EvaluatedLine]
    /// Physical constants actually used without an explicit declaration.
    public let constants: [ConstantDefinition]
    public let variables: [ResolvedVariable]
    /// Undeclared symbols that were read as units, such as `T` as the tesla.
    /// Units written after a number (`5 m`, `72 km/h`) are not listed.
    public let symbolUnits: [UnitDefinition]
    /// The names the sheet declares, which `MathNotation` needs to draw `f(3)`.
    public let names: SheetNames
}

/// Evaluates a whole sheet with a dependency graph, so definitions may appear
/// above or below the formulas that use them. No mutable state survives a run.
public struct NotebookEngine: Sendable {
    public init() {}

    public static func evaluate(_ source: String) -> NotebookEvaluation {
        Self().evaluate(source)
    }

    public func evaluate(_ source: String) -> NotebookEvaluation {
        evaluate(source, advises: true)
    }

    /// `advises` is false when only values matter, as for the samples of a plot.
    func evaluate(_ source: String, advises: Bool) -> NotebookEvaluation {
        let sourceLines = source.sheetLines
        guard Self.accepts(sourceLines) else { return Self.overLimit(sourceLines) }
        let sheet = evaluatedSheet(sourceLines)
        let resolver = sheet.resolver
        let variables = resolver.orderedNames.compactMap { name -> ResolvedVariable? in
            guard let quantity = resolver.cache[name]?.quantity else { return nil }
            return ResolvedVariable(name: name, quantity: quantity)
        }
        let (constants, units) = (resolver.usedConstants, resolver.usedUnits)
        let advisor = advises ? sheet.advisor : nil
        let lines = sheet.lines.indices.map { index in
            sheet.lines[index].result(sheet.outcomes[index], advice: advisor?.advice(at: index))
        }
        return NotebookEvaluation(lines: lines, constants: constants, variables: variables, symbolUnits: units, names: sheet.names)
    }

    /// Whether a sheet is short enough: at most 500 lines and 100,000 characters.
    static func accepts(_ lines: [String]) -> Bool {
        lines.count <= 500 && lines.reduce(lines.count - 1) { $0 + $1.count } <= 100_000
    }

    /// The lines of a sheet with their values.
    struct EvaluatedSheet {
        let lines: [ParsedLine]
        let outcomes: [LineOutcome]
        let resolver: Resolver
        let names: SheetNames

        /// Compares readings, once every value is known.
        var advisor: LineAdvisor { LineAdvisor(lines: lines, outcomes: outcomes, resolver: resolver, names: names) }
    }

    func evaluatedSheet(_ sourceLines: [String]) -> EvaluatedSheet {
        let syntaxes = sourceLines.map(LineSyntax.init)
        let names = SheetNames(lines: syntaxes)
        let numbers = SheetNumbering.numbers(of: sourceLines)
        var parsedLines = syntaxes.enumerated().map { index, syntax in
            ParsedLine(id: index, number: numbers[index] ?? 0, syntax: syntax, names: names)
        }
        ParsedLine.expandCalls(in: &parsedLines, names: names)
        let unknowns = Resolver.implicitUnknowns(in: parsedLines, names: names)
        ParsedLine.settleCompactChains(in: &parsedLines) { names.variables.contains($0) || unknowns.contains($0) }
        let resolver = Resolver(lines: parsedLines, implicitUnknowns: unknowns)
        resolver.resolveDeclarations()
        let dependencies = resolver.dependencies()
        for index in parsedLines.indices { parsedLines[index].dependencies = dependencies[index] }
        return EvaluatedSheet(lines: parsedLines, outcomes: parsedLines.map { outcome(of: $0, resolver: resolver) },
                              resolver: resolver, names: names)
    }

    /// The value, or the error, of one line.
    private func outcome(of line: ParsedLine, resolver: Resolver) -> LineOutcome {
        if line.kind == .empty || line.kind == .comment { return LineOutcome(status: .neutral) }
        do {
            if let name = line.name {
                let quantity = try resolver.resolve(name, depth: 0).quantity
                let note = dimensionNote(quantity, expression: line.left)
                return LineOutcome(status: .success, quantity: quantity, message: resolver.unknownNotes[name],
                                   dimensionMessage: note.message, isHomogeneous: note.isHomogeneous,
                                   displayUnit: try line.displayUnit(for: quantity) { resolver.isDifference(line) }
                                       ?? line.unknown?.displayUnit(isDifference: Temperature.namesDifference(name)))
            }
            if let issue = line.issue { throw issue }
            if line.function != nil {
                try resolver.checkFunction(line)
                return LineOutcome(status: .success)
            }
            guard let left = line.left else { return LineOutcome(status: .neutral) }
            let lhs = try resolver.measure(left, depth: 0)
            guard let right = line.right else { return try expressionOutcome(line, left, lhs.quantity, resolver: resolver) }
            return try equationOutcome(line, lhs, try resolver.measure(right, depth: 0), resolver: resolver)
        } catch {
            let lines = (error as? CalculationError)?.lines ?? []
            return LineOutcome(status: .error, message: error.localizedDescription, citedLines: lines, isFailure: true)
        }
    }

    private func expressionOutcome(_ line: ParsedLine, _ expression: Expression, _ quantity: Quantity,
                                   resolver: Resolver) throws -> LineOutcome {
        let note = dimensionNote(quantity, expression: expression)
        let written = try line.displayUnit(for: quantity) { resolver.isDifference(line) }
        // `v =` keeps the unit that v was given in.
        let inherited = written == nil ? line.requestedName.flatMap { resolver.declaredUnit(of: $0) } : nil
        return LineOutcome(status: .success, quantity: quantity,
                           message: line.requestedName.flatMap { resolver.unknownNotes[$0] },
                           dimensionMessage: note.message, isHomogeneous: note.isHomogeneous,
                           displayUnit: written ?? inherited, inheritsDisplayUnit: inherited != nil,
                           solutions: line.requestedName.flatMap { resolver.solutionSets[$0] })
    }

    private func equationOutcome(_ line: ParsedLine, _ lhs: Measured, _ rhs: Measured, resolver: Resolver) throws -> LineOutcome {
        let (quantity, other) = (lhs.quantity, rhs.quantity)
        guard quantity.dimension.isEquivalent(to: other.dimension) else {
            throw CalculationError.invalid(localized(
                "Équation non homogène : le membre gauche a pour dimension \(quantity.dimension.formatted), le membre droit \(other.dimension.formatted).",
                en: "The two sides have different dimensions: \(quantity.dimension.formatted) on the left, \(other.dimension.formatted) on the right.",
                es: "Ecuación no homogénea: el lado izquierdo tiene dimensión \(quantity.dimension.formatted) y el derecho \(other.dimension.formatted)."))
        }
        // A cancellation leaves a residue relative to its terms, not to its result.
        let scale = max(abs(quantity.value), abs(other.value), lhs.scale, rhs.scale)
        let equal = quantity.value == other.value
            || abs(quantity.value - other.value) <= scale * 1e-10
        let unit = try line.displayUnit(for: quantity) { resolver.isDifference(line) }
        let digits = QuantityFormatter.preciseDigits
        let (left, right) = (QuantityFormatter.string(quantity, in: unit, significantDigits: digits),
                             QuantityFormatter.string(other, in: unit, significantDigits: digits))
        let message = equal ? localized("Égalité vérifiée.", en: "The two sides are equal.", es: "Igualdad verificada.")
            : localized("Égalité non vérifiée : \(left) ≠ \(right).",
                        en: "The two sides are not equal: \(left) ≠ \(right).",
                        es: "La igualdad no se cumple: \(left) ≠ \(right).")
        return LineOutcome(status: equal ? .success : .error, quantity: quantity, message: message,
                           dimensionMessage: quantity.dimension.isDimensionless ? nil
                               : localized("Homogène · \(quantity.dimension.formatted)",
                                           en: "Homogeneous · \(quantity.dimension.formatted)",
                                           es: "Homogénea · \(quantity.dimension.formatted)"),
                           isHomogeneous: !quantity.dimension.isDimensionless, displayUnit: unit)
    }

    /// Keeps one unevaluated result per line, so results still pair with
    /// their rows, and reports the limit on the first formula line.
    private static func overLimit(_ sourceLines: [String]) -> NotebookEvaluation {
        let kinds = sourceLines.map { source -> LineKind in
            let line = LineSyntax(source)
            if line.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return line.comment == nil ? .empty : .comment
            }
            if line.definitionName != nil { return .definition }
            return line.separatorRange == nil ? .expression : .equation
        }
        let errorIndex = kinds.firstIndex { $0 != .empty && $0 != .comment }
            ?? kinds.firstIndex { $0 != .empty } ?? 0
        let numbers = SheetNumbering.numbers(of: sourceLines)
        let lines = sourceLines.enumerated().map { index, source in
            let requests = kinds[index] != .empty && kinds[index] != .comment && LineSyntax(source).requestsValue
                && !(kinds[index] == .equation && LineSyntax(source).arrowRange == nil)
            let isReported = index == errorIndex
            // A comment would not be listed among the results.
            let kind = isReported && (kinds[index] == .empty || kinds[index] == .comment) ? .expression : kinds[index]
            let message = isReported ? localized(
                "Feuille trop longue (500 lignes et 100 000 caractères maximum).",
                en: "The sheet is too long (500 lines and 100,000 characters at most).",
                es: "Hoja demasiado larga (500 líneas y 100 000 caracteres como máximo).") : nil
            return EvaluatedLine(id: index, source: source, kind: kind, quantity: nil, message: message,
                                 status: isReported ? .error : .neutral, dimensionMessage: nil, displayUnit: nil,
                                 isHomogeneous: false, requestsValue: requests, dependencies: [], solutions: nil,
                                 number: numbers[index], advice: nil, citedLines: [], inheritsDisplayUnit: false,
                                 function: nil)
        }
        return NotebookEvaluation(lines: lines, constants: [], variables: [], symbolUnits: [], names: SheetNames())
    }

    private func dimensionNote(_ quantity: Quantity, expression: Expression?) -> (message: String?, isHomogeneous: Bool) {
        guard !quantity.dimension.isDimensionless else { return (nil, false) }
        let checked = expression?.checksHomogeneity == true
        let label = checked ? localized("Homogène", en: "Homogeneous", es: "Homogénea")
            : localized("Dimension", en: "Dimension", es: "Dimensión")
        return ("\(label) · \(quantity.dimension.formatted)", checked)
    }
}

/// What evaluating a line gave, before the advice on how it was read.
struct LineOutcome {
    var status: LineStatus
    var quantity: Quantity?
    var message: String?
    var dimensionMessage: String?
    var isHomogeneous = false
    var displayUnit: DisplayUnit?
    var inheritsDisplayUnit = false
    var solutions: EquationSolutions?
    /// The lines that `message` names.
    var citedLines: [Int] = []
    /// True when the line has no value; an equality that does not hold has one.
    var isFailure = false

    init(status: LineStatus, quantity: Quantity? = nil, message: String? = nil, dimensionMessage: String? = nil,
         isHomogeneous: Bool = false, displayUnit: DisplayUnit? = nil, inheritsDisplayUnit: Bool = false,
         solutions: EquationSolutions? = nil, citedLines: [Int] = [], isFailure: Bool = false) {
        self.status = status
        self.quantity = quantity
        self.message = message
        self.dimensionMessage = dimensionMessage
        self.isHomogeneous = isHomogeneous
        self.displayUnit = displayUnit
        self.inheritsDisplayUnit = inheritsDisplayUnit
        self.solutions = solutions
        self.citedLines = citedLines
        self.isFailure = isFailure
    }
}

struct ParsedLine {
    let id: Int
    /// The number shown beside the line, which messages use.
    let number: Int
    let syntax: LineSyntax
    var source: String { syntax.source }
    var kind: LineKind = .expression
    var name: String?
    var left: Expression?
    var right: Expression?
    var issue: CalculationError?
    /// Set for `f(x) = …`, whose formula is `functionBody` rather than `left`.
    var function: SheetFunction?
    var functionBody: Expression?
    /// The expressions of the line as they were read, for the advice.
    private(set) var members: [ParsedMember] = []
    /// The unit after the arrow, as it was read.
    private(set) var target: ParsedMember?
    /// The name that `vitesse moyenne = 12 m/s` meant to declare: `vitesse_moyenne`.
    private(set) var joinedName: String?
    /// The unit after the arrow. Its problems fail this line only: dependents
    /// read `issue`, never `conversionIssue`.
    var conversion: Expression?
    var conversionSymbol = ""
    var conversionIssue: CalculationError?
    /// Set for `name = ? unit`: the engine solves for `name` from one relation.
    var unknown: UnknownSpec?
    /// The unit of a declared literal, such as km/h in `v = 90 km/h`.
    private(set) var literalUnit: DisplayUnit?
    /// A final `=` asks to show the value. Ignored on an equality.
    private let requestsResult: Bool
    private let requestsConversionOrUnknown: Bool
    var dependencies: Set<String> = []

    /// Whether the line asks to show its value; nothing is requested of notes and blank lines.
    var requestsValue: Bool {
        guard kind != .empty, kind != .comment, function == nil else { return false }
        return (requestsResult && kind != .equation) || requestsConversionOrUnknown
    }

    init(id: Int, number: Int, syntax: LineSyntax, names: SheetNames) {
        self.id = id
        self.number = number
        self.syntax = syntax
        requestsResult = syntax.requestsResult
        requestsConversionOrUnknown = syntax.arrowRange != nil || syntax.unknownUnit != nil
        if syntax.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            kind = syntax.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .empty : .comment
            return
        }
        parseConversion(syntax)

        do {
            guard !syntax.source[syntax.bodyRange].allSatisfy(\.isWhitespace) else {
                throw CalculationError.invalid(localized(
                    "Il manque l’expression à convertir avant →.",
                    en: "The expression to convert is missing before →.",
                    es: "Falta la expresión que convertir antes de →."))
            }
            if let unit = syntax.unitInParentheses {
                throw CalculationError.invalid(localized(
                    "→ convertit le résultat de la ligne, pas une partie du calcul. Pour un nombre de \(unit), divisez par 1 \(unit).",
                    en: "→ converts the result of the line, not a part of it. For a number of \(unit), divide by 1 \(unit).",
                    es: "→ convierte el resultado de la línea, no una parte del cálculo. Para un número de \(unit), divide entre 1 \(unit)."))
            }
            if let separator = syntax.separatorRange {
                try parseSides(separator, names: names)
            } else {
                left = try parse(syntax.bodyRange, role: .unknown, names: names)
            }
        } catch let error as CalculationError {
            issue = error
        } catch {
            issue = .invalid(error.localizedDescription)
        }
    }

    private mutating func parseSides(_ separator: Range<String.Index>, names: SheetNames) throws {
        let source = syntax.source
        let (before, after) = (syntax.bodyRange.lowerBound..<separator.lowerBound, separator.upperBound..<syntax.bodyRange.upperBound)
        if let declared = syntax.definitionName {
            kind = .definition
            name = names.spelling(of: declared)
        } else if let defined = SheetFunction(definedBy: syntax), names.functions[defined.name] != nil {
            kind = .definition
            function = defined
        }
        if syntax.separatorCount > 1 {
            throw CalculationError.invalid(localized(
                "Une ligne doit contenir une seule déclaration ou égalité.",
                en: "A line can only hold one declaration or equality.",
                es: "Una línea debe contener una sola declaración o igualdad."))
        }
        let isRightEmpty = source[after].allSatisfy(\.isWhitespace)
        if let declared = name ?? function?.signature {
            guard !isRightEmpty else { throw CalculationError.invalid(localized(
                "Il manque la valeur de « \(declared) » après le signe =.",
                en: "The value of “\(declared)” is missing after the = sign.",
                es: "Falta el valor de «\(declared)» después del signo =.")) }
            if let unit = syntax.unknownUnit {
                unknown = try UnknownSpec(unit: unit)
            } else if let function {
                functionBody = try parse(after, role: .unknown, names: names.inside(function))
            } else {
                left = try parse(after, role: Temperature.namesDifference(declared) ? .difference : .temperature,
                                 names: names.declaring(declared))
            }
            return
        }
        if source[separator] == "=", syntax.separatorCount == 1, let joined = names.joinedName(String(source[before])) {
            kind = .definition
            joinedName = joined
            throw CalculationError.invalid(localized(
                "Un nom s’écrit sans espace ni tiret, par exemple \(joined).",
                en: "A name has no spaces or hyphens, for example \(joined).",
                es: "Un nombre se escribe sin espacios ni guiones, por ejemplo \(joined)."))
        }
        kind = .equation
        guard !source[before].allSatisfy(\.isWhitespace), !isRightEmpty else {
            throw CalculationError.invalid(localized(
                "Une égalité nécessite une expression de chaque côté.",
                en: "An equality needs an expression on each side.",
                es: "Una igualdad necesita una expresión a cada lado."))
        }
        if source[separator] == "=", source[source.index(before: separator.lowerBound)] == "!" {
            throw CalculationError.invalid(localized(
                "Utilisez == pour comparer ; ≠ n’est pas pris en charge.",
                en: "Use == to compare; ≠ is not supported.",
                es: "Usa == para comparar; ≠ no se admite."))
        }
        left = try parse(before, role: .inner, names: names)
        right = try parse(after, role: .inner, names: names)
    }

    /// Parses a part of the line. Columns in its errors count from the start of the line.
    private mutating func parse(_ range: Range<String.Index>, role: Temperature.Role, names: SheetNames) throws -> Expression {
        let source = syntax.source
        let start = source[range].firstIndex { !$0.isWhitespace } ?? range.lowerBound
        let text = source[start..<range.upperBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let offset = source.distance(from: source.startIndex, to: start)
        var parser = try ExpressionParser(text, origin: offset, names: names)
        // Kept even if the parsing fails, since a correction starts from what was typed.
        members.append(ParsedMember(text: text, offset: offset, sheetNames: names, parser: parser))
        var expression = try parser.parse()
        members[members.count - 1].parser = parser
        if let name {
            // V = 12V: a declaration cannot use its own name, so V is the volt.
            if UnitCatalog.lookup(name) != nil { expression = expression.readingOwnUnit(name) }
            literalUnit = members[members.count - 1].literalUnit(of: expression, names: names, role: role)
        }
        return try Temperature.reading(expression, role: role)
    }

    private mutating func parseConversion(_ syntax: LineSyntax) {
        guard syntax.arrowRange != nil else { return }
        guard syntax.arrowCount == 1 else {
            conversionIssue = .invalid(localized(
                "Une seule conversion → par ligne.",
                en: "Only one → conversion per line.",
                es: "Solo una conversión → por línea."))
            return
        }
        guard let range = syntax.conversionRange, !range.isEmpty else {
            conversionIssue = .invalid(localized(
                "Indiquez l’unité d’affichage après →, par exemple → km/h.",
                en: "Write the display unit after →, for example → km/h.",
                es: "Indica la unidad de visualización después de →, por ejemplo → km/h."))
            return
        }
        do {
            let text = String(syntax.source[range])
            let offset = syntax.source.distance(from: syntax.source.startIndex, to: range.lowerBound)
            var parser = try ExpressionParser(text, origin: offset)
            target = ParsedMember(text: text, offset: offset, sheetNames: SheetNames(), parser: parser)
            let unit = try parser.parse()
            conversion = unit
            conversionSymbol = unit.unitSymbol(typed: text)
        } catch let error as CalculationError {
            conversionIssue = error
        } catch {
            conversionIssue = .invalid(error.localizedDescription)
        }
    }

    /// Replaces the calls to the functions of the sheet by their formulas.
    static func expandCalls(in lines: inout [ParsedLine], names: SheetNames) {
        guard !names.functions.isEmpty else { return }
        var expander = FunctionExpander(lines: lines, names: names)
        for index in lines.indices where lines[index].issue == nil {
            do {
                if let left = lines[index].left { lines[index].left = try expander.expand(left) }
                if let right = lines[index].right { lines[index].right = try expander.expand(right) }
                if let body = lines[index].functionBody { lines[index].functionBody = try expander.expand(body) }
            } catch let error as CalculationError {
                lines[index].issue = error
            } catch {
                lines[index].issue = .invalid(error.localizedDescription)
            }
        }
    }

    /// Reads the unit chains without spaces as names where the sheet gives them all a value.
    static func settleCompactChains(in lines: inout [ParsedLine], isDeclared: (String) -> Bool) {
        for index in lines.indices {
            // V = 5V/m: a declaration cannot use its own name.
            let (name, parameters) = (lines[index].name, lines[index].function?.parameters ?? [])
            func isRead(_ symbol: String) -> Bool { symbol != name && isDeclared(symbol) }
            lines[index].left = lines[index].left?.settlingCompactUnits(isDeclared: isRead)
            lines[index].right = lines[index].right?.settlingCompactUnits(isDeclared: isRead)
            lines[index].functionBody = lines[index].functionBody?.settlingCompactUnits { parameters.contains($0) || isRead($0) }
        }
    }

    /// The unit requested for this result, checked against the result's dimension.
    /// `isDifference` is only asked for a unit whose zero is not the absolute zero.
    func displayUnit(for quantity: Quantity, isDifference: () -> Bool) throws -> DisplayUnit? {
        if let conversionIssue { throw conversionIssue }
        guard let conversion else { return nil }
        let unit = try NotebookEngine.displayUnit(conversion, symbol: conversionSymbol, for: quantity.dimension,
                                                  isDifference: isDifference)
        guard unit.number(of: quantity.value).isFinite else {
            throw CalculationError.invalid(localized(
                "Le résultat converti dépasse la plage numérique.",
                en: "The converted result is out of range.",
                es: "El resultado convertido está fuera del intervalo numérico."))
        }
        return unit
    }

    func result(_ outcome: LineOutcome, advice: LineAdvice?) -> EvaluatedLine {
        var cited = outcome.citedLines
        for line in advice?.citedLines ?? [] where !cited.contains(line) { cited.append(line) }
        return EvaluatedLine(id: id, source: syntax.typed, kind: kind, quantity: outcome.quantity,
                             message: outcome.message, status: outcome.status, dimensionMessage: outcome.dimensionMessage,
                             displayUnit: outcome.displayUnit, isHomogeneous: outcome.isHomogeneous,
                             requestsValue: requestsValue, dependencies: dependencies, solutions: outcome.solutions,
                             number: kind == .empty ? nil : number, advice: advice, citedLines: cited.filter { $0 != id },
                             inheritsDisplayUnit: outcome.inheritsDisplayUnit, function: function)
    }

    /// The name this line asks for alone, as in `x =` or `x → cm`.
    var requestedName: String? {
        guard kind == .expression, right == nil, requestsValue, case .identifier(let name)? = left else { return nil }
        return name
    }
}

extension Expression {
    /// The symbol of a unit as it was typed, `kg*m^2/s^2` with its dots and its superscripts. `° C` and
    /// `℃` become °C, which the catalogue knows.
    fileprivate func unitSymbol(typed text: String) -> String {
        switch self {
        case .unit(let name), .identifier(let name):
            return UnitCatalog.lookup(text) == nil ? name : text
        default:
            let powers = text.replacing(/\^(?:\((-?\d+)\)|(-?\d+)(?![.,]?\d))/) { Dimension.superscript(String($0.1 ?? $0.2 ?? "")) }
            return powers.replacingOccurrences(of: "*", with: "·")
        }
    }
}

extension ParsedMember {
    /// The unit of `90 km/h`, or the first unit of `1 h 30 min`, when that is the whole expression.
    func literalUnit(of expression: Expression, names: SheetNames, role: Temperature.Role) -> DisplayUnit? {
        var node = expression
        while case .unary(_, let operand) = node { node = operand }
        let units: Expression, symbol: String
        if case .function(Expression.mixedUnits, let parts) = node {
            guard case .binary(.multiply, _, let first)? = parts.first, case .unit(let name) = first else { return nil }
            (units, symbol) = (first, name)
        } else {
            // The powers of ten of 1,5 × 10⁸ km come before the unit.
            while case .binary(.multiply, let amount, let rest) = node, amount.isNumericExpression { node = rest }
            guard MathNotation.isUnitExpression(node), let range = parser.unitRange else { return nil }
            if case .compactUnits(let chain) = node {
                guard case .compactUnits = chain.compactReading(isDeclared: names.isVariable) else { return nil }
                units = chain
            } else {
                units = node
            }
            symbol = units.unitSymbol(typed: String(Array(text)[range]))
        }
        guard let size = try? NotebookEngine.standaloneQuantity(units), size.value.isFinite, size.value > 0 else { return nil }
        return DisplayUnit(symbol: symbol, scale: size.value,
                           offset: role == .difference ? 0 : Temperature.zero(of: symbol) ?? 0)
    }
}

/// The unit written after `?` in `v = ? m/s`: it fixes the unknown's dimension
/// and the unit in which the solution is searched and shown.
struct UnknownSpec {
    /// As typed, with `·` for `*`; empty for a dimensionless unknown.
    let symbol: String
    let unit: Quantity

    init(unit text: String) throws {
        guard !text.isEmpty else {
            symbol = ""
            unit = Quantity(value: 1)
            return
        }
        guard let quantity = NotebookEngine.unitQuantity(of: text), quantity.value.isFinite, quantity.value > 0 else {
            throw CalculationError.invalid(localized(
                "L’unité « \(text) » de l’inconnue n’est pas reconnue. Écrivez seulement une unité, par exemple v = ? m/s.",
                en: "The unit “\(text)” of the unknown is not recognized. Write only a unit, for example v = ? m/s.",
                es: "No se reconoce la unidad «\(text)» de la incógnita. Escribe solo una unidad, por ejemplo v = ? m/s."))
        }
        var parser = try ExpressionParser(text)
        symbol = try parser.parse().unitSymbol(typed: text)
        unit = quantity
    }

    /// The solution that the sheet uses: the smallest positive one, or the closest to zero without any. An angle is
    /// always the closest to zero, as arcsin and arctan give it: a phase of −45° rather than 135°.
    func principal(of solutions: [Double]) -> Double? {
        let first = solutions.filter { $0 > 0 }.min() ?? solutions.max()
        guard let first, halfTurn != nil else { return first }
        // With cos(φ) == 0,5, there is one at the same distance on both sides.
        return solutions.reduce(first) { abs($1) < abs($0) * (1 - 1e-9) ? $1 : $0 }
    }

    /// Half a turn in this unit, when it is one of angle.
    var halfTurn: Double? {
        guard unit.dimension.isDimensionless, ["°", "deg", "rad", "tr"].contains(where: symbol.hasSuffix) else { return nil }
        return .pi / unit.value
    }

    /// The solution is shown in the unit that was asked for.
    func displayUnit(isDifference: Bool) -> DisplayUnit? {
        symbol.isEmpty ? nil : DisplayUnit(symbol: symbol, scale: unit.value,
                                           offset: isDifference ? 0 : Temperature.zero(of: symbol) ?? 0)
    }

    /// A solution found in this unit, as a remark writes it.
    func formatted(_ value: Double, isDifference: Bool) -> String {
        QuantityFormatter.string(Quantity(value: value * unit.value, dimension: unit.dimension),
                                 in: displayUnit(isDifference: isDifference) ?? DisplayUnit(symbol: "", scale: 1))
            .trimmingCharacters(in: .whitespaces)
    }
}

/// A catalogue entry that an undeclared name resolved to.
struct Used {
    let key: String
    var constant: ConstantDefinition?
    var unit: UnitDefinition?

    init(_ constant: ConstantDefinition) {
        key = "c:" + constant.id
        self.constant = constant
    }

    init(_ unit: UnitDefinition) {
        key = "u:" + unit.id
        self.unit = unit
    }
}

final class Resolver {
    private var definitions: [String: [ParsedLine]] = [:]
    private var visiting: [String] = []
    private var failures: [String: CalculationError] = [:]
    /// Constants and symbol units met while evaluating each remembered
    /// declaration. Replaying them on a cache hit lists them in order of first
    /// use in the sheet.
    private var constantTrails: [String: [Used]] = [:]
    /// Symbols met by the evaluations in progress, innermost last.
    private var trails: [[Used]] = [[]]
    private(set) var orderedNames: [String] = []
    private(set) var cache: [String: Measured] = [:]
    private let lines: [ParsedLine]
    /// The unknown being solved, so that a second one met meanwhile can be reported.
    private var solving: String?
    private var nestedUnknown: String?
    /// What was found besides the value: the other root, or a warning.
    private(set) var unknownNotes: [String: String] = [:]
    /// Names asked for alone (`x =`) that nothing declares and no catalogue knows:
    /// each is solved from the one equation that contains it.
    private let implicitUnknowns: Set<String>
    /// Every solution found for an implicit unknown, for its `x =` lines.
    private(set) var solutionSets: [String: EquationSolutions] = [:]

    var usedConstants: [ConstantDefinition] { trails[0].compactMap(\.constant) }
    var usedUnits: [UnitDefinition] { trails[0].compactMap(\.unit) }

    init(lines: [ParsedLine], implicitUnknowns: Set<String> = []) {
        self.lines = lines
        self.implicitUnknowns = implicitUnknowns
        for line in lines {
            guard let name = line.name else { continue }
            if definitions[name] == nil { orderedNames.append(name) }
            definitions[name, default: []].append(line)
        }
    }

    /// The names asked for alone (`x =`) that the sheet leaves unknown. T after
    /// P * V = n * R * T is one, rather than the tesla: an equation reads it,
    /// directly or through a declaration.
    static func implicitUnknowns(in lines: [ParsedLine], names: SheetNames) -> Set<String> {
        let requested = Set(lines.compactMap(\.requestedName).filter { name in
            !names.variables.contains(name) && ConstantCatalog.lookup(name) == nil
                && !ExpressionParser.isFunctionName(name) && !ExpressionParser.isUnitSign(name)
        })
        guard requested.contains(where: { UnitCatalog.lookup($0) != nil }) else { return requested }
        /// The names an expression reads, with the symbols of a chain that could be names.
        func readNames(_ expression: Expression) -> [String] {
            var found = references(in: expression)
            for chain in compactChains(in: expression) {
                if case .compactUnits = chain.compactReading(isDeclared: { requested.contains($0) || names.variables.contains($0) }) { continue }
                found += chain.unitSymbols
            }
            return found
        }
        var formulas: [String: [String]] = [:]
        for line in lines { if let name = line.name, let left = line.left { formulas[name, default: []] += readNames(left) } }
        var reached = Set<String>()
        var pending = lines.filter { $0.kind == .equation }.flatMap { [$0.left, $0.right].compactMap { $0 }.flatMap(readNames) }
        while let next = pending.popLast() {
            if reached.insert(next).inserted { pending += formulas[next] ?? [] }
        }
        return requested.filter { UnitCatalog.lookup($0) == nil || reached.contains($0) }
    }

    /// The unit chains without spaces, such as `m/s` in 5m/s, found without recursion.
    private static func compactChains(in expression: Expression) -> [Expression] {
        var chains: [Expression] = []
        var pending = [expression]
        while let next = pending.popLast() {
            switch next {
            case .compactUnits(let units): chains.append(units)
            case .unary(_, let argument), .factorial(let argument): pending.append(argument)
            case .function(_, let arguments): pending.append(contentsOf: arguments)
            case .binary(_, let left, let right): pending.append(contentsOf: [right, left])
            case .number, .identifier, .unit: break
            }
        }
        return chains
    }

    /// Resolves each declaration after the declarations it uses, with an
    /// explicit stack. Later lookups hit the cache, so declaration order never
    /// consumes the depth budget and recursion stays shallow. An unknown comes
    /// between what its equation reads and what depends on it: solved from the
    /// middle of a nested formula, it would need too large a stack.
    func resolveDeclarations() {
        var finished: [String: Bool] = [:] // false while its dependencies are pending
        func settle(_ name: String) {
            trails.append([])
            _ = try? resolve(name, depth: 0)
            trails.removeLast()
        }
        func settleAll(_ names: [String]) {
            for root in names {
                var stack = [(name: root, isReady: false)]
                while let entry = stack.popLast() {
                    if entry.isReady {
                        settle(entry.name)
                        finished[entry.name] = true
                        continue
                    }
                    guard finished[entry.name] == nil, definitions[entry.name]?.count == 1,
                          let expression = definitions[entry.name]?.first?.left else { continue }
                    finished[entry.name] = false
                    stack.append((entry.name, true))
                    for name in Self.references(in: expression) where finished[name] == nil {
                        stack.append((name, false))
                    }
                }
            }
        }
        let unknowns = orderedNames.filter { definitions[$0]?.count == 1 && definitions[$0]?[0].unknown != nil } + implicitUnknowns.sorted()
        var dependents = Set(unknowns), pending = unknowns
        while let next = pending.popLast() {
            for reader in readers[next] ?? [] where dependents.insert(reader).inserted { pending.append(reader) }
        }
        settleAll(orderedNames.filter { !dependents.contains($0) })
        unknowns.forEach(settle)
        settleAll(orderedNames)
    }

    /// For each line, the declared names it reads and everything those read in turn.
    /// The unknown `v = ? m/s` reads what the relations that contain it read.
    /// The transitive reads of each declared name are computed once (see `closures(of:)`)
    /// and united per line.
    func dependencies() -> [Set<String>] {
        var reads: [String: Set<String>] = [:]
        func declared(_ expressions: [Expression]) -> Set<String> {
            var names = Set<String>()
            for expression in expressions {
                for name in Self.references(in: expression) where definitions[name] != nil { names.insert(name) }
            }
            return names
        }
        // Once for each unknown, which many lines may read.
        var solving: [String: Set<String>] = [:]
        func unknownReads(of name: String) -> Set<String> {
            if let names = solving[name] { return names }
            let names = relationReads(of: name)
            solving[name] = names
            return names
        }
        for (name, declarations) in definitions {
            var found = Set<String>()
            for declaration in declarations {
                if let expression = declaration.left { found.formUnion(declared([expression])) }
                if declaration.unknown != nil { found.formUnion(unknownReads(of: name)) }
            }
            reads[name] = found
        }
        let closure = Self.closures(of: reads)
        return lines.map { line in
            guard line.kind != .empty, line.kind != .comment else { return [] }
            var direct = declared([line.left, line.right].compactMap { $0 })
            if let name = line.name, line.unknown != nil { direct.formUnion(unknownReads(of: name)) }
            if let body = line.functionBody {
                direct.formUnion(declared([body]).subtracting(line.function?.parameters ?? []))
            }
            for expression in [line.left, line.right].compactMap({ $0 }) {
                for name in Self.references(in: expression) where implicitUnknowns.contains(name) {
                    direct.formUnion(unknownReads(of: name))
                }
            }
            var result = Set<String>()
            for name in direct where !result.contains(name) {
                // A closure is transitively closed: a name already in `result` brought its own reads.
                result.insert(name)
                if let reached = closure[name] { result.formUnion(reached) }
            }
            // A declaration is not its own dependency, even through a cycle.
            if line.kind == .definition, let name = line.name { result.remove(name) }
            return result
        }
    }

    /// For each name, everything reachable through `reads` in one step or more; a name is in
    /// its own closure only on a cycle. Strongly connected components are found with an
    /// explicit stack (Tarjan), so a component shares one closure and cycles end.
    private static func closures(of reads: [String: Set<String>]) -> [String: Set<String>] {
        var order: [String: Int] = [:], low: [String: Int] = [:]
        var open: [String] = [], isOpen = Set<String>()
        var result: [String: Set<String>] = [:]
        for root in reads.keys where order[root] == nil {
            var frames: [(name: String, next: [String], position: Int)] = []
            func visit(_ name: String) {
                order[name] = order.count
                low[name] = order[name]
                open.append(name)
                isOpen.insert(name)
                frames.append((name, Array(reads[name] ?? []), 0))
            }
            visit(root)
            while !frames.isEmpty {
                let top = frames.count - 1
                let (name, next, position) = frames[top]
                if position < next.count {
                    frames[top].position += 1
                    let successor = next[position]
                    if order[successor] == nil {
                        visit(successor)
                    } else if isOpen.contains(successor) {
                        low[name] = min(low[name]!, order[successor]!)
                    }
                    continue
                }
                frames.removeLast()
                if let parent = frames.last?.name { low[parent] = min(low[parent]!, low[name]!) }
                guard low[name] == order[name] else { continue }
                var members = Set<String>()
                while let member = open.popLast() {
                    isOpen.remove(member)
                    members.insert(member)
                    if member == name { break }
                }
                var reached = Set<String>()
                if members.count > 1 || reads[name]?.contains(name) == true { reached = members }
                for member in members {
                    for successor in reads[member] ?? [] where !members.contains(successor) && !reached.contains(successor) {
                        reached.insert(successor)
                        reached.formUnion(result[successor] ?? [])
                    }
                }
                for member in members { result[member] = reached }
            }
        }
        return result
    }

    /// The declared names read by the relations (`==` lines) that contain an unknown
    /// or one of the declarations that depend on it.
    private func relationReads(of name: String) -> Set<String> {
        let family = Set(dependents(of: name) + [name])
        var names = Set<String>()
        for line in lines where line.kind == .equation {
            guard let left = line.left, let right = line.right else { continue }
            let references = Self.references(in: left) + Self.references(in: right)
            guard !family.isDisjoint(with: references) else { continue }
            for reference in references where definitions[reference] != nil { names.insert(reference) }
        }
        return names
    }

    // resolve, reference and measure call one another for every dependency
    // and every level of an expression: diagnostics and arithmetic live in
    // separate functions to keep these stack frames small.

    func resolve(_ name: String, depth: Int) throws -> Measured {
        if let value = cache[name] {
            note(constantTrails[name] ?? [])
            return value
        }
        if let failure = failures[name] {
            note(constantTrails[name] ?? [])
            throw failure
        }
        guard definitions[name] != nil else {
            return implicitUnknowns.contains(name) ? try resolveUnknown(name, nil) : try catalogValue(name)
        }
        if let declarations = definitions[name], declarations.count == 1, let unknown = declarations[0].unknown {
            return try resolveUnknown(name, unknown)
        }
        let expression = try declaredExpression(name, depth: depth)
        visiting.append(name)
        trails.append([])
        var remembers = false
        defer {
            visiting.removeLast()
            let trail = trails.removeLast()
            if remembers { constantTrails[name] = trail }
            note(trail)
        }
        do {
            let value = try measure(expression, depth: depth + 1)
            cache[name] = value
            remembers = true
            return value
        } catch let error as CalculationError {
            // Entered deeper, a declaration lies on a cycle: its error
            // depends on where evaluation started and is not remembered.
            if depth == 0, !error.isCircular {
                failures[name] = error
                remembers = true
            }
            throw error
        }
    }

    private func declaredExpression(_ name: String, depth: Int) throws -> Expression {
        let declarations = definitions[name] ?? []
        guard declarations.count == 1, let declaration = declarations.first else {
            throw CalculationError.invalid(localized(
                "« \(name) » est déclaré plusieurs fois (lignes \(Self.numbers(declarations))). Gardez une seule déclaration ; pour écrire une équation, utilisez ==.",
                en: "“\(name)” is declared more than once (lines \(Self.numbers(declarations))). Keep a single declaration; to write an equation, use ==.",
                es: "«\(name)» está declarado varias veces (líneas \(Self.numbers(declarations))). Conserva una sola declaración; para escribir una ecuación, usa ==."),
                lines: declarations.map(\.id))
        }
        if let cycleStart = visiting.firstIndex(of: name) {
            let path = (Array(visiting[cycleStart...]) + [name]).joined(separator: " → ")
            throw CalculationError.circular(localized(
                "Dépendance circulaire : \(path).",
                en: "Circular dependency: \(path).",
                es: "Dependencia circular: \(path)."))
        }
        // Declarations resolve bottom-up first, so only a long cycle gets this deep.
        guard depth <= 100 else { throw CalculationError.circular(localized(
            "Dépendances trop imbriquées ou circulaires.",
            en: "The dependencies are circular or nested too deeply.",
            es: "Dependencias circulares o demasiado anidadas.")) }
        if let issue = declaration.issue { throw issue }
        guard let expression = declaration.left else {
            throw CalculationError.invalid(localized(
                "La déclaration de « \(name) » ne contient pas d’expression valide.",
                en: "The declaration of “\(name)” does not contain a valid expression.",
                es: "La declaración de «\(name)» no contiene una expresión válida."))
        }
        return expression
    }

    /// Whether the sheet gives a value to a name, or asks to find it.
    func isDeclared(_ name: String) -> Bool { definitions[name] != nil || implicitUnknowns.contains(name) }

    func declarations(of name: String) -> [ParsedLine] { definitions[name] ?? [] }

    /// Whether the value of a line comes from an unknown, directly or through a declaration.
    func dependsOnUnknown(_ line: ParsedLine) -> Bool {
        var seen = Set<String>()
        var pending = [line.left, line.right].compactMap { $0 }.flatMap(Self.references)
        while let name = pending.popLast() {
            guard seen.insert(name).inserted else { continue }
            if implicitUnknowns.contains(name) { return true }
            for declaration in definitions[name] ?? [] {
                if declaration.unknown != nil { return true }
                if let expression = declaration.left { pending += Self.references(in: expression) }
            }
        }
        return false
    }

    /// Whether an equation contains a name asked for with `x =`, directly or through a declaration.
    func solutionExists(for name: String) -> Bool { !relations(of: name, dependents: dependents(of: name)).isEmpty }

    private func relations(of name: String, dependents: [String]) -> [ParsedLine] {
        let family = Set(dependents + [name])
        return lines.filter { candidate in
            guard candidate.kind == .equation, let left = candidate.left, let right = candidate.right else { return false }
            return !family.isDisjoint(with: Self.references(in: left) + Self.references(in: right))
        }
    }

    /// The numbers of several lines, as a message lists them: `1, 4`.
    private static func numbers(_ lines: [ParsedLine]) -> String {
        lines.map { String($0.number) }.joined(separator: ", ")
    }

    // MARK: - Functions of the sheet

    /// Checks that a definition such as `f(x) = a * x` only uses names that have a value,
    /// since the line itself shows none.
    func checkFunction(_ line: ParsedLine) throws {
        guard let function = line.function, let body = line.functionBody else { return }
        if let first = lines.first(where: { $0.function?.name == function.name }), first.id != line.id {
            throw CalculationError.invalid(localized(
                "\(function.name) est déjà définie ligne \(first.number). Pour écrire une équation, utilisez \(function.signature) == ….",
                en: "\(function.name) is already defined on line \(first.number). To write an equation, use \(function.signature) == ….",
                es: "\(function.name) ya está definida en la línea \(first.number). Para escribir una ecuación, usa \(function.signature) == …."),
                lines: [first.id])
        }
        for name in Self.references(in: body) where !function.parameters.contains(name) {
            guard definitions[name] == nil, !implicitUnknowns.contains(name) else { continue }
            if let missing = missingArgument(of: name) { throw missing }
            if ConstantCatalog.lookup(name) == nil, UnitCatalog.lookup(name) == nil {
                throw CalculationError.invalid(Diagnostics.unknownSymbol(name))
            }
        }
    }

    /// The first line that defines each function.
    private lazy var functionLines = Dictionary(
        lines.compactMap { line in line.function.map { ($0.name, (line: line, function: $0)) } },
        uniquingKeysWith: { first, _ in first })

    /// What is wrong with a function of the sheet that is read without its argument.
    @inline(never)
    private func missingArgument(of name: String) -> CalculationError? {
        guard let (line, function) = functionLines[name] else { return nil }
        let example = "\(name)(\(function.parameters.indices.map { String($0 + 2) }.joined(separator: "; ")))"
        let isPlural = function.parameters.count > 1
        return .invalid(localized(
            "\(name) est une fonction, définie ligne \(line.number). Donnez \(isPlural ? "ses arguments" : "son argument") entre parenthèses, par exemple \(example).",
            en: "\(name) is a function, defined on line \(line.number). Give its argument\(isPlural ? "s" : "") in parentheses, for example \(example).",
            es: "\(name) es una función, definida en la línea \(line.number). Escribe \(isPlural ? "sus argumentos" : "su argumento") entre paréntesis, por ejemplo \(example)."),
            lines: [line.id])
    }

    // MARK: - Temperatures

    /// Whether the value of a line is a difference of temperatures, which `→ °C` shows
    /// without moving its zero.
    func isDifference(_ line: ParsedLine) -> Bool {
        if let name = line.name { return Temperature.namesDifference(name) || temperatureKind(.identifier(name)) == .difference }
        return line.left.map { temperatureKind($0) == .difference } ?? false
    }

    enum TemperatureKind { case temperature, difference, unclear }

    /// What each name stands for, found once.
    private var temperatureKinds: [String: TemperatureKind] = [:]

    /// What an expression in kelvins stands for: T2 - T1 is a difference, T1 + ΔT a
    /// temperature, and P·V/(n·R) may be either.
    func temperatureKind(_ expression: Expression, depth: Int = 0) -> TemperatureKind {
        guard depth <= 60 else { return .unclear }
        switch expression {
        case .identifier(let name):
            if Temperature.namesDifference(name) { return .difference }
            if let known = temperatureKinds[name] { return known }
            guard let declared = definitions[name]?.first?.left, definitions[name]?.count == 1 else { return .temperature }
            // Known before its formula is read, so that a cycle ends.
            temperatureKinds[name] = .temperature
            if temperatureKind(declared, depth: depth + 1) == .difference { temperatureKinds[name] = .difference }
            return temperatureKinds[name] ?? .temperature
        case .unary(_, let argument):
            return temperatureKind(argument, depth: depth + 1)
        case .binary(.subtract, let left, let right):
            let sides = (temperatureKind(left, depth: depth + 1), temperatureKind(right, depth: depth + 1))
            if sides.1 == .difference || Self.isSmallTemperature(right) { return sides.0 }
            return sides == (.temperature, .temperature) ? .difference : .unclear
        case .binary(.add, let left, let right):
            let sides = [temperatureKind(left, depth: depth + 1), temperatureKind(right, depth: depth + 1)]
            return sides.contains(.temperature) ? .temperature : sides.contains(.unclear) ? .unclear : .difference
        case .binary(.multiply, let amount, .unit) where amount.isNumericExpression:
            return .temperature
        case .binary(let operation, let left, let right) where operation == .multiply || operation == .divide:
            // ΔT/2 is still a difference; a mean of temperatures is still one.
            if right.isNumericExpression { return temperatureKind(left, depth: depth + 1) }
            if operation == .multiply, left.isNumericExpression { return temperatureKind(right, depth: depth + 1) }
            return .unclear
        case .function(let name, let arguments) where ["min", "max", "abs"].contains(name):
            return arguments.first.map { temperatureKind($0, depth: depth + 1) } ?? .unclear
        default:
            return .unclear
        }
    }

    /// `T - 10 K` lowers a temperature; `T - 293 K` compares two.
    private static func isSmallTemperature(_ expression: Expression) -> Bool {
        guard case .binary(.multiply, let amount, .unit("K")) = expression, amount.isNumericExpression,
              let value = try? NotebookEngine.standaloneQuantity(amount).value else { return false }
        return abs(value) < 200
    }

    /// The unit that the only declaration of `name` gives its value in: `v = 90 km/h`,
    /// `v = d / t → km/h` or `v = ? km/h`.
    func declaredUnit(of name: String) -> DisplayUnit? {
        guard let declarations = definitions[name], declarations.count == 1, let quantity = cache[name]?.quantity else { return nil }
        let line = declarations[0]
        if line.conversion != nil { return try? line.displayUnit(for: quantity) { isDifference(line) } }
        return line.unknown?.displayUnit(isDifference: Temperature.namesDifference(name)) ?? line.literalUnit
    }

    // MARK: - Unknowns

    /// Declarations that read each name, to find what depends on an unknown.
    private lazy var readers: [String: [String]] = {
        var table: [String: [String]] = [:]
        for (name, declarations) in definitions where declarations.count == 1 {
            guard let expression = declarations[0].left else { continue }
            for reference in Set(Self.references(in: expression)) { table[reference, default: []].append(name) }
        }
        return table
    }()

    /// The declarations that depend on `name`, each after what it reads.
    private func dependents(of name: String) -> [String] {
        var members: Set<String> = [name]
        var pending = [name]
        while let next = pending.popLast() {
            for reader in readers[next] ?? [] where members.insert(reader).inserted { pending.append(reader) }
        }
        members.remove(name)
        var order: [String] = []
        var done = Set<String>()
        for root in members.sorted() {
            var stack = [(name: root, isReady: false)]
            while let entry = stack.popLast() {
                if entry.isReady { order.append(entry.name); continue }
                guard done.insert(entry.name).inserted, let expression = definitions[entry.name]?.first?.left else { continue }
                stack.append((entry.name, true))
                for reference in Self.references(in: expression) where members.contains(reference) && !done.contains(reference) {
                    stack.append((reference, false))
                }
            }
        }
        return order
    }

    private func forget(_ names: [String]) {
        for name in names {
            cache[name] = nil
            failures[name] = nil
            constantTrails[name] = nil
        }
    }

    /// Solves `name = ? unit`, or a name asked for with `name =` (spec nil), from the
    /// one relation that reads it. A separate function keeps `resolve`, which
    /// recurses for every dependency, small.
    @inline(never)
    private func resolveUnknown(_ name: String, _ spec: UnknownSpec?) throws -> Measured {
        if let current = solving, current != name {
            nestedUnknown = name
            throw CalculationError.invalid(localized(
                "Une seule inconnue par relation.",
                en: "Only one unknown per relation.",
                es: "Una sola incógnita por relación."))
        }
        let dependents = dependents(of: name)
        let relations = relations(of: name, dependents: dependents)
        if spec == nil, relations.isEmpty {
            if let missing = missingArgument(of: name) { throw missing }
            throw CalculationError.invalid(localized(
                "Aucune équation ne contient « \(name) ». Donnez sa valeur, par exemple \(name) = 5, ou écrivez une équation, par exemple 2\(name) + 1 = 0.",
                en: "No equation contains “\(name)”. Give its value, for example \(name) = 5, or write an equation, for example 2\(name) + 1 = 0.",
                es: "Ninguna ecuación contiene «\(name)». Da su valor, por ejemplo \(name) = 5, o escribe una ecuación, por ejemplo 2\(name) + 1 = 0."))
        }
        let saved = visiting
        visiting = []
        solving = name
        trails.append([])
        var outcome: Result<Solved, CalculationError>
        do {
            if let spec {
                outcome = .success(try solve(name, spec, relations: relations, dependents: dependents))
            } else {
                outcome = .success(try solveImplicitly(name, relations: relations, dependents: dependents))
            }
        } catch let error as CalculationError {
            outcome = .failure(error)
        } catch {
            outcome = .failure(.invalid(error.localizedDescription))
        }
        solving = nil
        visiting = saved
        forget(dependents)
        cache[name] = nil
        let trail = trails.removeLast()
        let nested = nestedUnknown
        nestedUnknown = nil
        defer { note(trail) }
        switch outcome {
        case .success(let solution):
            cache[name] = solution.value
            constantTrails[name] = trail
            unknownNotes[name] = solution.note
            solutionSets[name] = solution.solutions
            return solution.value
        case .failure(var error):
            if let nested {
                error = Self.severalUnknowns(name, nested)
            }
            if !error.isCircular { failures[name] = error }
            constantTrails[name] = trail
            throw error
        }
    }

    private static func severalUnknowns(_ name: String, _ other: String) -> CalculationError {
        .invalid(localized(
            "La relation de « \(name) » contient aussi l’inconnue « \(other) » : une seule inconnue par relation.",
            en: "The relation for “\(name)” also contains the unknown “\(other)”: only one unknown per relation.",
            es: "La relación de «\(name)» también contiene la incógnita «\(other)»: una sola incógnita por relación."))
    }

    /// Solves `name = ? unit`. Without a unit, an unknown whose relation needs a dimension
    /// takes the one that makes it homogeneous: `c = ?` with 2 kg == c * V.
    private func solve(_ name: String, _ spec: UnknownSpec, relations: [ParsedLine], dependents: [String]) throws -> Solved {
        do {
            let found = try search(name, spec, relations: relations, dependents: dependents)
            return Solved(value: found.value, note: found.note)
        } catch let error as CalculationError {
            guard spec.symbol.isEmpty, relations.count == 1, nestedUnknown == nil else { throw error }
            forget(dependents)
            guard let solved = try? solveImplicitly(name, relations: relations, dependents: dependents),
                  !solved.value.dimension.isDimensionless else { throw error }
            let others = solved.solutions.map { solutions in
                solutions.values.indices.filter { $0 != solutions.principalIndex }.map { solutions.values[$0] }
            } ?? []
            guard !others.isEmpty else { return Solved(value: solved.value, note: solved.note) }
            return Solved(value: solved.value, note: Self.othersNote(others.map { QuantityFormatter.string($0) }))
        }
    }

    private static func othersNote(_ solutions: [String]) -> String {
        let list = solutions.joined(separator: EvalLanguage.listSeparator)
        return solutions.count == 1
            ? localized("Autre solution : \(list).", en: "Other solution: \(list).", es: "Otra solución: \(list).")
            : localized("Autres solutions : \(list).", en: "Other solutions: \(list).", es: "Otras soluciones: \(list).")
    }

    private static var roughNote: String {
        localized("Précision limitée par les erreurs d’arrondi.", en: "Precision limited by rounding errors.",
                  es: "Precisión limitada por los errores de redondeo.")
    }

    /// The speed of a person whose kinetic energy is lost beside their m·c².
    private static var lostSolution: CalculationError {
        .invalid(localized(
            "Aucune solution trouvée : près de zéro, les deux membres ne diffèrent que par des erreurs d’arrondi.",
            en: "No solution found: near zero, the two sides only differ by rounding errors.",
            es: "No se ha encontrado ninguna solución: cerca de cero, los dos lados solo difieren en errores de redondeo."))
    }

    private static var maybeMoreNote: String {
        localized("D’autres solutions sont possibles.", en: "There may be other solutions.", es: "Puede haber otras soluciones.")
    }

    private func search(_ name: String, _ spec: UnknownSpec, relations: [ParsedLine],
                        dependents: [String]) throws -> (value: Measured, note: String?) {
        guard let relation = relations.first, let left = relation.left, let right = relation.right else {
            throw CalculationError.invalid(localized(
                "Aucune relation ne permet de calculer « \(name) ». Ajoutez une ligne avec == qui contient \(name), par exemple 1000 J == 0,5 * m * \(name)².",
                en: "No relation gives “\(name)”. Add a line with == that contains \(name), for example 1000 J == 0.5 * m * \(name)².",
                es: "Ninguna relación permite calcular «\(name)». Añade una línea con == que contenga \(name), por ejemplo 1000 J == 0,5 * m * \(name)²."))
        }
        guard relations.count == 1 else {
            let numbers = Self.numbers(relations)
            throw CalculationError.invalid(localized(
                "Plusieurs relations contiennent « \(name) » (lignes \(numbers)). Gardez une seule relation avec == pour le calculer.",
                en: "Several relations contain “\(name)” (lines \(numbers)). Keep a single relation with == to calculate it.",
                es: "Varias relaciones contienen «\(name)» (líneas \(numbers)). Conserva una sola relación con == para calcularla."),
                lines: relations.map(\.id))
        }
        let others = Set(Self.references(in: left) + Self.references(in: right)).filter {
            $0 != name && definitions[$0]?.count == 1 && definitions[$0]?[0].unknown != nil
        }
        if let other = others.min() { throw Self.severalUnknowns(name, other) }
        let (dimension, scale) = (spec.unit.dimension, spec.unit.value)
        let equation = equation(name, left, right, of: relation, dependents: dependents)
        var firstError: CalculationError?
        let sides: (Double) throws -> (Measured, Measured)? = { [self] trial in
            let probe = trial * scale
            guard probe.isFinite else { return nil }
            let sides: (Measured, Measured)
            do {
                sides = try self.sides(of: equation, with: Quantity(value: probe, dimension: dimension))
            } catch let error as CalculationError {
                firstError = firstError ?? error
                return nil
            }
            guard sides.0.dimension.isEquivalent(to: sides.1.dimension) else {
                let unit = spec.symbol.isEmpty ? localized("sans unité", en: "without a unit", es: "sin unidad") : localized("en \(spec.symbol)", en: "in \(spec.symbol)", es: "en \(spec.symbol)")
                throw CalculationError.invalid(localized(
                    "Équation non homogène : le membre gauche a pour dimension \(sides.0.dimension.formatted), le membre droit \(sides.1.dimension.formatted), avec \(name) \(unit).",
                    en: "The two sides have different dimensions: \(sides.0.dimension.formatted) on the left, \(sides.1.dimension.formatted) on the right, with \(name) \(unit).",
                    es: "Ecuación no homogénea: el lado izquierdo tiene dimensión \(sides.0.dimension.formatted) y el derecho \(sides.1.dimension.formatted), con \(name) \(unit)."))
            }
            return sides
        }
        let isDifference = Temperature.namesDifference(name)
        func othersNote(_ solutions: [Double]) -> String? {
            // No temperature is below absolute zero.
            let isTemperature = spec.displayUnit(isDifference: isDifference).map { $0.offset != 0 } ?? false
            let others = isTemperature ? solutions.filter { $0 >= 0 } : solutions
            return others.isEmpty ? nil : Self.othersNote(others.map { spec.formatted($0, isDifference: isDifference) })
        }
        // A polynomial has all its solutions at once.
        if let exact = try? solveExactly(equation), exact.dimension.isEquivalent(to: dimension) {
            let values = exact.roots.map { $0 / scale }
            let close = values.filter { $0 == 0 || (1e-12...1e12).contains(abs($0)) }
            if let root = spec.principal(of: close), try values.allSatisfy({ value in
                try sides(value).flatMap { Self.difference($0.0, $0.1) } == 0 || isSolution(value, of: equation, sides)
            }) {
                return (Measured(Quantity(value: root * scale, dimension: dimension)), othersNote(values.filter { $0 != root }))
            }
        }
        let found = try roots(of: equation, scale: scale, dimension: dimension, collectsAll: spec.halfTurn != nil, sides: sides)
        guard found.valid > 0 else {
            let reason = firstError?.localizedDescription ?? localized(
                "Aucune valeur n’a pu être calculée.",
                en: "No value could be calculated.",
                es: "No se ha podido calcular ningún valor.")
            throw CalculationError.invalid(localized(
                "La relation de la ligne \(relation.number) ne peut pas être évaluée pour « \(name) » : \(reason)",
                en: "The relation on line \(relation.number) cannot be evaluated for “\(name)”: \(reason)",
                es: "La relación de la línea \(relation.number) no se puede evaluar para «\(name)»: \(reason)"),
                lines: [relation.id])
        }
        if found.isAlwaysZero { throw Self.identity(name, relation) }
        let solutions = spec.halfTurn == nil ? [found.negative, found.isZeroRoot ? 0 : nil, found.positive].compactMap { $0 } : found.roots
        guard let root = spec.principal(of: solutions) else {
            if found.isLost { throw Self.lostSolution }
            let unit = spec.symbol.isEmpty ? "" : " " + spec.symbol
            throw CalculationError.invalid(localized(
                "Aucune solution trouvée entre 10⁻¹² et 10¹²\(unit).",
                en: "No solution found between 10⁻¹² and 10¹²\(unit).",
                es: "No se ha encontrado ninguna solución entre 10⁻¹² y 10¹²\(unit)."))
        }
        var rest = solutions.filter { $0 != root }
        if let halfTurn = spec.halfTurn {
            // Those of the same turn say the most: a ball falls at the same place thrown at 24° or at 66°.
            let closest = rest.sorted { abs($0) < abs($1) }
            let sameTurn = closest.filter { abs($0) <= halfTurn * (1 + 1e-9) }
            rest = (sameTurn.isEmpty ? closest.prefix(1) : sameTurn.prefix(3)).sorted()
        }
        var notes = [othersNote(rest)].compactMap { $0 }
        if try isRough(root, sides) { notes.insert(Self.roughNote, at: 0) }
        if found.hasMore || rest.count + 1 < solutions.count {
            if !found.isThorough {
                notes.append(Self.maybeMoreNote)
            } else if rest.allSatisfy({ abs(root) <= abs($0) * (1 + 1e-9) }) {
                notes.append(localized(
                    "D’autres solutions sont possibles ; la plus proche de zéro est affichée.",
                    en: "There may be other solutions; the one closest to zero is shown.",
                    es: "Puede haber otras soluciones; se muestra la más cercana a cero."))
            } else {
                notes.append(localized(
                    "D’autres solutions sont possibles ; la plus petite solution positive est affichée.",
                    en: "There may be other solutions; the smallest positive one is shown.",
                    es: "Puede haber otras soluciones; se muestra la positiva más pequeña."))
            }
        }
        return (Measured(Quantity(value: root * scale, dimension: dimension)), notes.isEmpty ? nil : notes.joined(separator: " "))
    }

    /// What solving an unknown found: its value for the sheet, a remark, and for a
    /// name asked for with `x =`, every solution.
    struct Solved {
        let value: Measured
        let note: String?
        var solutions: EquationSolutions?
    }

    // MARK: Equations in a name asked for with `x =`

    /// Solves the one equation that contains `name`, directly or through the
    /// declarations that read it: exactly when it is a polynomial in `name`,
    /// numerically otherwise.
    private func solveImplicitly(_ name: String, relations: [ParsedLine], dependents: [String]) throws -> Solved {
        guard relations.count == 1, let relation = relations.first, let left = relation.left, let right = relation.right else {
            let numbers = Self.numbers(relations)
            throw CalculationError.invalid(localized(
                "Plusieurs équations contiennent « \(name) » (lignes \(numbers)). Gardez-en une seule pour le calculer.",
                en: "Several equations contain “\(name)” (lines \(numbers)). Keep only one to calculate it.",
                es: "Varias ecuaciones contienen «\(name)» (líneas \(numbers)). Conserva solo una para calcularla."),
                lines: relations.map(\.id))
        }
        let equation = equation(name, left, right, of: relation, dependents: dependents)
        let found = try solveExactly(equation) ?? solveNumerically(equation)
        let values = found.roots
        // The sheet uses the smallest solution that is not negative, else the one closest to zero.
        let principal = values.indices.filter { values[$0] >= 0 }.min { values[$0] < values[$1] }
            ?? values.indices.max { values[$0] < values[$1] } ?? 0
        let quantities = values.map { Quantity(value: $0, dimension: found.dimension) }
        var notes = found.notes
        if values.count > 1, isUsedElsewhere(name, besides: relation.id, dependents: dependents) {
            notes.append(localized(
                "Les autres lignes utilisent \(name) = \(QuantityFormatter.string(quantities[principal])).",
                en: "The other lines use \(name) = \(QuantityFormatter.string(quantities[principal])).",
                es: "Las demás líneas usan \(name) = \(QuantityFormatter.string(quantities[principal]))."))
        }
        let solutions = values.count > 1 || found.exact != nil
            ? EquationSolutions(values: quantities, exact: found.exact, principalIndex: principal) : nil
        return Solved(value: Measured(quantities[principal]), note: notes.isEmpty ? nil : notes.joined(separator: " "),
                      solutions: solutions)
    }

    private typealias Roots = (roots: [Double], dimension: Dimension, exact: String?, notes: [String])

    /// An equation in one name.
    private struct Equation {
        let name: String
        let relation: ParsedLine
        let left: Expression, right: Expression
        /// The declarations through which it reads the name, each after what it reads.
        let steps: [String]
        /// left − right with those declarations replaced by their formulas, and the same multiplied by the
        /// denominators that contain the name. Nil when they are too long to calculate with.
        let residual: Term?, whole: Term?

        static let maxSize = 400
    }

    private func equation(_ name: String, _ left: Expression, _ right: Expression, of relation: ParsedLine, dependents: [String]) -> Equation {
        let family = Set(dependents)
        var read = Set<String>()
        var pending = Self.references(in: left) + Self.references(in: right)
        while let next = pending.popLast() {
            guard family.contains(next), read.insert(next).inserted, let expression = definitions[next]?.first?.left else { continue }
            pending += Self.references(in: expression)
        }
        var budget = Equation.maxSize
        let difference = (try? substituting(read, in: .binary(.subtract, left, right), chain: 0, budget: &budget)) ?? nil
        let residual = difference.flatMap { Term($0) { $0 }?.simplified }
        let whole = residual?.withoutDenominators(in: name).flatMap { $0.size <= Equation.maxSize ? $0 : nil }
        return Equation(name: name, relation: relation, left: left, right: right, steps: dependents.filter(read.contains),
                        residual: residual, whole: whole)
    }

    /// Both sides of an equation for a value of its name.
    private func sides(of equation: Equation, with value: Quantity) throws -> (Measured, Measured) {
        forget(equation.steps)
        cache[equation.name] = Measured(value)
        for step in equation.steps { _ = try resolve(step, depth: 0) }
        return (try measure(equation.left, depth: 0), try measure(equation.right, depth: 0))
    }

    /// The solutions of an equation that is a polynomial, or that is one once multiplied by its
    /// denominators. Those fit the equation itself: with (x² − 1)/(x − 1) = 0, 1 is none.
    private func solveExactly(_ equation: Equation) throws -> Roots? {
        if let residual = equation.residual, let found = try solvePolynomial(equation.name, residual, relation: equation.relation) {
            return try keeping(found.roots.filter { isAllowed($0, in: equation, dimension: found.dimension) }, of: found, for: equation)
        }
        guard let whole = equation.whole, let found = try solvePolynomial(equation.name, whole, relation: equation.relation) else { return nil }
        return try keeping(found.roots.filter { root in
            try isSolution(root, of: equation) { try? sides(of: equation, with: Quantity(value: $0, dimension: found.dimension)) }
        }, of: found, for: equation)
    }

    private func keeping(_ roots: [Double], of found: Roots, for equation: Equation) throws -> Roots {
        guard roots.count < found.roots.count else { return found }
        guard !roots.isEmpty else { throw Self.noSolution(of: equation.relation) }
        return (roots, found.dimension, nil, [])
    }

    /// Whether an equation can take a root of its simplified form: x²/x = 0 cannot take 0, nor √x² = −4 take −4.
    private func isAllowed(_ root: Double, in equation: Equation, dimension: Dimension) -> Bool {
        let isDefined = { [self] (value: Double) in (try? sides(of: equation, with: Quantity(value: value, dimension: dimension))) != nil }
        guard !isDefined(root) else { return true }
        // Rounded, √2 may be just outside of where √(x² − 2) is defined.
        let step = 1e-9 * (root == 0 ? 1 : abs(root))
        let (before, after) = (isDefined(root - step), isDefined(root + step))
        guard !before, !after else { return before != after }
        // Never defined, it says nothing about its solutions.
        return !(-9...9).contains { isDefined(Foundation.pow(10, Double($0))) || isDefined(-Foundation.pow(10, Double($0))) }
    }

    /// Whether the sides of an equation come together at a root: nearer to it, their difference is smaller,
    /// unlike beside a division by zero. A little farther it is more than their rounding errors: with
    /// exp(x) = 1 + x, 10⁻⁸ is no solution.
    private func isSolution(_ root: Double, of equation: Equation, _ sides: (Double) throws -> (Measured, Measured)?) throws -> Bool {
        guard let atRoot = try sides(root) else { return false }
        guard root != 0 else { return try Self.difference(atRoot.0, atRoot.1) == 0 && isZeroSolution(of: equation, atRoot, sides) }
        var isLost = true
        // From closer for a wave so short that the first step crosses it, or a root that almost touches a division by zero.
        for step in [1e-4, 1e-7, 1e-10] {
            var isApart = false, isCloser = false
            for direction in [-1.0, 1.0] {
                guard let far = try sides(root + direction * step * root),
                      let near = try sides(root + direction * step / 100 * root) else { continue }
                if let distant = Self.difference(far.0, far.1, tolerance: 100), distant != 0 { isApart = true }
                if abs(near.0.value - near.1.value) <= abs(far.0.value - far.1.value) / 2 { isCloser = true }
            }
            if isApart && isCloser { return true }
            if isApart { isLost = false }
        }
        // Added to 1, the root of ln(1 + x) = 10⁻¹⁰ only keeps a few digits: the sides cross a little farther.
        return try isLost && [1e-3, 1e-2, 1e-1].contains { step in
            guard let before = try sides(root * (1 - step)).flatMap({ Self.difference($0.0, $0.1) }),
                  let after = try sides(root * (1 + step)).flatMap({ Self.difference($0.0, $0.1) }) else { return false }
            return before * after < 0
        }
    }

    /// Whether the digits shown of a solution are more than its rounding errors allow.
    private func isRough(_ root: Double, _ sides: (Double) throws -> (Measured, Measured)?) throws -> Bool {
        let beside = try (root == 0 ? [] : [1 - 5e-6, 1 + 5e-6]).compactMap { try sides(root * $0) }
        // With round(x) = 3, the sides are exactly the same all around.
        return beside.count == 2 && beside.allSatisfy { Self.difference($0.0, $0.1) == 0 } && beside.contains { $0.0.value != $0.1.value }
    }

    /// Whether zero is a solution when the sides are the same there but for their rounding errors. 1000 J are lost
    /// beside the m·c² of a person: that does not make their speed zero.
    private func isZeroSolution(of equation: Equation, _ atZero: (Measured, Measured),
                                _ sides: (Double) throws -> (Measured, Measured)?) throws -> Bool {
        // What is on both sides goes away before it is rounded.
        if let rest = equation.residual?.zeroing(equation.name).simplified, let value = try? measure(rest.expression, depth: 0),
           let difference = Self.difference(value, Measured(Quantity(value: 0))), difference != 0 { return false }
        let (left, right) = (atZero.0.value, atZero.1.value)
        if abs(left - right) <= 1e-15 * max(abs(left), abs(right)) { return true }
        // Else it is so close to zero that it can be shown as zero.
        return try [-1e-6, 1e-6].contains { value in
            try sides(value).flatMap { Self.difference($0.0, $0.1) }.map { $0 != 0 } ?? false
        }
    }

    /// The difference of two sides, zero when it is below their rounding errors.
    private static func difference(_ left: Measured, _ right: Measured, tolerance: Double = 1) -> Double? {
        let difference = left.value - right.value
        guard difference.isFinite else { return nil }
        let rounding = max(left.scale * unitRoundoff + right.scale * unitRoundoff, 1e-250)
        return abs(difference) <= 8 * tolerance * rounding ? 0 : difference
    }

    private static func identity(_ name: String, _ relation: ParsedLine) -> CalculationError {
        .invalid(localized(
            "L’équation de la ligne \(relation.number) est vérifiée pour toute valeur de « \(name) » : elle ne permet pas de le calculer.",
            en: "The equation on line \(relation.number) is true for any value of “\(name)”, so it cannot give its value.",
            es: "La ecuación de la línea \(relation.number) se cumple para cualquier valor de «\(name)»: no permite calcularla."),
            lines: [relation.id])
    }

    private static func noSolution(of relation: ParsedLine) -> CalculationError {
        .invalid(localized(
            "L’équation de la ligne \(relation.number) n’a pas de solution.",
            en: "The equation on line \(relation.number) has no solution.",
            es: "La ecuación de la línea \(relation.number) no tiene solución."),
            lines: [relation.id])
    }

    /// The real roots of an equation that is a polynomial in `name` once expanded,
    /// in the order shown; nil when it is not one.
    private func solvePolynomial(_ name: String, _ residual: Term, relation: ParsedLine) throws -> Roots? {
        var budget = 2_000
        guard let expanded = residual.expanded(budget: &budget) else { return nil }
        var groups: [Int: [Term]] = [:]
        let terms: [Term]
        if case .sum(let parts) = expanded { terms = parts } else { terms = [expanded] }
        for term in terms {
            var power = 0
            var rest: [Term] = []
            let factors: [Term]
            if case .product(let inner) = term { factors = inner } else { factors = [term] }
            for factor in factors {
                switch factor {
                case .symbol(name):
                    power += 1
                case .power(.symbol(name), .number(let exponent)) where exponent.isInteger:
                    power += exponent.numerator
                default:
                    guard !factor.contains(symbol: name) else { return nil }
                    rest.append(factor)
                }
            }
            guard abs(power) <= 40 else { return nil }
            groups[power, default: []].append(Term.multiply(rest))
        }
        // Each coefficient takes the sheet's values; a residue of rounding counts as zero.
        var coefficients: [Int: (term: Term, value: Measured)] = [:]
        // In order, so that the message always names the same unknown.
        for (power, parts) in groups.sorted(by: { $0.key < $1.key }) {
            let term = Term.add(parts)
            let value = try measure(term.expression, depth: 0)
            guard value.value != 0, abs(value.value) > value.scale * 1e-10 else { continue }
            coefficients[power] = (term, value)
        }
        guard let high = coefficients.keys.max(), let low = coefficients.keys.min() else { throw Self.identity(name, relation) }
        // With 5/x = 2, the powers are −1 and 0: multiplied by x, 5 = 2x.
        guard high > 0 || low < high else {
            guard high == 0 else { throw Self.noSolution(of: relation) }
            throw CalculationError.invalid(localized(
                "L’équation de la ligne \(relation.number) n’a pas de solution : « \(name) » disparaît en la simplifiant.",
                en: "The equation on line \(relation.number) has no solution: “\(name)” cancels out.",
                es: "La ecuación de la línea \(relation.number) no tiene solución: «\(name)» desaparece al simplificarla."),
                lines: [relation.id])
        }
        guard high > low else {
            // c·xᵏ = 0
            return ([0], .dimensionless, nil, high > 1 ? [Self.multiplicityNote(high)] : [])
        }
        // Every term c·xᵏ has the same dimension, dim c + k·D, which fixes D.
        guard let lowest = coefficients[low], let highest = coefficients[high] else { return nil }
        let dimension = (lowest.value.dimension - highest.value.dimension).scaled(by: 1 / Double(high - low))
        let reference = highest.value.dimension + dimension.scaled(by: Double(high))
        for coefficient in coefficients
        where !(coefficient.value.value.dimension + dimension.scaled(by: Double(coefficient.key))).isEquivalent(to: reference) {
            throw CalculationError.invalid(localized(
                "Équation non homogène : aucune dimension de « \(name) » n’accorde tous les termes de la ligne \(relation.number).",
                en: "No dimension of “\(name)” makes all the terms of line \(relation.number) agree.",
                es: "Ecuación no homogénea: ninguna dimensión de «\(name)» hace coincidir todos los términos de la línea \(relation.number)."),
                lines: [relation.id])
        }
        // Lowest degree first; zero roots stay as leading zeros, negative powers are multiplied out.
        let powers = Array(min(low, 0)...high)
        var roots: [(value: Double, multiplicity: Int)]
        var exact: String?
        var complex: String?
        if dimension.isDimensionless, let whole = Self.wholeCoefficients(powers.map { coefficients[$0] }),
           let exactRoots = ExactPolynomialRoots(whole) {
            roots = exactRoots.roots.map { ($0.value, $0.multiplicity) }
            exact = exactRoots.exactSpelling
            complex = exactRoots.complexPair
        } else {
            roots = RealPolynomial.roots(powers.map { coefficients[$0]?.value.value ?? 0 })
        }
        guard !roots.isEmpty else {
            throw CalculationError.invalid(complex.map { complex in
                localized("Aucune solution réelle : les solutions sont complexes, \(name) = \(complex).",
                          en: "No real solution: the solutions are complex, \(name) = \(complex).",
                          es: "Ninguna solución real: las soluciones son complejas, \(name) = \(complex).")
            } ?? localized("Aucune solution réelle.", en: "No real solution.", es: "Ninguna solución real."))
        }
        var notes: [String] = []
        if roots.count == 1, roots[0].multiplicity > 1 { notes.append(Self.multiplicityNote(roots[0].multiplicity)) }
        if let complex { notes.append(localized(
            "Deux autres solutions sont complexes : \(name) = \(complex).",
            en: "Two other solutions are complex: \(name) = \(complex).",
            es: "Otras dos soluciones son complejas: \(name) = \(complex).")) }
        return (roots.map(\.value), dimension, exact, notes)
    }

    /// Coefficients made whole when every one is a small fraction without dimension,
    /// with a positive leading coefficient; nil otherwise.
    private static func wholeCoefficients(_ coefficients: [(term: Term, value: Measured)?]) -> [Int]? {
        var fractions: [Rational] = []
        for coefficient in coefficients {
            guard let coefficient else { fractions.append(.zero); continue }
            guard coefficient.value.dimension.isDimensionless else { return nil }
            if case .number(let rational) = coefficient.term.simplified {
                fractions.append(rational)
            } else if let rational = Rational(exactly: coefficient.value.value, maximumDenominator: 10_000),
                      abs(rational.numerator) <= 1_000_000_000 {
                fractions.append(rational)
            } else {
                return nil
            }
        }
        var multiple = 1
        for fraction in fractions {
            let divisor = Rational.gcd(multiple, fraction.denominator)
            let (next, overflow) = (multiple / divisor).multipliedReportingOverflow(by: fraction.denominator)
            guard !overflow else { return nil }
            multiple = next
        }
        var whole: [Int] = []
        for fraction in fractions {
            guard let scaled = fraction.multiplied(by: Rational(multiple)), scaled.isInteger else { return nil }
            whole.append(scaled.numerator)
        }
        let common = whole.reduce(0) { Rational.gcd($0, $1) }
        guard common > 0, let leading = whole.last, leading != .min else { return nil }
        let sign = leading < 0 ? -1 : 1
        return whole.map { sign * $0 / common }
    }

    private static func multiplicityNote(_ multiplicity: Int) -> String {
        switch multiplicity {
        case 2: localized("Solution double.", en: "Double root.", es: "Solución doble.")
        case 3: localized("Solution triple.", en: "Triple root.", es: "Solución triple.")
        default: localized(
            "Solution de multiplicité \(multiplicity).",
            en: "Root of multiplicity \(multiplicity).",
            es: "Solución de multiplicidad \(multiplicity).")
        }
    }

    /// Scans the magnitudes of an unknown for the roots of its equation, whose `sides` have a value for
    /// some of them. The equation multiplied by its denominators has none of the poles that hide a root
    /// beside them; what it adds is no root.
    private func roots(of equation: Equation, scale: Double, dimension: Dimension, collectsAll: Bool,
                       sides: @escaping (Double) throws -> (Measured, Measured)?) throws -> RootSearch.Outcome {
        let product = equation.whole?.expression
        var isHomogeneous = false
        let difference: (Double, Double) throws -> Double? = { [self] trial, tolerance in
            if product == nil || !isHomogeneous {
                guard let (left, right) = try sides(trial) else { return nil }
                guard product != nil else { return Self.difference(left, right, tolerance: tolerance) }
                isHomogeneous = true
            }
            cache[equation.name] = Measured(Quantity(value: trial * scale, dimension: dimension))
            guard let product, let value = try? measure(product, depth: 0) else { return nil }
            return Self.difference(value, Measured(Quantity(value: 0)), tolerance: tolerance)
        }
        let function: (Double) throws -> Double? = { try difference($0, 1) }
        let isNoise: (Double) throws -> Bool = { try difference($0, 4) == 0 }
        let accepts: (Double) throws -> Bool = { [self] in try isSolution($0, of: equation, sides) }
        var search = RootSearch(collectsAll: collectsAll, accepts: accepts, isNoise: isNoise, function)
        let found = try search.run()
        guard found.valid == 0 else { return found }
        // √(1 − (x − 5)²) only has a value from 4 to 6.
        var closer = RootSearch(collectsAll: collectsAll, density: 16, accepts: accepts, isNoise: isNoise, function)
        return try closer.run()
    }

    private func solveNumerically(_ equation: Equation) throws -> Roots {
        let (name, relation) = (equation.name, equation.relation)
        let dimension = unknownDimension(in: equation) ?? .dimensionless
        var firstError: CalculationError?
        let sides: (Double) throws -> (Measured, Measured)? = { [self] trial in
            let sides: (Measured, Measured)
            do {
                sides = try self.sides(of: equation, with: Quantity(value: trial, dimension: dimension))
            } catch let error as CalculationError {
                firstError = firstError ?? error
                return nil
            }
            guard sides.0.dimension.isEquivalent(to: sides.1.dimension) else {
                throw CalculationError.invalid(localized(
                    "Équation non homogène : le membre gauche a pour dimension \(sides.0.dimension.formatted), le membre droit \(sides.1.dimension.formatted).",
                    en: "The two sides have different dimensions: \(sides.0.dimension.formatted) on the left, \(sides.1.dimension.formatted) on the right.",
                    es: "Ecuación no homogénea: el lado izquierdo tiene dimensión \(sides.0.dimension.formatted) y el derecho \(sides.1.dimension.formatted)."))
            }
            return sides
        }
        let found = try roots(of: equation, scale: 1, dimension: dimension, collectsAll: true, sides: sides)
        guard found.valid > 0 else {
            let reason = firstError?.localizedDescription ?? localized(
                "Aucune valeur n’a pu être calculée.",
                en: "No value could be calculated.",
                es: "No se ha podido calcular ningún valor.")
            throw CalculationError.invalid(localized(
                "L’équation de la ligne \(relation.number) ne peut pas être évaluée pour « \(name) » : \(reason)",
                en: "The equation on line \(relation.number) cannot be evaluated for “\(name)”: \(reason)",
                es: "La ecuación de la línea \(relation.number) no se puede evaluar para «\(name)»: \(reason)"),
                lines: [relation.id])
        }
        if found.isAlwaysZero { throw Self.identity(name, relation) }
        guard !found.roots.isEmpty else {
            if found.isLost { throw Self.lostSolution }
            throw CalculationError.invalid(localized(
                "Aucune solution trouvée pour « \(name) » entre 10⁻¹² et 10¹².",
                en: "No solution found for “\(name)” between 10⁻¹² and 10¹².",
                es: "No se ha encontrado ninguna solución para «\(name)» entre 10⁻¹² y 10¹²."))
        }
        let areClosest = found.roots.count > 6 && found.isThorough
        let closest = found.roots.sorted { abs($0) < abs($1) }.prefix(6).sorted()
        var notes = try closest.contains { try isRough($0, sides) } ? [Self.roughNote] : []
        if areClosest {
            notes.append(localized(
                "D’autres solutions existent ; les six plus proches de zéro sont affichées.",
                en: "There are other solutions; the six closest to zero are shown.",
                es: "Hay más soluciones; se muestran las seis más cercanas a cero."))
        } else if found.hasMore {
            notes.append(Self.maybeMoreNote)
        }
        return (closest, dimension, nil, notes)
    }

    /// The dimension that makes the equation homogeneous for the unknown. Each part
    /// has the dimension A + w·D, where D is the unknown's: a sum, the argument of
    /// a function or an exponent then fixes D. Nil when nothing does.
    private func unknownDimension(in equation: Equation) -> Dimension? {
        typealias Affine = (base: Dimension, weight: Double)
        let none: Affine = (.dimensionless, 0)
        var found: Dimension?
        var known: [String: Affine] = [equation.name: (.dimensionless, 1)]
        func agree(_ a: Affine, _ b: Affine) {
            guard found == nil, a.weight != b.weight else { return }
            found = (b.base - a.base).scaled(by: 1 / (a.weight - b.weight))
        }
        /// What a term is made of: an exponent without the unknown is only a number.
        func parts(of term: Term) -> [Term] {
            switch term {
            case .number, .real, .symbol, .unit: []
            case .sum, .product: term.flattened
            case .power(let base, let exponent): exponent.contains(symbol: equation.name) ? [base, exponent] : [base]
            case .function(_, let arguments): arguments
            case .factorial(let argument): [argument]
            }
        }
        func dimension(of term: Term, _ parts: [Affine]) throws -> Affine {
            let first = parts.first ?? none
            switch term {
            case .number, .real:
                return none
            case .symbol(let symbol):
                return try known[symbol] ?? (measure(.identifier(symbol), depth: 0).dimension, 0)
            case .unit(let symbol):
                return (try Self.unit(symbol).dimension, 0)
            case .sum, .function("min", _), .function("max", _):
                parts.dropFirst().forEach { agree(first, $0) }
                return first
            case .product:
                return parts.reduce(none) { ($0.base + $1.base, $0.weight + $1.weight) }
            case .power(_, let exponent) where parts.count == 1:
                let power = try measure(exponent.expression, depth: 0).value
                return (first.base.scaled(by: power), first.weight * power)
            case .function("abs", _):
                return first
            case .function("atan2", _):
                parts.dropFirst().forEach { agree(first, $0) }
                return none
            case .function("cbrt", _):
                return (first.base.scaled(by: 1.0 / 3), first.weight / 3)
            case .function("root", let arguments):
                let index = try measure(arguments[1].expression, depth: 0).value
                return (first.base.scaled(by: 1 / index), first.weight / index)
            case .power, .function, .factorial:
                parts.forEach { agree($0, none) }
                return none
            }
        }
        // Without recursion: the parts of each term before the term itself.
        func dimension(of term: Term) throws -> Affine {
            var pending = [(term: term, isReady: false)], values: [Affine] = []
            while let (next, isReady) = pending.popLast() {
                let parts = parts(of: next)
                if isReady || parts.isEmpty {
                    let value = try dimension(of: next, values.suffix(parts.count))
                    values.removeLast(parts.count)
                    values.append(value)
                } else {
                    pending.append((next, true))
                    pending += parts.reversed().map { ($0, false) }
                }
            }
            return values[0]
        }
        if let residual = equation.residual {
            _ = try? dimension(of: residual)
        } else {
            for step in equation.steps {
                known[step] = definitions[step]?.first?.left.flatMap { Term($0) { $0 } }.flatMap { try? dimension(of: $0.simplified) }
            }
            _ = Term(.binary(.subtract, equation.left, equation.right)) { $0 }.map { try? dimension(of: $0.simplified) }
        }
        return found
    }

    /// The expression with each of `names` replaced by its declared formula, in turn; nil when the
    /// result, which doubles with each name read twice, would be longer than the budget.
    private func substituting(_ names: Set<String>, in expression: Expression, chain: Int, budget: inout Int) throws -> Expression? {
        budget -= 1
        guard budget >= 0, chain <= 60 else { return nil }
        switch expression {
        case .identifier(let name) where names.contains(name):
            return try substituting(names, in: try declaredExpression(name, depth: 0), chain: chain + 1, budget: &budget)
        case .unary(let operation, let argument):
            return try substituting(names, in: argument, chain: chain, budget: &budget).map { .unary(operation, $0) }
        case .binary(let operation, let left, let right):
            guard let left = try substituting(names, in: left, chain: chain, budget: &budget),
                  let right = try substituting(names, in: right, chain: chain, budget: &budget) else { return nil }
            return .binary(operation, left, right)
        case .function(let function, let arguments):
            var replaced: [Expression] = []
            for argument in arguments {
                guard let argument = try substituting(names, in: argument, chain: chain, budget: &budget) else { return nil }
                replaced.append(argument)
            }
            return .function(function, replaced)
        case .factorial(let argument):
            return try substituting(names, in: argument, chain: chain, budget: &budget).map { .factorial($0) }
        case .number, .identifier, .unit, .compactUnits:
            return expression
        }
    }

    /// Whether lines other than the equation and `name =` use the value of `name`.
    private func isUsedElsewhere(_ name: String, besides relationID: Int, dependents: [String]) -> Bool {
        !dependents.isEmpty || lines.contains { line in
            line.id != relationID && line.requestedName != name
                && [line.left, line.right].compactMap { $0 }.contains { Self.references(in: $0).contains(name) }
        }
    }

    /// Names that equations read, for the advice on an unknown name.
    private lazy var equationNames: Set<String> = {
        var names = Set<String>()
        for line in lines where line.kind == .equation {
            for expression in [line.left, line.right].compactMap({ $0 }) { names.formUnion(Self.references(in: expression)) }
        }
        return names
    }()

    private func catalogValue(_ name: String) throws -> Measured {
        // `g` alone is not the gravity in a sheet that defines g(x).
        if let missing = missingArgument(of: name) { throw missing }
        if let constant = ConstantCatalog.lookup(name) {
            note([Used(constant)])
            return Measured(constant.quantity)
        }
        if let unit = UnitCatalog.lookup(name) {
            // 35 % and 30° are notation, like a suffix after a number: not listed.
            if !Self.notationSymbols.contains(unit.id) { note([Used(unit)]) }
            return Measured(unit.quantity)
        }
        if let derivative = derivative(name) { throw derivative }
        throw CalculationError.invalid(Diagnostics.unknownSymbol(name, inEquation: equationNames.contains(name)))
    }

    private static let notationSymbols: Set<String> = ["%", "deg"]

    /// The error of `f'(2)` in a sheet that only defines f.
    private func derivative(_ name: String) -> CalculationError? {
        let primes = name.reversed().prefix(while: ExpressionParser.isPrime).count
        guard primes > 0, let function = lines.lazy.compactMap(\.function).first(where: { $0.name == name.dropLast(primes) }) else { return nil }
        let signature = name + function.signature.dropFirst(function.name.count), parameter = function.parameters.first ?? "x"
        return .invalid(localized(
            "Eval ne calcule pas les dérivées. Définissez \(signature) sur une ligne, par exemple \(signature) = 2\(parameter).",
            en: "Eval does not calculate derivatives. Define \(signature) on a line, for example \(signature) = 2\(parameter).",
            es: "Eval no calcula derivadas. Define \(signature) en una línea, por ejemplo \(signature) = 2\(parameter)."))
    }

    private func note(_ symbols: [Used]) {
        for symbol in symbols where !trails[trails.count - 1].contains(where: { $0.key == symbol.key }) {
            trails[trails.count - 1].append(symbol)
        }
    }

    /// Identifiers in reading order, collected without recursion.
    static func references(in expression: Expression) -> [String] {
        var names: [String] = []
        var pending = [expression]
        while let next = pending.popLast() {
            switch next {
            case .identifier(let name): names.append(name)
            case .unary(_, let argument), .factorial(let argument): pending.append(argument)
            case .function(_, let arguments): pending.append(contentsOf: arguments.reversed())
            case .binary(_, let left, let right): pending.append(contentsOf: [right, left])
            // A chain that names the sheet's variables was settled before (`settleCompactChains`).
            case .number, .unit, .compactUnits: break
            }
        }
        return names
    }

    func measure(_ expression: Expression, depth: Int) throws -> Measured {
        guard depth <= 200 else { throw Self.tooComplex }
        switch expression {
        case .number(let value):
            return Measured(Quantity(value: value))
        case .identifier(let name):
            return try reference(name, depth: depth + 1)
        case .unit(let symbol):
            return try Self.unit(symbol)
        case .unary(let operation, let argument):
            return Self.signed(try measure(argument, depth: depth + 1), negated: operation == .minus)
        case .binary(let operation, let left, let right):
            return try combine(operation, try measure(left, depth: depth + 1), try measure(right, depth: depth + 1),
                               base: left, exponent: right)
        case .function(let function, let arguments):
            return try call(function, arguments, depth: depth)
        case .factorial(let argument):
            return try factorial(try measure(argument, depth: depth + 1))
        case .compactUnits(let units):
            return try attachedUnits(units, depth: depth)
        }
    }

    private func attachedUnits(_ units: Expression, depth: Int) throws -> Measured {
        // The A of 4A is listed, since it may be the name of a variable that is not declared.
        if case .unit(let symbol) = units { return try catalogValue(symbol) }
        return try measure(units, depth: depth + 1)
    }

    private static var tooComplex: CalculationError { .invalid(localized(
        "Expression trop complexe (200 niveaux maximum).",
        en: "The expression is too complex (200 levels at most).",
        es: "Expresión demasiado compleja (200 niveles como máximo).")) }

    private func reference(_ name: String, depth: Int) throws -> Measured {
        do {
            return try resolve(name, depth: depth)
        } catch let error as CalculationError {
            throw attributed(error, to: name)
        }
    }

    /// A declaration's own diagnostic, and its column, belong to its line.
    private func attributed(_ error: CalculationError, to name: String) -> CalculationError {
        guard let declarations = definitions[name], declarations.count == 1, !error.isAttributed else { return error }
        let number = declarations[0].number
        return .dependency(localized(
            "La déclaration de « \(name) » (ligne \(number)) contient une erreur.",
            en: "The declaration of “\(name)” (line \(number)) contains an error.",
            es: "La declaración de «\(name)» (línea \(number)) contiene un error."), lines: [declarations[0].id])
    }

    private static func unit(_ symbol: String) throws -> Measured {
        guard let unit = UnitCatalog.lookup(symbol) else {
            throw CalculationError.invalid(localized(
                "Unité « \(symbol) » inconnue.",
                en: "Unknown unit “\(symbol)”.",
                es: "Unidad «\(symbol)» desconocida."))
        }
        return Measured(unit.quantity)
    }

    private static func signed(_ operand: Measured, negated: Bool) -> Measured {
        Measured(Quantity(value: negated ? -operand.value : operand.value, dimension: operand.dimension),
                 scale: operand.scale)
    }

    private func combine(_ operation: Expression.BinaryOperator, _ lhs: Measured, _ rhs: Measured,
                         base: Expression, exponent: Expression) throws -> Measured {
        let (a, b) = (lhs.value, rhs.value)
        switch operation {
        case .add, .subtract:
            return try add(lhs, rhs, isNegative: operation == .subtract)
        case .multiply:
            let product = a * b
            return try finite(product, dimension: lhs.dimension + rhs.dimension,
                              scale: abs(a) * rhs.scale + abs(b) * lhs.scale
                                  + Self.rounding(product, exact: (-product).addingProduct(a, b) == 0))
        case .divide:
            guard b != 0 else { throw CalculationError.invalid(localized("Division par zéro.", en: "Division by zero.", es: "División por cero.")) }
            let quotient = a / b
            return try finite(quotient, dimension: lhs.dimension - rhs.dimension,
                              scale: (lhs.scale + abs(quotient) * rhs.scale) / abs(b)
                                  + Self.rounding(quotient, exact: (-a).addingProduct(quotient, b) == 0))
        case .power:
            // e^(−t/τ) means the exponential, but e is the elementary charge here.
            if case .identifier("e") = base, definitions["e"] == nil,
               !(exponent.isNumericExpression && Measured.isExactInteger(b)) {
                throw CalculationError.invalid(localized(
                    "Ici, e désigne la charge élémentaire. Pour l’exponentielle, écrivez exp(…) ou euler^(…).",
                    en: "Here, e is the elementary charge. For the exponential, write exp(…) or euler^(…).",
                    es: "Aquí, e es la carga elemental. Para la exponencial, escribe exp(…) o euler^(…)."))
            }
            guard rhs.dimension.isDimensionless else {
                throw CalculationError.invalid(localized(
                    "Un exposant doit être sans dimension.",
                    en: "An exponent must be dimensionless.",
                    es: "Un exponente debe ser adimensional."))
            }
            guard !(a == 0 && b <= 0) else {
                throw CalculationError.invalid(localized(
                    "Zéro ne peut pas être élevé à une puissance nulle ou négative.",
                    en: "Zero cannot be raised to a zero or negative power.",
                    es: "Cero no se puede elevar a una potencia nula o negativa."))
            }
            guard abs(b) <= 10_000 else {
                throw CalculationError.invalid(localized(
                    "Exposant trop grand (valeur absolue maximale : 10 000).",
                    en: "The exponent is too large (10,000 at most in absolute value).",
                    es: "Exponente demasiado grande (valor absoluto máximo: 10 000)."))
            }
            let power = Foundation.pow(a, b)
            // A base known within ε gives aᵇ within |b·aᵇ/a|·ε, or within εᵇ around 0.
            let propagated = a == 0
                ? Foundation.pow(lhs.scale * Self.unitRoundoff, b) / Self.unitRoundoff
                : abs(power) * (abs(b) * lhs.scale / abs(a) + abs(Foundation.log(abs(a))) * rhs.scale)
            let exact = b >= 0 && [a, b, power].allSatisfy(Measured.isExactInteger)
            return try finite(power, dimension: lhs.dimension.scaled(by: b),
                              scale: propagated + Self.rounding(power, exact: exact))
        }
    }

    private func add(_ lhs: Measured, _ rhs: Measured, isNegative: Bool) throws -> Measured {
        guard lhs.dimension.isEquivalent(to: rhs.dimension) else {
            throw CalculationError.invalid(localized(
                "Addition ou soustraction non homogène : impossible de combiner \(lhs.dimension.formatted) et \(rhs.dimension.formatted).",
                en: "Quantities of different dimensions cannot be added or subtracted: \(lhs.dimension.formatted) and \(rhs.dimension.formatted).",
                es: "Suma o resta no homogénea: no se pueden combinar \(lhs.dimension.formatted) y \(rhs.dimension.formatted)."))
        }
        let term = isNegative ? -rhs.value : rhs.value
        let sum = lhs.value + term
        return try finite(sum, dimension: lhs.dimension,
                          scale: lhs.scale + rhs.scale + Self.rounding(sum, exact: Self.isExactSum(lhs.value, term, sum)))
    }

    /// Evaluates the arguments, then applies the function. A separate function
    /// keeps `measure`, which recurses for every nesting level, small.
    private func call(_ function: String, _ arguments: [Expression], depth: Int) throws -> Measured {
        var values: [Measured] = []
        values.reserveCapacity(arguments.count)
        for argument in arguments { values.append(try measure(argument, depth: depth + 1)) }
        if function == Expression.mixedUnits {
            return try values.dropFirst().reduce(values[0]) { try add($0, $1, isNegative: false) }
        }
        return values.count == 1 ? try apply(function, to: values[0]) : try apply(function, to: values)
    }

    private func apply(_ function: String, to argument: Measured) throws -> Measured {
        let x = argument.value
        if function == "sqrt" {
            guard x >= 0 else { throw CalculationError.invalid(localized(
                "La racine carrée nécessite une valeur positive ou nulle.",
                en: "A square root needs a value of zero or more.",
                es: "La raíz cuadrada necesita un valor positivo o nulo.")) }
            let root = Foundation.sqrt(x)
            // An argument known within ε gives √x within min(ε/(2√x), √ε).
            let bound = (argument.scale / Self.unitRoundoff).squareRoot()
            let propagated = root > 0 ? min(argument.scale / (2 * root), bound) : bound
            return try finite(root, dimension: argument.dimension.scaled(by: 0.5),
                              scale: propagated + Self.rounding(root, exact: (-x).addingProduct(root, root) == 0))
        }
        if function == "abs" {
            return Measured(Quantity(value: abs(x), dimension: argument.dimension), scale: argument.scale)
        }
        if function == "cbrt" { return try root(argument, index: 3) }
        guard argument.dimension.isDimensionless else { throw Diagnostics.dimensionalArgument(function) }
        let value: Double
        let slope: Double // |f′(x)| carries the argument's own magnitude.
        var exact = false
        switch function {
        case "sin", "cos", "tan":
            (value, exact) = try Self.trigonometric(function, x)
            // At the top of a wave, the argument's error only counts for its square.
            slope = function == "tan" ? 1 + value * value
                : min(1, max(0, 1 - value * value).squareRoot() + argument.scale * Self.unitRoundoff)
        case "exp":
            value = Foundation.exp(x)
            slope = value
        case "ln", "log", "log10":
            guard x > 0 else { throw CalculationError.invalid(localized(
                "Un logarithme nécessite une valeur strictement positive.",
                en: "A logarithm needs a value greater than zero.",
                es: "Un logaritmo necesita un valor estrictamente positivo.")) }
            value = function == "ln" ? Foundation.log(x) : Foundation.log10(x)
            slope = function == "ln" ? 1 / x : 1 / (x * M_LN10)
        case "asin", "acos":
            guard abs(x) <= 1 else {
                throw CalculationError.invalid(localized(
                    "\(function) nécessite une valeur comprise entre −1 et 1.",
                    en: "\(function) needs a value between −1 and 1.",
                    es: "\(function) necesita un valor entre −1 y 1."))
            }
            value = function == "asin" ? Foundation.asin(x) : Foundation.acos(x)
            slope = 1 / (1 - x * x).squareRoot()
        case "atan":
            value = Foundation.atan(x)
            slope = 1 / (1 + x * x)
        case "sinh", "cosh", "tanh":
            value = function == "sinh" ? Foundation.sinh(x) : function == "cosh" ? Foundation.cosh(x) : Foundation.tanh(x)
            slope = function == "sinh" ? Foundation.cosh(x) : function == "cosh" ? abs(Foundation.sinh(x)) : 1 - value * value
        case "floor", "ceil", "round":
            // Rounding discontinuities are the user's choice: the result is exact.
            value = function == "floor" ? Foundation.floor(x) : function == "ceil" ? Foundation.ceil(x) : Foundation.round(x)
            slope = 0
            exact = true
        default:
            throw CalculationError.invalid(localized(
                "Fonction « \(function) » inconnue.",
                en: "Unknown function “\(function)”.",
                es: "Función «\(function)» desconocida."))
        }
        return try finite(value, dimension: .dimensionless,
                          scale: abs(slope) * argument.scale + Self.rounding(value, exact: exact))
    }

    /// Functions of several arguments: min, max, atan2, root and log with a base.
    private func apply(_ function: String, to arguments: [Measured]) throws -> Measured {
        let first = arguments[0]
        switch function {
        case "min", "max":
            var best = first
            for other in arguments.dropFirst() {
                guard other.dimension.isEquivalent(to: first.dimension) else {
                    throw CalculationError.invalid(localized(
                        "\(function) compare des grandeurs de même dimension : impossible de comparer \(first.dimension.formatted) et \(other.dimension.formatted).",
                        en: "\(function) compares quantities of the same dimension: \(first.dimension.formatted) and \(other.dimension.formatted) cannot be compared.",
                        es: "\(function) compara magnitudes de la misma dimensión: no se pueden comparar \(first.dimension.formatted) y \(other.dimension.formatted)."))
                }
                if function == "min" ? other.value < best.value : other.value > best.value { best = other }
            }
            return best
        case "atan2":
            let (y, x) = (first, arguments[1])
            guard y.dimension.isEquivalent(to: x.dimension) else {
                throw CalculationError.invalid(localized(
                    "atan2(y; x) nécessite deux grandeurs de même dimension : \(y.dimension.formatted) et \(x.dimension.formatted).",
                    en: "atan2(y; x) needs two quantities of the same dimension, not \(y.dimension.formatted) and \(x.dimension.formatted).",
                    es: "atan2(y; x) necesita dos magnitudes de la misma dimensión, no \(y.dimension.formatted) y \(x.dimension.formatted)."))
            }
            guard y.value != 0 || x.value != 0 else { throw CalculationError.invalid(localized(
                "atan2(0 ; 0) n’est pas défini.",
                en: "atan2(0; 0) is undefined.",
                es: "atan2(0; 0) no está definido.")) }
            let value = Foundation.atan2(y.value, x.value)
            let sensitivity = (y.scale * abs(x.value) + x.scale * abs(y.value)) / (x.value * x.value + y.value * y.value)
            return try finite(value, dimension: .dimensionless, scale: sensitivity + Self.rounding(value, exact: false))
        case "root":
            let index = arguments[1]
            guard index.dimension.isDimensionless, Measured.isExactInteger(index.value),
                  (2...1000).contains(index.value) else {
                throw CalculationError.invalid(localized(
                    "L’indice d’une racine doit être un entier sans dimension compris entre 2 et 1000.",
                    en: "The degree of a root must be a dimensionless whole number between 2 and 1000.",
                    es: "El índice de una raíz debe ser un entero adimensional entre 2 y 1000."))
            }
            return try root(first, index: Int(index.value))
        default: // log(x; b)
            guard first.dimension.isDimensionless, arguments[1].dimension.isDimensionless else {
                throw Diagnostics.dimensionalArgument(function)
            }
            let (x, base) = (first.value, arguments[1].value)
            guard base > 0, base != 1 else {
                throw CalculationError.invalid(localized(
                    "La base d’un logarithme doit être strictement positive et différente de 1.",
                    en: "The base of a logarithm must be greater than zero and different from 1.",
                    es: "La base de un logaritmo debe ser estrictamente positiva y distinta de 1."))
            }
            guard x > 0 else { throw CalculationError.invalid(localized(
                "Un logarithme nécessite une valeur strictement positive.",
                en: "A logarithm needs a value greater than zero.",
                es: "Un logaritmo necesita un valor estrictamente positivo.")) }
            let value = base == 2 ? Foundation.log2(x) : base == 10 ? Foundation.log10(x) : Foundation.log(x) / Foundation.log(base)
            let slope = 1 / (x * abs(Foundation.log(base)))
            return try finite(value, dimension: .dimensionless,
                              scale: slope * first.scale + Self.rounding(value, exact: false))
        }
    }

    /// The real nth root, so cbrt(−8 m³) is −2 m. The dimension is divided by n.
    private func root(_ argument: Measured, index: Int) throws -> Measured {
        let n = Double(index)
        let x = argument.value
        guard x >= 0 || index % 2 == 1 else {
            throw CalculationError.invalid(localized(
                "Une racine d’indice pair nécessite une valeur positive ou nulle.",
                en: "An even root needs a value of zero or more.",
                es: "Una raíz de índice par necesita un valor positivo o nulo."))
        }
        var root = Foundation.pow(abs(x), 1 / n)
        // Perfect powers come out exact (27 → 3, not 3.0000000000000004).
        let nearest = root.rounded()
        let exact = Foundation.pow(nearest, n) == abs(x)
        if exact { root = nearest }
        let value = x < 0 ? -root : root
        // A relative error ε on x gives ε/n on the root.
        let propagated = x == 0 ? Foundation.pow(argument.scale, 1 / n) : root * argument.scale / (n * abs(x))
        return try finite(value, dimension: argument.dimension.scaled(by: 1 / n),
                          scale: propagated + Self.rounding(value, exact: exact))
    }

    private func factorial(_ argument: Measured) throws -> Measured {
        let x = argument.value
        guard argument.dimension.isDimensionless, x == x.rounded(), (0...170).contains(x) else {
            throw CalculationError.invalid(localized(
                "La factorielle nécessite un entier sans dimension compris entre 0 et 170.",
                en: "A factorial needs a dimensionless whole number between 0 and 170.",
                es: "El factorial necesita un entero adimensional entre 0 y 170."))
        }
        var product = 1.0
        if x >= 2 { for factor in 2...Int(x) { product *= Double(factor) } }
        return try finite(product, dimension: .dimensionless, scale: Self.rounding(product, exact: x <= 22))
    }

    /// Multiples of a quarter turn are exact, so sin(π) and cos(90 deg) give 0
    /// rather than the rounding of π. Other angles keep the system functions.
    /// The snap tolerance is a few ulps of the turn count, not a relative error:
    /// a relative one would swallow real offsets such as 1e-4 near 1e9 turns.
    private static func trigonometric(_ function: String, _ x: Double) throws -> (value: Double, exact: Bool) {
        let quarters = x / (Double.pi / 2)
        let turn = quarters.rounded()
        if turn != 0, abs(turn) <= 1e9, abs(quarters - turn) <= 8 * quarters.ulp {
            let index = (Int(turn.truncatingRemainder(dividingBy: 4)) + 4) % 4
            switch function {
            case "sin": return ([0, 1, 0, -1][index], true)
            case "cos": return ([1, 0, -1, 0][index], true)
            default:
                guard index % 2 == 0 else { throw CalculationError.invalid(localized(
                    "La tangente n’est pas définie pour cet angle.",
                    en: "The tangent is undefined for this angle.",
                    es: "La tangente no está definida para este ángulo.")) }
                return (0, true)
            }
        }
        switch function {
        case "sin": return (Foundation.sin(x), false)
        case "cos": return (Foundation.cos(x), false)
        default:
            guard abs(Foundation.cos(x)) > 1e-14 else {
                throw CalculationError.invalid(localized(
                    "La tangente n’est pas définie pour cet angle.",
                    en: "The tangent is undefined for this angle.",
                    es: "La tangente no está definida para este ángulo."))
            }
            return (Foundation.tan(x), false)
        }
    }

    private static let unitRoundoff = Double.ulpOfOne / 2

    /// The magnitude that rounding a result contributes, unless it was exact.
    private static func rounding(_ value: Double, exact: Bool) -> Double {
        exact ? 0 : abs(value)
    }

    /// Error-free transformation (TwoSum): the rounding error of a + b, exactly.
    private static func isExactSum(_ a: Double, _ b: Double, _ sum: Double) -> Bool {
        let virtualB = sum - a
        let virtualA = sum - virtualB
        return (a - virtualA) + (b - virtualB) == 0
    }

    private func finite(_ value: Double, dimension: Dimension, scale: Double) throws -> Measured {
        let exponents = [dimension.length, dimension.mass, dimension.time,
                         dimension.electricCurrent, dimension.temperature,
                         dimension.amount, dimension.luminousIntensity]
        guard value.isFinite, exponents.allSatisfy(\.isFinite) else {
            throw CalculationError.invalid(localized(
                "Résultat non réel ou dépassement de la plage numérique. Vérifiez les valeurs et les puissances.",
                en: "The result is not a real number or is out of range. Check the values and powers.",
                es: "El resultado no es real o está fuera del intervalo numérico. Comprueba los valores y las potencias."))
        }
        return Measured(Quantity(value: value, dimension: dimension), scale: scale)
    }
}

/// A value and the magnitude of the inexact terms it was computed from. Its
/// rounding error stays near 10⁻¹⁶ times that magnitude, so `==` absorbs the
/// residue of 0,1 + 0,2 − 0,3 (magnitude 0,9) but not the 10⁻⁵ left after
/// the exact cancellation in 10⁶ − 10⁶ + 10⁻⁵ (magnitude 10⁻⁵).
struct Measured {
    let quantity: Quantity
    let scale: Double

    init(_ quantity: Quantity, scale: Double) {
        self.quantity = quantity
        // An unbounded estimate would accept any equality.
        self.scale = scale.isFinite ? scale : abs(quantity.value)
    }

    /// A literal, constant or unit factor: only whole numbers below 2⁵³ are exact.
    init(_ quantity: Quantity) {
        self.init(quantity, scale: Self.isExactInteger(quantity.value) ? 0 : abs(quantity.value))
    }

    var value: Double { quantity.value }
    var dimension: Dimension { quantity.dimension }

    static func isExactInteger(_ value: Double) -> Bool {
        value == value.rounded() && abs(value) <= 9_007_199_254_740_992
    }
}

// MARK: - Display units and standalone evaluation

extension NotebookEngine {
    /// Evaluates an expression that uses no sheet: literals, units and constants only.
    static func standaloneQuantity(_ expression: Expression) throws -> Quantity {
        try Resolver(lines: []).measure(expression, depth: 0).quantity
    }

    /// Parses and evaluates a unit expression such as `km/h` or `MeV/c²`.
    static func unitQuantity(of symbol: String) -> Quantity? {
        guard var parser = try? ExpressionParser(symbol), let expression = try? parser.parse() else { return nil }
        return try? targetQuantity(expression, depth: 0)
    }

    /// The unit requested after `->`, checked against the dimension of the result.
    static func displayUnit(_ target: Expression, symbol: String, for dimension: Dimension,
                            isDifference: () -> Bool = { false }) throws -> DisplayUnit {
        let quantity = try targetQuantity(target, depth: 0)
        guard quantity.value.isFinite, quantity.value > 0 else {
            throw CalculationError.invalid(localized(
                "L’unité d’affichage \(symbol) a une valeur nulle ou hors de la plage de calcul.",
                en: "The display unit \(symbol) is zero or out of range.",
                es: "La unidad de visualización \(symbol) tiene un valor nulo o fuera del intervalo de cálculo."))
        }
        guard quantity.dimension.isEquivalent(to: dimension) else {
            throw CalculationError.invalid(localized(
                "Conversion impossible : le résultat a pour dimension \(dimension.formatted), alors que \(symbol) a pour dimension \(quantity.dimension.formatted).",
                en: "Cannot convert: the result has dimension \(dimension.formatted), but \(symbol) has dimension \(quantity.dimension.formatted).",
                es: "Conversión imposible: el resultado tiene dimensión \(dimension.formatted), pero \(symbol) tiene dimensión \(quantity.dimension.formatted)."))
        }
        let zero = Temperature.zero(of: symbol).flatMap { isDifference() ? nil : $0 }
        return DisplayUnit(symbol: symbol, scale: quantity.value, offset: zero ?? 0)
    }

    private static var targetRule: CalculationError { .invalid(localized(
        "Après →, indiquez seulement une unité, par exemple km/h, kWh ou MeV/c².",
        en: "After →, write only a unit, for example km/h, kWh or MeV/c².",
        es: "Después de →, indica solo una unidad, por ejemplo km/h, kWh o MeV/c².")) }

    /// A unit expression: names (units first, then constants, never sheet
    /// variables), `*`, `/`, `^` with a numeric exponent, and a leading `1/`.
    private static func targetQuantity(_ expression: Expression, depth: Int) throws -> Quantity {
        guard depth <= 100 else { throw targetRule }
        switch expression {
        case .identifier(let name), .unit(let name):
            if let unit = UnitCatalog.lookup(name) { return unit.quantity }
            if let constant = ConstantCatalog.lookup(name) { return constant.quantity }
            throw CalculationError.invalid(localized(
                "« \(name) » n’est pas une unité reconnue pour l’affichage après →.",
                en: "“\(name)” is not a recognized display unit after →.",
                es: "«\(name)» no es una unidad reconocida para la visualización después de →."))
        case .binary(.power, let base, let exponent):
            guard exponent.isNumericExpression, let power = try? standaloneQuantity(exponent),
                  power.dimension.isDimensionless else { throw targetRule }
            let unit = try targetQuantity(base, depth: depth + 1)
            return Quantity(value: Foundation.pow(unit.value, power.value), dimension: unit.dimension.scaled(by: power.value))
        case .binary(.multiply, let left, let right):
            let (a, b) = (try targetQuantity(left, depth: depth + 1), try targetQuantity(right, depth: depth + 1))
            return Quantity(value: a.value * b.value, dimension: a.dimension + b.dimension)
        case .binary(.divide, let left, let right):
            let denominator = try targetQuantity(right, depth: depth + 1)
            if case .number(1) = left { return Quantity(value: 1 / denominator.value, dimension: .dimensionless - denominator.dimension) }
            let numerator = try targetQuantity(left, depth: depth + 1)
            return Quantity(value: numerator.value / denominator.value, dimension: numerator.dimension - denominator.dimension)
        default:
            throw targetRule
        }
    }
}

/// Messages for names the sheet cannot resolve.
enum Diagnostics {
    /// `inEquation`: the name occurs in an equation, which `name =` would solve.
    static func unknownSymbol(_ name: String, inEquation: Bool = false) -> String {
        if name == "en" || name == "in" {
            return localized(
                "« \(name) » n’est pas un mot-clé. Pour afficher un résultat dans une autre unité, écrivez par exemple E -> kJ ou E → kJ.",
                en: "“\(name)” is not a keyword. To show a result in another unit, write for example E -> kJ or E → kJ.",
                es: "«\(name)» no es una palabra clave. Para mostrar un resultado en otra unidad, escribe por ejemplo E -> kJ o E → kJ.")
        }
        if ExpressionParser.isFunctionName(name) {
            return localized(
                "Utilisez \(name)(expression) pour cette fonction, ou déclarez une variable \(name) = ….",
                en: "Use \(name)(expression) for this function, or declare a variable \(name) = ….",
                es: "Usa \(name)(expresión) para esta función o declara una variable \(name) = ….")
        }
        let stem = String(name.reversed().drop { $0.isASCII && $0.isNumber }.reversed())
        if !stem.isEmpty, stem != name, UnitCatalog.lookup(stem) != nil {
            return localized(
                "« \(name) » est inconnu. Pour une puissance d’unité, écrivez \(stem)² ou \(stem)^2 ; pour une variable, ajoutez une déclaration \(name) = ….",
                en: "“\(name)” is unknown. For a power of a unit, write \(stem)² or \(stem)^2; for a variable, add a declaration \(name) = ….",
                es: "«\(name)» es desconocido. Para una potencia de unidad, escribe \(stem)² o \(stem)^2; para una variable, añade una declaración \(name) = ….")
        }
        if inEquation {
            return localized(
                "« \(name) » est inconnu. Pour résoudre l’équation, ajoutez une ligne \(name) = ; pour une valeur connue, déclarez-la, par exemple \(name) = 2.",
                en: "“\(name)” is unknown. To solve the equation, add a line \(name) = ; for a known value, declare it, for example \(name) = 2.",
                es: "«\(name)» es desconocido. Para resolver la ecuación, añade una línea \(name) = ; para un valor conocido, decláralo, por ejemplo \(name) = 2.")
        }
        return undeclared.before + name + undeclared.after + localized(
            " Ajoutez une déclaration, par exemple \(name) = 7,2 m, ou consultez Références › Unités.",
            en: " Add a declaration, for example \(name) = 7.2 m, or see Reference › Units.",
            es: " Añade una declaración, por ejemplo \(name) = 7,2 m, o consulta Referencias › Unidades.")
    }

    /// The words around a name that nothing declares.
    private static var undeclared: (before: String, after: String) {
        (localized("« ", en: "“", es: "«"),
         localized(" » n’est ni une variable déclarée, ni une constante, ni une unité connue.",
                   en: "” is not a declared variable, a constant or a known unit.",
                   es: "» no es una variable declarada, ni una constante, ni una unidad conocida."))
    }

    /// The name in the message of `unknownSymbol` when nothing declares it, nil for any other message.
    static func undeclaredName(in message: String) -> String? {
        let words = undeclared
        guard message.hasPrefix(words.before), let end = message.range(of: words.after) else { return nil }
        return String(message[..<end.lowerBound].dropFirst(words.before.count))
    }

    static func dimensionalArgument(_ function: String) -> CalculationError {
        switch function {
        case "sin", "cos", "tan":
            return .invalid(localized(
                "La fonction \(function) nécessite un argument sans dimension. Pour un angle, utilisez rad ou deg.",
                en: "The function \(function) needs a dimensionless argument. For an angle, use rad or deg.",
                es: "La función \(function) necesita un argumento adimensional. Para un ángulo, usa rad o deg."))
        case "floor", "ceil", "round":
            return .invalid(localized(
                "La fonction \(function) nécessite un argument sans dimension ; divisez d’abord par une unité, par exemple \(function)(t / 1 s).",
                en: "The function \(function) needs a dimensionless argument; divide by a unit first, for example \(function)(t / 1 s).",
                es: "La función \(function) necesita un argumento adimensional; divide antes por una unidad, por ejemplo \(function)(t / 1 s)."))
        default:
            return .invalid(localized(
                "La fonction \(function) nécessite un argument sans dimension.",
                en: "The function \(function) needs a dimensionless argument.",
                es: "La función \(function) necesita un argumento adimensional."))
        }
    }
}
