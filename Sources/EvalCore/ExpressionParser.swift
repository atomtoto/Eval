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
    case function(String, [Expression])
    /// `n!`, a postfix factorial that binds tighter than `^` and a unary minus.
    case factorial(Expression)
    /// An unspaced unit chain after a number, such as 72km/h: units unless
    /// the sheet declares one of its symbols.
    case compactUnits(Expression)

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
        switch self {
        case .number: return true
        case .unary(_, let argument), .factorial(let argument):
            return argument.isNumericExpression
        case .function(_, let arguments):
            return arguments.allSatisfy(\.isNumericExpression)
        case .binary(_, let left, let right):
            return left.isNumericExpression && right.isNumericExpression
        case .identifier, .unit, .compactUnits: return false
        }
    }
}

enum CalculationError: Error, LocalizedError, Sendable {
    case invalid(String)
    /// A cycle, or a depth limit reached along one: the message depends on
    /// where evaluation started, so it is shown unchanged and never remembered.
    case circular(String)
    /// Names the declaration at fault instead of repeating its own diagnostic.
    case dependency(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let message), .circular(let message), .dependency(let message): return message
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
    private enum TokenKind: Equatable {
        case number(Double), identifier(String)
        case plus, minus, multiply, divide, power, leftParenthesis, rightParenthesis
        /// `;` separates function arguments; a `,` not followed by a digit is a stray comma.
        case semicolon, comma, factorial
        case end
    }

    private struct Token {
        let kind: TokenKind
        let column: Int
        var hasLeadingWhitespace = false
        /// A number written with a decimal comma, such as 2,3.
        var hasDecimalComma = false
        /// The character offset just past the token; the `^` implied by a superscript is empty.
        var end = -1
    }

    /// A function's canonical name and the number of arguments it accepts.
    struct FunctionSpec {
        let name: String
        let arity: ClosedRange<Int>
        let example: String
    }

    private let tokens: [Token]
    private var position = 0
    private var nesting = 0
    /// Structural nodes, recorded only by `syntax(of:)`.
    private var recorded: [RecordedNode]?

    init(_ source: String) throws {
        tokens = try Self.tokenize(source)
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
        .invalid(localized(
            "\(message) (colonne \(tokens[position].column))",
            en: "\(message) (column \(tokens[position].column))",
            es: "\(message) (columna \(tokens[position].column))"))
    }

    private mutating func enter() throws {
        nesting += 1
        guard nesting <= 80 else { throw error(localized(
            "Expression trop imbriquée (80 niveaux maximum).",
            en: "The expression is nested too deeply (80 levels at most).",
            es: "Expresión demasiado anidada (80 niveles como máximo).")) }
    }

    private mutating func parseAddition() throws -> Expression {
        var expression = try parseMultiplication()
        while current == .plus || current == .minus {
            let operation: Expression.BinaryOperator = current == .plus ? .add : .subtract
            advance()
            expression = .binary(operation, expression, try parseMultiplication())
        }
        return expression
    }

    private mutating func parseMultiplication() throws -> Expression {
        let start = position
        var expression = try parseUnary()
        while true {
            if current == .multiply || current == .divide {
                let operation: Expression.BinaryOperator = current == .multiply ? .multiply : .divide
                let operatorPosition = position
                advance()
                expression = .binary(operation, expression, try parseUnary())
                if operation == .divide { record(.division, from: start, at: operatorPosition) }
            } else if startsPrimary(current) {
                try rejectConsecutiveNumbers()
                expression = .binary(.multiply, expression, try parseUnary())
            } else {
                return expression
            }
        }
    }

    // The recursive path (addition → … → primary → call → addition) runs once per
    // nesting level, on stacks as small as 512 KB in debug builds. Its functions
    // therefore stay lean: bulky or rarely taken code lives in `@inline(never)`
    // helpers, whose frames are gone before the recursion goes deeper.
    @inline(never)
    private func rejectConsecutiveNumbers() throws {
        if case .number = current, case .number = tokens[position - 1].kind {
            throw error(localized(
                "Deux nombres consécutifs nécessitent un opérateur. Les séparateurs de milliers ne sont pas pris en charge.",
                en: "Two numbers in a row need an operator. Thousands separators are not supported.",
                es: "Dos números seguidos necesitan un operador. No se admiten separadores de millares."))
        }
    }

    private mutating func parseUnary(allowUnitSuffix: Bool = true) throws -> Expression {
        try enter()
        defer { nesting -= 1 }
        if current == .plus || current == .minus {
            let operation: Expression.UnaryOperator = current == .plus ? .plus : .minus
            advance()
            return .unary(operation, try parseUnary(allowUnitSuffix: allowUnitSuffix))
        }
        return try parsePower(allowUnitSuffix: allowUnitSuffix)
    }

    private mutating func parsePower(allowUnitSuffix: Bool) throws -> Expression {
        let start = position
        var expression = try parsePrimary()
        while current == .factorial {
            advance()
            expression = .factorial(expression)
        }
        if current == .power {
            let operatorPosition = position
            advance()
            expression = .binary(.power, expression, try parseUnary(allowUnitSuffix: false))
            record(.power, from: start, at: operatorPosition)
        }
        return try parseUnitSuffix(expression, allowUnitSuffix: allowUnitSuffix)
    }

    /// `3 m`, `72km/h`, `3g/cm³`: units written after a numeric expression.
    @inline(never)
    private mutating func parseUnitSuffix(_ expression: Expression, allowUnitSuffix: Bool) throws -> Expression {
        if allowUnitSuffix, expression.isNumericExpression,
           tokens[position].hasLeadingWhitespace, isUnitToken(current) {
            return .binary(.multiply, expression, try parseUnitProduct())
        }
        // 72km/h or 3g/cm³: an unspaced chain joined by an operator reads as
        // units, whereas a lone 3g keeps the variable namespace.
        if allowUnitSuffix, expression.isNumericExpression, !tokens[position].hasLeadingWhitespace,
           isUnitToken(current), position + 2 < tokens.count,
           [.multiply, .divide, .power].contains(tokens[position + 1].kind),
           !tokens[position + 1].hasLeadingWhitespace, !tokens[position + 2].hasLeadingWhitespace {
            let start = position, mark = recorded?.count
            let units = try parseUnitProduct()
            if position - start > 1 { return .binary(.multiply, expression, .compactUnits(units)) }
            position = start
            if let mark { recorded?.removeSubrange(mark...) }
        }
        return expression
    }

    private mutating func parsePrimary() throws -> Expression {
        switch current {
        case .number(let value):
            advance()
            return .number(value)
        case .identifier(let name):
            advance()
            if current == .leftParenthesis, let function = Self.function(named: name) {
                advance()
                return try parseCall(name, function)
            }
            return try parseBareIdentifier(name)
        case .leftParenthesis:
            advance()
            let expression = try parseAddition()
            try closeParenthesis()
            return expression
        default:
            throw primaryError()
        }
    }

    /// A name not followed by `(`: a variable or unit, or `√`.
    @inline(never)
    private mutating func parseBareIdentifier(_ name: String) throws -> Expression {
        let function = Self.function(named: name)
        if function?.name == "sqrt", name == "√" {
            // A spaced unit stays outside the root: √2 m is (√2)·m.
            let start = position - 1
            let argument = try parseUnary(allowUnitSuffix: false)
            record(.radical, from: start, at: start)
            return .function("sqrt", [argument])
        }
        // A function name is a call only when followed by `(`. Otherwise it is an
        // ordinary name: a variable called max, or the unit min. When nothing
        // declares it, the engine suggests the call syntax.
        return .identifier(name)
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

    /// The arguments after `name(`, separated by `;`. The decimal comma makes `,`
    /// ambiguous, so it is explained instead of guessed.
    private mutating func parseCall(_ name: String, _ function: FunctionSpec) throws -> Expression {
        let start = position
        var arguments = [try parseAddition()]
        while current == .semicolon {
            advance()
            arguments.append(try parseAddition())
        }
        try closeCall(name, function, count: arguments.count, start: start)
        record(.call(function.name), from: start - 2, at: start - 1)
        return .function(function.name, arguments)
    }

    @inline(never)
    private mutating func closeCall(_ name: String, _ function: FunctionSpec, count: Int, start: Int) throws {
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
            if count == 1, tokens[start].hasDecimalComma, position - start == 2 {
                message += localized(
                    " Attention : avec une virgule, 2,3 est un nombre décimal.",
                    en: " Note that with a comma, 2,3 is a decimal number.",
                    es: " Atención: con una coma, 2,3 es un número decimal.")
            }
            throw CalculationError.invalid(message)
        }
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
        advance()
        let unit = Expression.unit(symbol)
        if current == .power {
            let operatorPosition = position
            advance()
            let power = Expression.binary(.power, unit, try parseUnary(allowUnitSuffix: false))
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

    private static func isIdentifierStart(_ character: Character) -> Bool {
        character.isLetter || character == "_" || character == "°"
            || character == "µ" || character == "Ω" || character == "ℏ"
            || character == "π" || character == "√"
    }

    /// √ and ° end a name: a√2 is a·√2 and θ° is θ·°. ∞ only follows, as in R_∞.
    private static func isIdentifierContinuation(_ character: Character) -> Bool {
        (isIdentifierStart(character) && character != "√" && character != "°")
            || "0123456789₀₁₂₃₄₅₆₇₈₉∞".contains(character)
    }

    private static let superscriptDigits: [Character: Character] = [
        "⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4",
        "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9",
        "⁻": "-", "⁺": "+"
    ]

    private static func tokenize(_ source: String) throws -> [Token] {
        let characters = Array(source)
        guard characters.count <= 2_000 else {
            throw CalculationError.invalid(localized(
                "Ligne trop longue (2 000 caractères maximum).",
                en: "The line is too long (2,000 characters at most).",
                es: "Línea demasiado larga (2000 caracteres como máximo)."))
        }
        var result: [Token] = []
        var index = 0
        let superscripts = Self.superscriptDigits

        func isASCIIDigit(_ character: Character) -> Bool { "0123456789".contains(character) }
        // A comma is decimal only before a digit: 2,5 is a number, max(2, 3) has a comma.
        func isDecimalComma(at position: Int) -> Bool {
            position + 1 < characters.count && characters[position] == "," && isASCIIDigit(characters[position + 1])
        }

        while index < characters.count {
            let character = characters[index]
            let column = index + 1
            if character.isWhitespace { index += 1; continue }
            let first = result.count
            defer { for token in first..<result.count where result[token].end < 0 { result[token].end = index } }
            let simple: TokenKind?
            switch character {
            case "+": simple = .plus
            case "-", "−", "–": simple = .minus
            case "*", "×", "·", "⋅": simple = .multiply
            case "/", "÷": simple = .divide
            case "^": simple = .power
            case "(": simple = .leftParenthesis
            case ")": simple = .rightParenthesis
            case ";": simple = .semicolon
            case ",": simple = isDecimalComma(at: index) ? nil : .comma
            case "!": simple = .factorial
            default: simple = nil
            }
            if let simple {
                result.append(Token(kind: simple, column: column,
                                    hasLeadingWhitespace: index > 0 && characters[index - 1].isWhitespace))
                index += 1
            } else if superscripts[character] != nil {
                var exponent = ""
                while index < characters.count, let digit = superscripts[characters[index]] {
                    exponent.append(digit)
                    index += 1
                }
                guard let number = Double(exponent), number.isFinite else {
                    throw CalculationError.invalid(localized(
                        "Exposant en indice supérieur invalide (colonne \(column)).",
                        en: "Invalid superscript exponent (column \(column)).",
                        es: "Exponente en superíndice no válido (columna \(column))."))
                }
                result.append(Token(kind: .power, column: column, end: column - 1))
                result.append(Token(kind: .number(number), column: column))
            } else if character == "√" {
                result.append(Token(kind: .identifier("√"), column: column))
                index += 1
            } else if character == "%" {
                result.append(Token(kind: .identifier("%"), column: column,
                                    hasLeadingWhitespace: index > 0 && characters[index - 1].isWhitespace))
                index += 1
            } else if isASCIIDigit(character) || character == "." || isDecimalComma(at: index) {
                let start = index
                var decimalSeen = false
                var hasComma = false
                var digits = 0
                while index < characters.count {
                    let next = characters[index]
                    if isASCIIDigit(next) { digits += 1; index += 1 }
                    else if next == "." || isDecimalComma(at: index), !decimalSeen {
                        decimalSeen = true
                        hasComma = next == ","
                        index += 1
                    } else { break }
                }
                guard digits > 0 else {
                    throw CalculationError.invalid(localized(
                        "Nombre décimal invalide (colonne \(column)).",
                        en: "Invalid decimal number (column \(column)).",
                        es: "Número decimal no válido (columna \(column))."))
                }
                if index < characters.count, characters[index] == "." || isDecimalComma(at: index) {
                    throw CalculationError.invalid(localized(
                        "Un nombre ne peut contenir qu’un seul séparateur décimal (colonne \(index + 1)).",
                        en: "A number can only have one decimal separator (column \(index + 1)).",
                        es: "Un número solo puede tener un separador decimal (columna \(index + 1))."))
                }
                // An e/E is a scientific exponent only when followed by digits.
                if index < characters.count, characters[index] == "e" || characters[index] == "E" {
                    var end = index + 1
                    if end < characters.count, "+-−–".contains(characters[end]) {
                        end += 1
                    }
                    if end < characters.count, isASCIIDigit(characters[end]) {
                        index = end + 1
                        while index < characters.count, isASCIIDigit(characters[index]) { index += 1 }
                    }
                }
                let literal = String(characters[start..<index])
                    .replacingOccurrences(of: ",", with: ".")
                    .replacingOccurrences(of: "−", with: "-")
                    .replacingOccurrences(of: "–", with: "-")
                guard let value = Double(literal), value.isFinite else {
                    throw CalculationError.invalid(localized(
                        "Ce nombre dépasse la plage de calcul (colonne \(column)).",
                        en: "This number is out of range (column \(column)).",
                        es: "Este número está fuera del intervalo de cálculo (columna \(column))."))
                }
                result.append(Token(kind: .number(value), column: column, hasDecimalComma: hasComma))
            } else if isIdentifierStart(character) {
                let start = index
                index += 1
                while index < characters.count, isIdentifierContinuation(characters[index]) {
                    index += 1
                }
                result.append(Token(kind: .identifier(String(characters[start..<index])), column: column,
                                    hasLeadingWhitespace: start > 0 && characters[start - 1].isWhitespace))
            } else {
                throw CalculationError.invalid(localized(
                    "Caractère « \(character) » non reconnu (colonne \(column)).",
                    en: "Unrecognized character “\(character)” (column \(column)).",
                    es: "Carácter «\(character)» no reconocido (columna \(column))."))
            }
            guard result.count <= 1_000 else {
                throw CalculationError.invalid(localized(
                    "Expression trop longue (1 000 éléments maximum).",
                    en: "The expression is too long (1,000 elements at most).",
                    es: "Expresión demasiado larga (1000 elementos como máximo)."))
            }
        }
        result.append(Token(kind: .end, column: characters.count + 1))
        return result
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
    static func syntax(of source: String) -> [ExpressionSyntax]? {
        guard var parser = try? ExpressionParser(source) else { return nil }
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
                if tokens[index].kind == .leftParenthesis {
                    guard function(named: name) != nil, let close = closing(index) else { return false }
                    index = close + 1
                } else if name == "√" {
                    return false
                }
            case .leftParenthesis:
                guard let close = closing(index) else { return false }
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
