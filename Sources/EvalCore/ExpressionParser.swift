import Foundation

/// The syntax tree keeps unit suffixes separate from variable names: in
/// `m = 80 kg; v = 5 m/s`, the second `m` remains the metre.
indirect enum Expression: Sendable {
    case number(Double)
    case identifier(String)
    case unit(String)
    case unary(UnaryOperator, Expression)
    case binary(BinaryOperator, Expression, Expression)
    /// A call with its canonical name and arguments separated by `;` in the source.
    /// `mixedUnits` is not written: it adds the parts of `1 h 30 min`.
    case function(String, [Expression])
    /// `n!`, a postfix factorial that binds tighter than `^` and a unary minus.
    case factorial(Expression)
    /// Units after a number without a space, such as 72km/h: units unless the sheet gives a value
    /// to every one of their symbols. A symbol alone, as in 4A, is here once nothing else can have its name.
    case compactUnits(Expression)

    /// The function that adds the parts of a quantity written with several units.
    static let mixedUnits = "mixedUnits"

    enum UnaryOperator: Sendable { case plus, minus }
    enum BinaryOperator: Sendable { case add, subtract, multiply, divide, power }

    var checksHomogeneity: Bool {
        switch self {
        case .binary(let operation, let left, let right):
            return operation == .add || operation == .subtract
                || left.checksHomogeneity || right.checksHomogeneity
        case .function(let name, let arguments):
            return ["min", "max", "atan2"].contains(name) || arguments.contains { $0.checksHomogeneity }
        case .unary(_, let expression), .factorial(let expression):
            return expression.checksHomogeneity
        default:
            return false
        }
    }

    /// Scientific notation such as `2 × 10³ m` may end a numeric power with
    /// a unit suffix. Variable expressions retain their own name resolution.
    var isNumericExpression: Bool {
        // Without recursion: a sum in parentheses may have a thousand terms.
        var pending = [self]
        while let next = pending.popLast() {
            switch next {
            case .number: break
            case .identifier, .unit, .compactUnits: return false
            case .unary, .factorial, .function, .binary: pending += next.operands
            }
        }
        return true
    }

    /// What an operation or a function applies to.
    var operands: [Expression] {
        switch self {
        case .number, .identifier, .unit, .compactUnits: []
        case .unary(_, let argument), .factorial(let argument): [argument]
        case .binary(_, let left, let right): [left, right]
        case .function(_, let arguments): arguments
        }
    }

    /// The same operation or function, applied to others.
    func applied(to operands: [Expression]) -> Expression {
        switch self {
        case .number, .identifier, .unit, .compactUnits: self
        case .unary(let operation, _): .unary(operation, operands[0])
        case .factorial: .factorial(operands[0])
        case .binary(let operation, _, _): .binary(operation, operands[0], operands[1])
        case .function(let name, _): .function(name, operands)
        }
    }

    /// How a chain of `compactUnits` reads. `5m/s` is a speed even if the sheet declares
    /// m; it is 5 times m over s once every symbol has a value there. A constant counts
    /// when another symbol is declared, as in `2m*g`.
    func compactReading(isDeclared: (String) -> Bool) -> Expression {
        let symbols = unitSymbols.filter { !ExpressionParser.isUnitSign($0) }
        guard symbols.contains(where: isDeclared),
              symbols.allSatisfy({ isDeclared($0) || ConstantCatalog.lookup($0) != nil }) else { return .compactUnits(self) }
        return asNames
    }

    /// The expression with each chain of `compactUnits` read as names where all its
    /// symbols have a value. A chain that stays is made of units.
    func settlingCompactUnits(isDeclared: (String) -> Bool) -> Expression {
        switch self {
        case .compactUnits(let units):
            return units.compactReading(isDeclared: isDeclared)
        case .unary(let operation, let argument):
            return .unary(operation, argument.settlingCompactUnits(isDeclared: isDeclared))
        case .factorial(let argument):
            return .factorial(argument.settlingCompactUnits(isDeclared: isDeclared))
        case .function(let name, let arguments):
            return .function(name, arguments.map { $0.settlingCompactUnits(isDeclared: isDeclared) })
        case .binary(let operation, let left, let right):
            return .binary(operation, left.settlingCompactUnits(isDeclared: isDeclared),
                           right.settlingCompactUnits(isDeclared: isDeclared))
        case .number, .identifier, .unit:
            return self
        }
    }

    /// The value of a declaration with its own name read as a unit after a number: in
    /// `V = 12V`, V is the volt, since a declaration cannot use itself.
    func readingOwnUnit(_ name: String) -> Expression {
        switch self {
        case .binary(.multiply, let amount, .identifier(name)) where amount.isNumericExpression:
            return .binary(.multiply, amount, .unit(name))
        case .binary(let operation, let left, let right):
            return .binary(operation, left.readingOwnUnit(name), right.readingOwnUnit(name))
        case .unary(let operation, let argument):
            return .unary(operation, argument.readingOwnUnit(name))
        case .number, .identifier, .unit, .function, .factorial, .compactUnits:
            return self
        }
    }

    /// The symbols of a unit expression, in reading order.
    var unitSymbols: [String] {
        var symbols: [String] = []
        var pending = [self]
        while let next = pending.popLast() {
            switch next {
            case .unit(let symbol): symbols.append(symbol)
            case .binary(_, let left, let right): pending.append(contentsOf: [right, left])
            default: break
            }
        }
        return symbols
    }

    /// The units of a chain read as names of the sheet.
    private var asNames: Expression {
        switch self {
        case .unit(let symbol): return .identifier(symbol)
        case .binary(let operation, let left, let right):
            return .binary(operation, left.asNames, operation == .power ? right : right.asNames)
        default: return self
        }
    }
}

/// Why a line has no value. `lines` are the identifiers of the other lines that the
/// message names, so that the app can lead to them.
enum CalculationError: Error, LocalizedError, Sendable {
    case invalid(String, lines: [Int] = [])
    /// A cycle, or a depth limit reached along one: the message depends on
    /// where evaluation started, so it is shown unchanged and never remembered.
    case circular(String, lines: [Int] = [])
    /// Names the declaration at fault instead of repeating its own diagnostic.
    case dependency(String, lines: [Int] = [])

    var errorDescription: String? {
        switch self {
        case .invalid(let message, _), .circular(let message, _), .dependency(let message, _): return message
        }
    }

    var lines: [Int] {
        switch self {
        case .invalid(_, let lines), .circular(_, let lines), .dependency(_, let lines): return lines
        }
    }

    var isCircular: Bool {
        if case .circular = self { return true }
        return false
    }

    /// Errors that already describe the identifier itself or its root cause.
    var isAttributed: Bool {
        switch self {
        case .circular, .dependency: return true
        case .invalid: return false
        }
    }
}

/// A bounded recursive-descent parser for the notebook's mathematical syntax.
/// Exponentiation is right-associative and has precedence over a unary minus.
struct ExpressionParser {
    enum TokenKind: Equatable {
        case number(Double), identifier(String)
        case plus, minus, multiply, divide, power, leftParenthesis, rightParenthesis
        /// `|`, on either side of an absolute value.
        case bar
        /// `;` separates function arguments; a `,` not followed by a digit is a stray comma.
        case semicolon, comma, factorial
        case end
    }

    struct Token {
        let kind: TokenKind
        /// The position of the first character in the parsed text, from 1.
        let column: Int
        /// Filled for operators and names.
        var hasLeadingWhitespace = false
        /// The number as it was written; nil for a superscript.
        var literal: NumberLiteral?
        /// The character offset just past the token; the `^` implied by a superscript is empty.
        var end = -1

        /// The first character of the token, from 0.
        var start: Int { column - 1 }
    }

    /// Units read after a number, for the advice on names that are also units.
    struct UnitSuffix {
        /// The first token of the number that the units follow.
        let number: Int
        /// The tokens of the units.
        let units: Range<Int>
        /// `72km/h`, whose symbols the sheet may declare, rather than `72 km/h`.
        let isCompact: Bool
    }

    /// A function's canonical name and the number of arguments it accepts.
    struct FunctionSpec {
        let name: String
        let arity: ClosedRange<Int>
        let example: String
    }

    let tokens: [Token]
    private let names: SheetNames
    /// Where the parsed text starts in its line, so that columns count from there.
    private let origin: Int
    private var position = 0
    private var nesting = 0
    /// Whether the next `|` closes an absolute value.
    private var isInsideBars = false
    private(set) var suffixes: [UnitSuffix] = []
    /// The tokens read as units after a number, wherever they are.
    private(set) var unitTokens = Set<Int>()
    /// Structural nodes, recorded only by `syntax(of:)`.
    private var recorded: [RecordedNode]?

    /// `origin` is the offset of `source` in the line it comes from.
    init(_ source: String, origin: Int = 0, names: SheetNames = SheetNames()) throws {
        self.names = names
        self.origin = origin
        tokens = try Self.tokenize(source, origin: origin, names: names)
    }

    /// The numbers in reading order with the way they were written, for the formula that is drawn.
    /// A superscript has none.
    var numbers: [(value: Double, literal: NumberLiteral?)] {
        tokens.compactMap { token in
            guard case .number(let value) = token.kind else { return nil }
            return (value, token.literal)
        }
    }

    /// The characters of the units, for an expression that is only a number with its units.
    var unitRange: Range<Int>? {
        if let suffix = suffixes.last {
            return tokens[suffix.units.lowerBound].start..<tokens[suffix.units.upperBound - 1].end
        }
        let sign = tokens.last { token in
            if case .identifier = token.kind { return true }
            return false
        }
        return sign.map { $0.start..<$0.end }
    }

    mutating func parse() throws -> Expression {
        guard current != .end else { throw error(localized(
            "Il manque une expression.",
            en: "An expression is missing.",
            es: "Falta una expresión.")) }
        let expression = try parseAddition()
        guard current == .end else {
            if current == .rightParenthesis { throw error(localized(
                "Parenthèse fermante inattendue.",
                en: "Unexpected closing parenthesis.",
                es: "Paréntesis de cierre inesperado.")) }
            try rejectSeparator()
            throw error(localized(
                "Symbole inattendu ; vérifiez les opérateurs et les parenthèses.",
                en: "Unexpected symbol; check the operators and parentheses.",
                es: "Símbolo inesperado; comprueba los operadores y los paréntesis."))
        }
        return expression
    }

    /// A `;` or `,` that is not inside a function call.
    private func rejectSeparator() throws {
        if current == .semicolon { throw error(localized(
            "« ; » sépare les arguments d’une fonction, par exemple max(a; b).",
            en: "“;” separates the arguments of a function, for example max(a; b).",
            es: "«;» separa los argumentos de una función, por ejemplo max(a; b).")) }
        if current == .comma {
            throw error(localized(
                "Virgule inattendue : la virgule est le séparateur décimal (2,5). Séparez les arguments d’une fonction par « ; ».",
                en: "Unexpected comma: Eval reads a comma as a decimal separator (2,5 is 2.5). Separate the arguments of a function with “;”.",
                es: "Coma inesperada: la coma es el separador decimal (2,5). Separa los argumentos de una función con «;»."))
        }
    }

    private var current: TokenKind { tokens[position].kind }

    private mutating func advance() { position += 1 }

    private func error(_ message: String) -> CalculationError {
        .invalid(Self.located(message, column: origin + tokens[position].column))
    }

    private static func located(_ message: String, column: Int) -> String {
        localized("\(message) (colonne \(column))", en: "\(message) (column \(column))", es: "\(message) (columna \(column))")
    }

    private mutating func enter() throws {
        nesting += 1
        guard nesting <= 80 else { throw error(localized(
            "Expression trop imbriquée (80 niveaux maximum).",
            en: "The expression is nested too deeply (80 levels at most).",
            es: "Expresión demasiado anidada (80 niveles como máximo).")) }
    }

    // The recursive path (addition → multiplication → unary → primary → call → addition)
    // runs once per nesting level, on stacks as small as 512 KB in debug builds. Its
    // functions therefore stay lean: bulky or rarely taken code lives in `@inline(never)`
    // helpers, whose frames are gone before the recursion goes deeper.
    private mutating func parseAddition() throws -> Expression {
        var expression = try parseMultiplication()
        while let operation = readSign() {
            expression = .binary(operation, expression, try parseMultiplication())
        }
        return expression
    }

    @inline(never)
    private mutating func readSign() -> Expression.BinaryOperator? {
        guard current == .plus || current == .minus else { return nil }
        defer { advance() }
        return current == .plus ? .add : .subtract
    }

    private mutating func parseMultiplication() throws -> Expression {
        let start = position
        var expression = try parseUnary()
        while true {
            if current == .multiply || current == .divide {
                let operation: Expression.BinaryOperator = current == .multiply ? .multiply : .divide
                let operatorPosition = position
                advance()
                expression = .binary(operation, expression, try parseUnary(units: unitsOfFactor(from: start, after: operatorPosition)))
                if operation == .divide { record(.division, from: start, at: operatorPosition) }
            } else if startsPrimary(current) {
                try rejectConsecutiveNumbers()
                expression = .binary(.multiply, expression, try parseUnary())
            } else {
                return expression
            }
        }
    }

    /// 1/2kg is half a kilogram, whereas 12V/4A divides by 4 A: a number that divides
    /// another one leaves it the symbol attached to it.
    @inline(never)
    private func unitsOfFactor(from start: Int, after operatorPosition: Int) -> UnitBinding {
        guard tokens[operatorPosition].kind == .divide else { return .all }
        let isNumber = tokens[start..<operatorPosition].allSatisfy { token in
            guard case .identifier(let name) = token.kind else { return true }
            return Self.function(named: name) != nil
        }
        return isNumber ? .unlessAttached : .all
    }

    @inline(never)
    private func rejectConsecutiveNumbers() throws {
        if case .number = current, case .number = tokens[position - 1].kind {
            throw error(localized(
                "Deux nombres consécutifs nécessitent un opérateur.",
                en: "Two numbers in a row need an operator.",
                es: "Dos números seguidos necesitan un operador."))
        }
    }

    /// The units that a number takes with it.
    private enum UnitBinding {
        case all
        /// Not the one of `2kg`, a symbol alone and without a space.
        case unlessAttached
        /// None, in an exponent or under a root.
        case none
    }

    private mutating func parseUnary(units: UnitBinding = .all) throws -> Expression {
        try enter()
        defer { nesting -= 1 }
        if let sign = readSign() {
            return .unary(sign == .add ? .plus : .minus, try parseUnary(units: units))
        }
        let start = position
        return try parsePower(of: parsePrimary(), from: start, units: units)
    }

    /// What follows an operand: `!`, a power, then units.
    @inline(never)
    private mutating func parsePower(of operand: Expression, from start: Int, units: UnitBinding) throws -> Expression {
        var expression = operand
        // 3²! is the factorial of 9, written after the exponent, whereas 3^2! is 3^(2!).
        let isSuperscript = start > 0 && tokens[start - 1].kind == .power && tokens[start - 1].end == tokens[start - 1].start
        while current == .power || current == .factorial && !isSuperscript {
            let operatorPosition = position
            advance()
            if tokens[operatorPosition].kind == .factorial {
                expression = .factorial(expression)
            } else {
                expression = .binary(.power, expression, try parseUnary(units: .none))
                record(.power, from: start, at: operatorPosition)
            }
        }
        return try parseUnitSuffix(expression, from: start, units: units)
    }

    /// `3 m`, `72km/h`, `3g/cm³`, `4A`: units written after a numeric expression.
    @inline(never)
    private mutating func parseUnitSuffix(_ expression: Expression, from number: Int, units binding: UnitBinding) throws -> Expression {
        guard binding != .none, isUnitToken(current), expression.isNumericExpression else { return expression }
        if let mixed = parseMixedUnits(expression) { return mixed }
        let start = position
        if tokens[position].hasLeadingWhitespace {
            let units = try parseUnitProduct()
            suffixes.append(UnitSuffix(number: number, units: start..<position, isCompact: false))
            return .binary(.multiply, expression, units)
        }
        // 72km/h or 3g/cm³: an unspaced chain joined by an operator reads as
        // units, whereas a lone 3g keeps the variable namespace.
        if position + 2 < tokens.count, [.multiply, .divide, .power].contains(tokens[position + 1].kind),
           !tokens[position + 1].hasLeadingWhitespace, !tokens[position + 2].hasLeadingWhitespace {
            let mark = recorded?.count
            let units = try parseUnitProduct()
            if position - start > 1 {
                suffixes.append(UnitSuffix(number: number, units: start..<position, isCompact: true))
                return .binary(.multiply, expression, .compactUnits(units))
            }
            position = start
            unitTokens.remove(start)
            if let mark { recorded?.removeSubrange(mark...) }
        }
        guard case .identifier(let symbol) = current else { return expression }
        // 30°, 20°C and 35% are notation: no variable has such a name.
        if Self.isUnitSign(symbol) {
            unitTokens.insert(position)
            advance()
            return .binary(.multiply, expression, .unit(symbol))
        }
        // In 12V/4A, 4A is 4 amperes where nothing else is named A.
        if binding == .all, names.isOnlyUnit(symbol), !(tokens[position + 1].kind == .leftParenthesis && isCallable(symbol)) {
            unitTokens.insert(position)
            advance()
            suffixes.append(UnitSuffix(number: number, units: start..<position, isCompact: true))
            return .binary(.multiply, expression, .compactUnits(.unit(symbol)))
        }
        return expression
    }

    /// `1 h 30 min`, `5 m 20 cm`, `1h30`: a quantity written with several units of the
    /// same dimension, each smaller than the one before. Its parts add up.
    @inline(never)
    private mutating func parseMixedUnits(_ expression: Expression) -> Expression? {
        guard case .identifier(let symbol) = current, let first = UnitCatalog.lookup(symbol),
              case .number = tokens[position + 1].kind, !first.quantity.dimension.isDimensionless,
              // Without a space, a declared name is a variable.
              tokens[position].hasLeadingWhitespace || !names.isVariable(symbol) else { return nil }
        var parts = [Expression.binary(.multiply, expression, .unit(symbol))]
        var last = first
        var index = position + 1
        while case .number(let value) = tokens[index].kind {
            if case .identifier(let symbol) = tokens[index + 1].kind, let unit = UnitCatalog.lookup(symbol),
               unit.quantity.dimension.isEquivalent(to: last.quantity.dimension), unit.quantity.value < last.quantity.value,
               !continuesUnit(after: index + 1) {
                parts.append(.binary(.multiply, .number(value), .unit(symbol)))
                last = unit
                index += 2
            } else if let smaller = ["h": "min", "min": "s"][last.id], let literal = tokens[index].literal,
                      literal.range.count == 2, literal.normalized.count == 2, value < 60,
                      !startsPrimary(tokens[index + 1].kind), tokens[index + 1].kind != .power {
                // 1 h 30, 1h30 and 2 min 05: the last unit goes without saying.
                parts.append(.binary(.multiply, .number(value), .unit(smaller)))
                index += 1
                break
            } else {
                break
            }
        }
        guard parts.count > 1 else { return nil }
        unitTokens.formUnion(position..<index)
        position = index
        return .function(Expression.mixedUnits, parts)
    }

    /// Whether the unit at `index` belongs to a larger one: `20 cm²`, `20 cm/s`.
    private func continuesUnit(after index: Int) -> Bool {
        let next = tokens[index + 1]
        if next.kind == .power { return true }
        guard next.kind == .multiply || next.kind == .divide else { return false }
        return !next.hasLeadingWhitespace && !tokens[index + 2].hasLeadingWhitespace && isUnitToken(tokens[index + 2].kind)
    }

    /// `°`, `°C` or `%`: a sign rather than a name, so it stays a unit without a space.
    static func isUnitSign(_ name: String) -> Bool { name.first == "°" || name == "%" }

    /// Whether whitespace separates the token at `index` from the one before.
    private func isSpaced(_ index: Int) -> Bool {
        index > 0 && tokens[index].start > tokens[index - 1].end
    }

    private mutating func parsePrimary() throws -> Expression {
        switch current {
        case .number(let value):
            advance()
            return .number(value)
        case .identifier(let name):
            advance()
            return current == .leftParenthesis && isCallable(name) ? try parseCall(name) : try parseBareIdentifier(name)
        case .leftParenthesis:
            advance()
            let wasInsideBars = isInsideBars
            isInsideBars = false
            let expression = try parseAddition()
            isInsideBars = wasInsideBars
            try closeParenthesis()
            return expression
        case .bar:
            return try parseAbsoluteValue()
        default:
            throw primaryError()
        }
    }

    /// A function of Eval, or one that the sheet defines.
    private func callable(_ name: String) -> FunctionSpec? {
        Self.function(named: name) ?? names.functions[name].map { function in
            FunctionSpec(name: name, arity: function.parameters.count...function.parameters.count,
                         example: function.signature)
        }
    }

    @inline(never)
    private func isCallable(_ name: String) -> Bool { callable(name) != nil }

    /// A name not followed by `(`: a variable or unit, `√`, or a function whose
    /// argument needs no parentheses.
    @inline(never)
    private mutating func parseBareIdentifier(_ name: String) throws -> Expression {
        if name == "√" {
            // A spaced unit stays outside the root: √2 m is (√2)·m.
            let start = position - 1
            let argument = try parseUnary(units: .none)
            record(.radical, from: start, at: start)
            return .function("sqrt", [argument])
        }
        // A function name is a call only when an argument follows. Otherwise it is an
        // ordinary name: a variable called max, or the unit min. When nothing
        // declares it, the engine suggests the call syntax.
        guard let function = Self.function(named: name), function.arity.lowerBound == 1,
              !names.isVariable(name) else { return .identifier(name) }
        if current == .power { return try parsePoweredCall(name, function) }
        guard startsBareArgument(position) else { return .identifier(name) }
        return .function(function.name, [try parseBareArgument(name)])
    }

    /// `|x|`, the absolute value of x.
    @inline(never)
    private mutating func parseAbsoluteValue() throws -> Expression {
        let start = position
        advance()
        let wasInsideBars = isInsideBars
        isInsideBars = true
        let expression = try parseAddition()
        isInsideBars = wasInsideBars
        guard current == .bar else {
            try rejectSeparator()
            throw error(localized(
                "Il manque la barre « | » qui ferme la valeur absolue.",
                en: "The “|” that closes the absolute value is missing.",
                es: "Falta la barra «|» que cierra el valor absoluto."))
        }
        advance()
        record(.call("abs"), from: start, at: start)
        return .function("abs", [expression])
    }

    /// Whether the token at `index` can be an argument written without parentheses: `sin 30°`,
    /// `ln 2`, `cos θ`, `cos²θ`. A space, a power, a root or a bar sets it apart from the name.
    private func startsBareArgument(_ index: Int, afterPower: Bool = false) -> Bool {
        switch tokens[index].kind {
        case .number, .identifier("√"): return true
        case .identifier: return afterPower || isSpaced(index)
        case .bar: return !isInsideBars
        default: return false
        }
    }

    /// The argument of a function called without parentheses. It ends at the first space
    /// or sign: `2 sin θ + 1`, `cos 2πt * A`. Where it could be read in two ways, the
    /// parentheses are asked for rather than guessed.
    @inline(never)
    private mutating func parseBareArgument(_ name: String) throws -> Expression {
        let start = position
        var argument = try parseUnary()
        while startsPrimary(current), !isSpaced(position) {
            argument = .binary(.multiply, argument, try parseUnary())
        }
        let isClear: Bool
        switch current {
        case .multiply, .divide: isClear = isSpaced(position)
        case .identifier(let next): isClear = Self.function(named: next) != nil && !names.isVariable(next)
        default: isClear = !startsPrimary(current)
        }
        guard isClear else {
            position = start
            throw error(localized(
                "L’argument de \(name) peut se lire de deux façons : écrivez-le entre parenthèses, \(name)(…).",
                en: "The argument of \(name) can be read in two ways: write it in parentheses, \(name)(…).",
                es: "El argumento de \(name) se puede leer de dos maneras: escríbelo entre paréntesis, \(name)(…)."))
        }
        return argument
    }

    /// `sin²(θ)`, `cos²θ`, or `sin^(2)30°` which keeps 2 and 30 apart: the square of the sine.
    /// `sin⁻¹` is refused, since it may be the inverse function or the inverse of its value.
    @inline(never)
    private mutating func parsePoweredCall(_ name: String, _ function: FunctionSpec) throws -> Expression {
        let start = position - 1, operatorPosition = position
        var end = position + 1
        let isGrouped = tokens[end].kind == .leftParenthesis
        if isGrouped { end += 1 }
        let isNegative = tokens[end].kind == .minus
        if isNegative { end += 1 }
        guard case .number(let written) = tokens[end].kind, written == written.rounded(), written != 0,
              !isGrouped || tokens[end + 1].kind == .rightParenthesis else { return .identifier(name) }
        end += isGrouped ? 2 : 1
        guard tokens[end].kind == .leftParenthesis || startsBareArgument(end, afterPower: true),
              !["sqrt", "cbrt"].contains(function.name) else { return .identifier(name) }
        guard written > 0, !isNegative else {
            let inverse = ["sin": "asin", "cos": "acos", "tan": "atan"][name]
            throw error(inverse.map { inverse in
                localized("\(name)⁻¹ peut se lire de deux façons : écrivez \(inverse)(x) pour l’arc, ou 1/\(name)(x) pour l’inverse.",
                          en: "\(name)⁻¹ can be read in two ways: write \(inverse)(x) for the inverse function, or 1/\(name)(x) for the reciprocal.",
                          es: "\(name)⁻¹ se puede leer de dos maneras: escribe \(inverse)(x) para el arco, o 1/\(name)(x) para el inverso.")
            } ?? localized("Écrivez 1/\(name)(x) plutôt que \(name)⁻¹(x).",
                           en: "Write 1/\(name)(x) instead of \(name)⁻¹(x).",
                           es: "Escribe 1/\(name)(x) en lugar de \(name)⁻¹(x)."))
        }
        position = end
        record(.power, from: start, at: operatorPosition)
        let call: Expression
        if current == .leftParenthesis {
            call = try parseCall(name)
        } else {
            call = .function(function.name, [try parseBareArgument(name)])
        }
        return .binary(.power, call, .number(written))
    }

    @inline(never)
    private mutating func closeParenthesis() throws {
        guard current == .rightParenthesis else {
            try rejectSeparator()
            throw error(localized(
                "Parenthèse fermante manquante.",
                en: "A closing parenthesis is missing.",
                es: "Falta un paréntesis de cierre."))
        }
        advance()
    }

    @inline(never)
    private func primaryError() -> CalculationError {
        switch current {
        case .end: return error(localized(
            "Il manque un nombre, une variable ou une expression après l’opérateur.",
            en: "A number, a variable or an expression is missing after the operator.",
            es: "Falta un número, una variable o una expresión después del operador."))
        case .rightParenthesis: return error(localized(
            "La parenthèse ne contient pas d’expression valide.",
            en: "The parentheses do not contain a valid expression.",
            es: "El paréntesis no contiene una expresión válida."))
        default: return error(localized(
            "Un nombre, une variable ou une parenthèse est attendu.",
            en: "A number, a variable or a parenthesis is expected.",
            es: "Se espera un número, una variable o un paréntesis."))
        }
    }

    /// The arguments of `name(…)`, separated by `;`, from the parenthesis on. The decimal
    /// comma makes `,` ambiguous, so it is explained instead of guessed.
    private mutating func parseCall(_ name: String) throws -> Expression {
        advance()
        let start = position
        let wasInsideBars = isInsideBars
        isInsideBars = false
        var arguments = [try parseAddition()]
        while current == .semicolon {
            advance()
            arguments.append(try parseAddition())
        }
        isInsideBars = wasInsideBars
        return .function(try closeCall(name, count: arguments.count, start: start), arguments)
    }

    /// Reads the closing parenthesis, checks the number of arguments and gives the canonical name.
    @inline(never)
    private mutating func closeCall(_ name: String, count: Int, start: Int) throws -> String {
        guard let function = callable(name) else { return name }
        if current == .comma {
            if function.arity.upperBound == 1 {
                throw error(localized(
                    "\(name) attend un seul argument ; la virgule est le séparateur décimal (2,5).",
                    en: "\(name) takes a single argument; Eval reads a comma as a decimal separator (2,5 is 2.5).",
                    es: "\(name) admite un solo argumento; la coma es el separador decimal (2,5)."))
            }
            throw error(localized(
                "Séparez les arguments de \(name) par « ; » : la virgule est le séparateur décimal, par exemple \(name)(2,5; 3).",
                en: "Separate the arguments of \(name) with “;”, because Eval reads a comma as a decimal separator: for example \(name)(2.5; 3).",
                es: "Separa los argumentos de \(name) con «;»: la coma es el separador decimal, por ejemplo \(name)(2,5; 3)."))
        }
        guard current == .rightParenthesis else {
            throw error(localized(
                "La fonction \(name) attend un argument entre parenthèses.",
                en: "The function \(name) takes an argument in parentheses.",
                es: "La función \(name) espera un argumento entre paréntesis."))
        }
        advance()
        guard function.arity.contains(count) else {
            var message = Self.arityMessage(name, function, count: count)
            if count == 1, tokens[start].literal?.hasDecimalComma == true, position - start == 2 {
                message += localized(
                    " Attention : avec une virgule, 2,3 est un nombre décimal.",
                    en: " Note that with a comma, 2,3 is a decimal number.",
                    es: " Atención: con una coma, 2,3 es un número decimal.")
            }
            throw CalculationError.invalid(message)
        }
        record(.call(function.name), from: start - 2, at: start - 1)
        return function.name
    }

    private static func arityMessage(_ name: String, _ function: FunctionSpec, count: Int) -> String {
        let arity = function.arity
        if arity.upperBound == 1 { return localized(
            "\(name) attend un seul argument.",
            en: "\(name) takes a single argument.",
            es: "\(name) admite un solo argumento.") }
        if arity.lowerBound == 1 { return localized(
            "\(name) attend 1 ou 2 arguments : \(name)(x) ou \(function.example).",
            en: "\(name) takes 1 or 2 arguments: \(name)(x) or \(function.example).",
            es: "\(name) admite 1 o 2 argumentos: \(name)(x) o \(function.example).") }
        if count > arity.upperBound, arity.lowerBound != arity.upperBound {
            return localized(
                "\(name) accepte au plus \(arity.upperBound) arguments.",
                en: "\(name) takes at most \(arity.upperBound) arguments.",
                es: "\(name) admite como máximo \(arity.upperBound) argumentos.")
        }
        let count = localized("\(arity.lowerBound) arguments", en: "\(arity.lowerBound) arguments", es: "\(arity.lowerBound) argumentos")
        let amount = arity.lowerBound == arity.upperBound ? count : localized("au moins ", en: "at least ", es: "al menos ") + count
        return localized(
            "\(name) attend \(amount) séparés par « ; », par exemple \(function.example).",
            en: "\(name) takes \(amount) separated by “;”, for example \(function.example).",
            es: "\(name) espera \(amount) separados por «;», por ejemplo \(function.example).")
    }

    /// Only known units are consumed here. `5 m * a` therefore leaves `a` in
    /// the variable namespace, while `5 kg*m/s²` uses SI units throughout.
    private mutating func parseUnitProduct() throws -> Expression {
        var expression = try parseUnitPower()
        while true {
            if (current == .multiply || current == .divide),
               position + 1 < tokens.count,
               !tokens[position].hasLeadingWhitespace,
               !tokens[position + 1].hasLeadingWhitespace,
               isUnitToken(tokens[position + 1].kind) {
                let operation: Expression.BinaryOperator = current == .multiply ? .multiply : .divide
                advance()
                expression = .binary(operation, expression, try parseUnitPower())
            } else if isUnitToken(current) {
                expression = .binary(.multiply, expression, try parseUnitPower())
            } else {
                return expression
            }
        }
    }

    private mutating func parseUnitPower() throws -> Expression {
        guard case .identifier(let symbol) = current else { throw error(localized("Une unité est attendue.", en: "A unit is expected.", es: "Se espera una unidad.")) }
        let start = position
        unitTokens.insert(start)
        advance()
        let unit = Expression.unit(symbol)
        if current == .power {
            let operatorPosition = position
            advance()
            let power = Expression.binary(.power, unit, try parseUnary(units: .none))
            record(.power, from: start, at: operatorPosition)
            return power
        }
        return unit
    }

    private func isUnitToken(_ token: TokenKind) -> Bool {
        if case .identifier(let name) = token { return UnitCatalog.lookup(name) != nil }
        return false
    }

    private func startsPrimary(_ token: TokenKind) -> Bool {
        switch token {
        case .number, .identifier, .leftParenthesis: return true
        case .bar: return !isInsideBars
        default: return false
        }
    }

    /// Functions by spelling. `log10` keeps its own name; the inverse trigonometric
    /// functions accept the arc spellings.
    static func function(named name: String) -> FunctionSpec? {
        func spec(_ canonical: String, _ arity: ClosedRange<Int> = 1...1, _ example: String = "") -> FunctionSpec {
            FunctionSpec(name: canonical, arity: arity, example: example)
        }
        switch name {
        case "sqrt", "√": return spec("sqrt")
        case "arcsin": return spec("asin")
        case "arccos": return spec("acos")
        case "arctan": return spec("atan")
        case "sin", "cos", "tan", "asin", "acos", "atan", "sinh", "cosh", "tanh", "abs", "exp", "ln", "log10",
             "cbrt", "floor", "ceil", "round":
            return spec(name)
        case "log": return spec(name, 1...2, "log(x; b)")
        case "atan2": return spec(name, 2...2, "atan2(y; x)")
        case "root": return spec(name, 2...2, "root(x; n)")
        case "min", "max": return spec(name, 2...50, "\(name)(a; b)")
        default: return nil
        }
    }

    /// Whether the name is a function, which a call `name(…)` reaches even if a variable shares it.
    static func isFunctionName(_ name: String) -> Bool {
        name != "√" && function(named: name) != nil
    }

    static func isIdentifier(_ source: String) -> Bool {
        guard let first = source.first, isIdentifierStart(first), first != "√" else { return false }
        return source.dropFirst().allSatisfy { isIdentifierContinuation($0) }
    }

    /// `∆` is the increment sign, which Mac keyboards type for Δ.
    static func isIdentifierStart(_ character: Character) -> Bool {
        character.isLetter || character == "_" || character == "°"
            || character == "µ" || character == "Ω" || character == "ℏ"
            || character == "π" || character == "√" || character == "∆"
    }

    /// √ and ° end a name: a√2 is a·√2 and θ° is θ·°. ∞ only follows, as in R_∞, and so do primes.
    private static func isIdentifierContinuation(_ character: Character) -> Bool {
        (isIdentifierStart(character) && character != "√" && character != "°")
            || "0123456789₀₁₂₃₄₅₆₇₈₉∞".contains(character) || isPrime(character)
    }

    /// The prime of f′ or OA′, which keyboards write as an apostrophe.
    static func isPrime(_ character: Character) -> Bool { character == "'" || character == "’" || character == "′" }

    private static let superscriptDigits: [Character: Character] = [
        "⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4",
        "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9",
        "⁻": "-", "⁺": "+"
    ]

    private static func tokenize(_ source: String, origin: Int = 0, names: SheetNames = SheetNames()) throws -> [Token] {
        let characters = Array(source)
        guard characters.count <= 2_000 else {
            throw CalculationError.invalid(localized(
                "Ligne trop longue (2 000 caractères maximum).",
                en: "The line is too long (2,000 characters at most).",
                es: "Línea demasiado larga (2000 caracteres como máximo)."))
        }
        func failure(_ message: String, at offset: Int) -> CalculationError {
            .invalid(located(message, column: origin + offset + 1))
        }
        var result: [Token] = []
        var index = 0
        let superscripts = Self.superscriptDigits

        while index < characters.count {
            let character = characters[index]
            let column = index + 1
            if character.isWhitespace { index += 1; continue }
            let first = result.count
            defer { for token in first..<result.count where result[token].end < 0 { result[token].end = index } }
            let isSpaced = index > 0 && characters[index - 1].isWhitespace
            let simple: TokenKind?
            switch character {
            case "+": simple = .plus
            case "-", "−", "–": simple = .minus
            case "*", "×", "·", "⋅", "•": simple = .multiply
            case "/", "÷": simple = .divide
            case "^": simple = .power
            case "(": simple = .leftParenthesis
            case ")": simple = .rightParenthesis
            case "|": simple = .bar
            case ";": simple = .semicolon
            case ",": simple = NumberLiteral.isDecimalComma(at: index, in: characters) ? nil : .comma
            case "!": simple = .factorial
            // U.I and 5,2.10^3: a point that multiplies.
            case ".": simple = NumberLiteral.multiplies(at: index, in: characters)
                || (result.last?.end == index && NumberLiteral.startsPowerOfTen(at: index, in: characters)) ? .multiply : nil
            default: simple = nil
            }
            if let simple {
                result.append(Token(kind: simple, column: column, hasLeadingWhitespace: isSpaced))
                index += 1
            } else if superscripts[character] != nil {
                var exponent = ""
                while index < characters.count, let digit = superscripts[characters[index]] {
                    exponent.append(digit)
                    index += 1
                }
                guard let number = Double(exponent), number.isFinite else {
                    throw failure(localized(
                        "Exposant en indice supérieur invalide.",
                        en: "Invalid superscript exponent.",
                        es: "Exponente en superíndice no válido."), at: column - 1)
                }
                result.append(Token(kind: .power, column: column, end: column - 1))
                result.append(Token(kind: .number(number), column: column))
            } else if character == "√" {
                result.append(Token(kind: .identifier("√"), column: column))
                index += 1
            } else if character == "%" {
                result.append(Token(kind: .identifier("%"), column: column, hasLeadingWhitespace: isSpaced))
                index += 1
            } else if let sign = temperatureSigns[character] {
                result.append(Token(kind: .identifier(sign), column: column, hasLeadingWhitespace: isSpaced))
                index += 1
            } else if NumberLiteral.starts(at: index, in: characters) {
                do {
                    let literal = try NumberLiteral.scan(characters, at: index)
                    index = literal.range.upperBound
                    result.append(Token(kind: .number(literal.value), column: column, literal: literal))
                } catch NumberLiteral.Failure.noDigits {
                    throw failure(localized(
                        "Nombre décimal invalide.",
                        en: "Invalid decimal number.",
                        es: "Número decimal no válido."), at: column - 1)
                } catch NumberLiteral.Failure.secondSeparator(let offset) {
                    throw failure(localized(
                        "Un nombre ne peut contenir qu’un seul séparateur décimal.",
                        en: "A number can only have one decimal separator.",
                        es: "Un número solo puede tener un separador decimal."), at: offset)
                } catch {
                    throw failure(localized(
                        "Ce nombre dépasse la plage de calcul.",
                        en: "This number is out of range.",
                        es: "Este número está fuera del intervalo de cálculo."), at: column - 1)
                }
            } else if isIdentifierStart(character) || character == "º" {
                let start = index
                index += 1
                while index < characters.count, isIdentifierContinuation(characters[index]) {
                    index += 1
                }
                var name = String(characters[start..<index]), isSpaced = isSpaced
                // 2πr and 4πε₀ are products: π starts no name, unless the sheet declares it.
                if character == "π", start + 1 < index, isIdentifierStart(characters[start + 1]), !names.isDeclared(name) {
                    (name, index) = ("π", start + 1)
                }
                // The ordinal sign of a Spanish keyboard stands for the degree: 30º, 20 ºC.
                if character == "º" { name = "°" + name.dropFirst() }
                if let scale = temperatureScale(name, characters, after: index, names: names) {
                    (name, index) = scale
                    isSpaced = true
                }
                if let pieces = durationPieces(name, after: result.last, names: names), result.last?.end == start {
                    var offset = start
                    for piece in pieces {
                        let end = offset + piece.count
                        let literal = Double(piece).map { value in
                            NumberLiteral(value: value, normalized: piece, range: offset..<end)
                        }
                        result.append(Token(kind: literal.map { .number($0.value) } ?? .identifier(piece),
                                            column: offset + 1, literal: literal, end: end))
                        offset = end
                    }
                } else {
                    result.append(Token(kind: .identifier(names.spelling(of: name)), column: column, hasLeadingWhitespace: isSpaced))
                }
            } else if character.isCurrencySymbol {
                throw failure(localized(
                    "Eval ne connaît pas les monnaies : écrivez le nombre sans « \(character) ».",
                    en: "Eval does not know currencies: write the number without “\(character)”.",
                    es: "Eval no conoce las monedas: escribe el número sin «\(character)»."), at: column - 1)
            } else {
                throw failure(localized(
                    "Caractère « \(character) » non reconnu.",
                    en: "Unrecognized character “\(character)”.",
                    es: "Carácter «\(character)» no reconocido."), at: column - 1)
            }
            guard result.count <= 1_000 else {
                throw CalculationError.invalid(localized(
                    "Expression trop longue (1 000 éléments maximum).",
                    en: "The expression is too long (1,000 elements at most).",
                    es: "Expresión demasiado larga (1000 elementos como máximo)."))
            }
        }
        result.append(Token(kind: .end, column: characters.count + 1, end: characters.count + 1))
        return result
    }

    private static let temperatureSigns: [Character: String] = ["℃": "°C", "℉": "°F"]

    private static let temperatureScales = [
        "C": "°C", "Celsius": "°C", "celsius": "°C", "F": "°F", "Fahrenheit": "°F", "fahrenheit": "°F",
        "K": "K", "Kelvin": "K", "kelvin": "K"
    ]

    /// The unit of `20° C`, `68 deg F` or `20 degrés Celsius`, and where it ends. Nobody writes the product
    /// of an angle and a charge this way, nor that of an angle and a concentration named C.
    private static func temperatureScale(_ word: String, _ characters: [Character], after end: Int, names: SheetNames) -> (unit: String, end: Int)? {
        guard ["°", "deg", "degré", "degrés", "degree", "degrees", "grado", "grados"].contains(word), !names.isVariable(word) else { return nil }
        let start = end + characters[end...].prefix(while: \.isWhitespace).count
        let scale = String(characters[start...].prefix(while: isIdentifierContinuation))
        return temperatureScales[scale].map { ($0, start + scale.count) }
    }

    /// The units and numbers of a duration written without spaces after its hours or
    /// minutes: `h30` in 1h30, `h05min10s`, `min30`. Nil for any other name.
    private static func durationPieces(_ name: String, after number: Token?, names: SheetNames) -> [String]? {
        guard name.hasPrefix("h") || name.hasPrefix("min"), !names.isVariable(name),
              let literal = number?.literal, literal.normalized.allSatisfy(NumberLiteral.isDigit) else { return nil }
        var rest = Substring(name)
        var pieces: [String] = []
        for unit in ["h", "min", "s"] {
            guard rest.hasPrefix(unit) else { continue }
            // Two units need a number between them.
            if !pieces.isEmpty, pieces.last?.last?.isNumber != true { return nil }
            pieces.append(unit)
            rest = rest.dropFirst(unit.count)
            let digits = rest.prefix(while: NumberLiteral.isDigit)
            guard !digits.isEmpty else { break }
            guard digits.count == 2, let value = Int(digits), value < 60 else { return nil }
            pieces.append(String(digits))
            rest = rest.dropFirst(digits.count)
        }
        return rest.isEmpty && pieces.count > 1 ? pieces : nil
    }
}

/// A structural node of a parsed expression, located by character offsets in
/// its source. The structured editor turns these nodes into 2D layouts.
struct ExpressionSyntax: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// `a / b`, outside a unit suffix such as `5 m/s`.
        case division
        /// `a^b` or `a²`, including unit powers.
        case power
        /// A bare `√x`; `√(x)` is a call to sqrt.
        case radical
        /// A function call with its canonical name.
        case call(String)
    }

    let kind: Kind
    let range: Range<Int>
    /// The operands (`division`, `power`), the radicand or the arguments, without the operators.
    let parts: [Range<Int>]
}

extension ExpressionParser {
    fileprivate struct RecordedNode {
        let kind: ExpressionSyntax.Kind
        let start: Int, operatorPosition: Int, end: Int
    }

    /// Records the node from token `start` to the current position.
    @inline(never)
    private mutating func record(_ kind: ExpressionSyntax.Kind, from start: Int, at operatorPosition: Int) {
        guard recorded != nil else { return }
        recorded?.append(RecordedNode(kind: kind, start: start, operatorPosition: operatorPosition, end: position))
    }

    /// The structural nodes of a valid expression, or nil when it does not parse.
    static func syntax(of source: String, names: SheetNames = SheetNames()) -> [ExpressionSyntax]? {
        guard var parser = try? ExpressionParser(source, names: names) else { return nil }
        parser.recorded = []
        guard (try? parser.parse()) != nil, let nodes = parser.recorded else { return nil }
        let tokens = parser.tokens
        func characters(_ range: Range<Int>) -> Range<Int> {
            range.isEmpty ? tokens[range.lowerBound].column - 1..<tokens[range.lowerBound].column - 1
                : tokens[range.lowerBound].column - 1..<tokens[range.upperBound - 1].end
        }
        return nodes.map { node in
            let parts: [Range<Int>]
            switch node.kind {
            case .division, .power:
                parts = [node.start..<node.operatorPosition, node.operatorPosition + 1..<node.end]
            case .radical:
                parts = [node.operatorPosition + 1..<node.end]
            case .call:
                // Arguments are split at the `;` of the call's own level.
                var bounds: [Range<Int>] = [], start = node.operatorPosition + 1, depth = 0
                for index in start..<node.end - 1 {
                    switch tokens[index].kind {
                    case .leftParenthesis: depth += 1
                    case .rightParenthesis: depth -= 1
                    case .semicolon where depth == 0:
                        bounds.append(start..<index)
                        start = index + 1
                    default: break
                    }
                }
                parts = bounds + [start..<node.end - 1]
            }
            return ExpressionSyntax(kind: node.kind, range: characters(node.start..<node.end), parts: parts.map(characters))
        }
    }

    /// Whether `source` is one operand that binds tighter than `*` and `/`: a
    /// number, a name, a call or a parenthesized group, possibly raised to a
    /// power. `b/x` then divides by the whole of `x`.
    static func isSingleOperand(_ source: String) -> Bool {
        guard let tokens = try? tokenize(source) else { return false }
        var index = 0
        func closing(_ open: Int) -> Int? {
            var depth = 0
            for position in open..<tokens.count {
                if tokens[position].kind == .leftParenthesis { depth += 1 }
                if tokens[position].kind == .rightParenthesis {
                    depth -= 1
                    if depth == 0 { return position }
                }
            }
            return nil
        }
        func operand() -> Bool {
            switch tokens[index].kind {
            case .number:
                index += 1
            case .identifier(let name):
                index += 1
                let isFunction = function(named: name) != nil
                // In sin²(x), the power comes before the argument.
                if isFunction, name != "√", tokens[index].kind == .power, case .number = tokens[index + 1].kind,
                   tokens[index + 2].kind == .leftParenthesis { index += 2 }
                if tokens[index].kind == .leftParenthesis {
                    guard isFunction, let close = closing(index) else { return false }
                    index = close + 1
                } else if name == "√" {
                    return false
                }
            case .leftParenthesis:
                guard let close = closing(index) else { return false }
                index = close + 1
            case .bar:
                guard let close = tokens[(index + 1)...].firstIndex(where: { $0.kind == .bar }) else { return false }
                index = close + 1
            default:
                return false
            }
            while tokens[index].kind == .factorial { index += 1 }
            guard tokens[index].kind == .power else { return true }
            index += 1
            if tokens[index].kind == .minus || tokens[index].kind == .plus { index += 1 }
            return operand()
        }
        return operand() && tokens[index].kind == .end
    }
}
