import Foundation

/// Mathematical layout, independent of the view used to draw it.
/// Atoms include symbols and spacing; structured nodes keep fractions and
/// exponents unambiguous without altering the calculation syntax.
public indirect enum MathFormula: Sendable, Equatable {
    case atom(String)
    case row([MathFormula])
    case fraction(MathFormula, MathFormula)
    case power(MathFormula, MathFormula)
    case radical(MathFormula)
    /// A radical with its index tucked at the upper left, as in ∛x.
    case root(index: MathFormula, radicand: MathFormula)
    case parentheses(MathFormula)
    /// The value of a declaration that can be adjusted (`80 kg` in `m = 80 kg`), so
    /// that a view can make it touchable. It draws like its content.
    case value(MathFormula)
}

public enum MathNotation {
    /// Formats a single notebook line using the calculator's existing parser.
    /// Invalid or incomplete input has no mathematical preview, so the editor
    /// can keep showing the original source and its diagnostic instead.
    /// `names` are those of the sheet (`NotebookEvaluation.names`): `f(3)` is a call or a product.
    public static func formula(_ source: String, names: SheetNames = SheetNames()) -> MathFormula? {
        guard source.count <= 2_000, !source.contains(where: \.isNewline) else { return nil }
        let line = LineSyntax(source), source = line.source
        guard line.arrowCount <= 1 else { return nil }
        let body = line.body.trimmingCharacters(in: .whitespaces)
        guard !body.isEmpty else { return nil }
        let names = names.including(line)
        func parse(_ source: String) throws -> MathFormula { try Self.parse(source, names: names) }

        do {
            var result: MathFormula
            if let separator = line.separatorRange {
                // A single '=' and '==' both display as a mathematical equality.
                guard line.separatorCount == 1 else { return nil }
                let leftSource = source[..<separator.lowerBound].trimmingCharacters(in: .whitespaces)
                let rightSource = source[separator.upperBound..<line.bodyRange.upperBound]
                    .trimmingCharacters(in: .whitespaces)
                guard !leftSource.isEmpty, !rightSource.isEmpty else { return nil }
                // A declaration's name is not parsed as an expression: the
                // engine also accepts names that coincide with function names.
                let left = try line.definitionName.map { MathFormula.atom(symbol($0)) } ?? parse(leftSource)
                if let unit = line.unknownUnit {
                    // The unknown is drawn as a question mark, followed by its unit.
                    result = row([left, .atom(" = "), .atom("?")] + (unit.isEmpty ? [] : [.atom(" "), try parse(unit)]))
                } else {
                    var right = try parse(rightSource)
                    if line.definitionName != nil, !line.isComparison, AdjustableVariable(source: source) != nil {
                        right = .value(right)
                    }
                    result = row([left, .atom(" = "), right])
                }
            } else {
                result = try parse(body)
            }
            if line.arrowRange != nil {
                guard let target = line.conversion, !target.isEmpty else { return nil }
                result = row([result, .atom(" → "), try parse(target)])
            }
            // The request ends the line; an equality has no value to show, so it drops it.
            if line.requestsResult, line.separatorRange == nil || line.definitionName != nil {
                result = row([result, .atom(" =")])
            }
            return result
        } catch {
            return nil
        }
    }

    private static func parse(_ source: String, names: SheetNames) throws -> MathFormula {
        var parser = try ExpressionParser(source, names: names)
        let expression = try parser.parse()
        var renderer = Renderer(numbers: parser.numbers)
        return try renderer.render(expression)
    }

    private enum RenderingError: Error { case tooDeep }

    private struct Renderer {
        /// The numbers left to draw as they were typed, in reading order.
        private var numbers: [(value: Double, literal: NumberLiteral?)]

        init(numbers: [(value: Double, literal: NumberLiteral?)]) {
            self.numbers = numbers
        }

        /// The way a number was typed. The expression rules: it does not always follow the reading order,
        /// since the sine of `sin² 30°` holds 30 and its power comes after. A superscript is an exponent.
        private mutating func literal(of value: Double, isExponent: Bool = false) -> NumberLiteral? {
            guard let index = numbers.firstIndex(where: { $0.value == value && (isExponent || $0.literal != nil) }) else { return nil }
            return numbers.remove(at: index).literal
        }

        mutating func render(_ expression: Expression, depth: Int = 0) throws -> MathFormula {
            // Long sums can form a deep tree even though the parser bounds
            // parenthesis nesting. Bound the visual conversion independently.
            guard depth <= 200 else { throw RenderingError.tooDeep }
            switch expression {
            case .number(let value):
                return number(value, literal: literal(of: value))
            case .identifier(let name):
                return .atom(symbol(name))
            case .unit(let unit):
                return .atom(unit)
            case .compactUnits(let units):
                return try render(units, depth: depth + 1)
            case .unary(let operation, let argument):
                let child = try render(argument, depth: depth + 1)
                let grouped: MathFormula
                switch argument {
                case .binary(.add, _, _), .binary(.subtract, _, _), .unary:
                    grouped = .parentheses(child)
                default:
                    grouped = child
                }
                return row([.atom(operation == .minus ? "−" : "+"), grouped])
            case .function(let name, let arguments):
                var children: [MathFormula] = []
                for argument in arguments { children.append(try render(argument, depth: depth + 1)) }
                if name == Expression.mixedUnits {
                    return row(Array(children.map { [$0] }.joined(separator: [.atom(" ")])))
                }
                return function(name, children)
            case .factorial(let argument):
                let child = try render(argument, depth: depth + 1)
                switch argument {
                case .binary, .unary:
                    return row([.parentheses(child), .atom("!")])
                case .number where isRow(child):
                    return row([.parentheses(child), .atom("!")])
                default:
                    return row([child, .atom("!")])
                }
            case .binary(let operation, let left, let right):
                if operation == .multiply, left.isNumericExpression, case .compactUnits(let units) = right,
                   let attached = units.attachingDegrees(left) {
                    return try render(attached, depth: depth + 1)
                }
                let lhs = try render(left, depth: depth + 1), rhs: MathFormula
                if operation == .power, case .number(let value) = right {
                    rhs = number(value, literal: literal(of: value, isExponent: true))
                } else {
                    rhs = try render(right, depth: depth + 1)
                }
                switch operation {
                case .add:
                    return row([lhs, .atom(" + "), grouped(right, formula: rhs)])
                case .subtract:
                    return row([lhs, .atom(" − "), grouped(right, formula: rhs)])
                case .multiply:
                    if case .unit("°") = right { return row([groupedSum(left, formula: lhs), rhs]) }
                    // The dot of 2 · m tells it from 2 m: where the sheet declares m, only the space makes a unit.
                    let isAttached = if case .compactUnits(.unit) = right { true } else { false }
                    let separator = left.isNumericExpression && isUnitExpression(right) && !isAttached ? " " : " · "
                    return row([groupedSum(left, formula: lhs), .atom(separator), grouped(right, formula: rhs)])
                case .divide:
                    // A fraction bar already groups its whole numerator and
                    // denominator, including sums and nested fractions.
                    return .fraction(lhs, rhs)
                case .power:
                    // sin²(30°): after the parentheses, the square could be that of the angle.
                    if case .function(let name, _) = left, functionsRaisedByName.contains(name),
                       case .number(let value) = right, value >= 2, value == value.rounded(), case .row(let call) = lhs, call.count == 2 {
                        return row([.power(call[0], rhs), call[1]])
                    }
                    let base: MathFormula
                    switch left {
                    case .number(let value) where value < 0:
                        base = .parentheses(lhs)
                    case .number where isRow(lhs):
                        // A scientific literal draws as a product, so it
                        // needs grouping when the whole number is powered.
                        base = .parentheses(lhs)
                    case .unary, .binary:
                        base = .parentheses(lhs)
                    default:
                        base = lhs
                    }
                    return .power(base, rhs)
                }
            }
        }
    }

    /// The functions whose square is written sin²(x), not sin(x)².
    private static let functionsRaisedByName: Set = [
        "sin", "cos", "tan", "asin", "acos", "atan", "sinh", "cosh", "tanh", "ln", "log", "log10"
    ]

    /// Roots keep their index at the upper left of the radical. Other functions list their
    /// arguments separated by « ; », as they are typed.
    private static func function(_ name: String, _ arguments: [MathFormula]) -> MathFormula {
        switch name {
        case "sqrt": return .radical(arguments[0])
        case "abs": return row([.atom("|"), arguments[0], .atom("|")])
        case "cbrt": return .root(index: .atom("3"), radicand: arguments[0])
        case "root": return .root(index: arguments[1], radicand: arguments[0])
        default:
            let display = ["log10": "log₁₀", "asin": "arcsin", "acos": "arccos", "atan": "arctan"][name] ?? symbol(name)
            var list: [MathFormula] = []
            for (index, argument) in arguments.enumerated() {
                if index > 0 { list.append(.atom(EvalLanguage.listSeparator)) }
                list.append(argument)
            }
            return row([.atom(display), .parentheses(row(list))])
        }
    }

    private static func groupedSum(_ expression: Expression, formula: MathFormula) -> MathFormula {
        switch expression {
        case .binary(.add, _, _), .binary(.subtract, _, _): return .parentheses(formula)
        default: return formula
        }
    }

    /// A right operand also keeps its sign apart: a − (−b), not a − −b.
    private static func grouped(_ expression: Expression, formula: MathFormula) -> MathFormula {
        if case .unary = expression { return .parentheses(formula) }
        return groupedSum(expression, formula: formula)
    }

    static func isUnitExpression(_ expression: Expression) -> Bool {
        switch expression {
        case .unit: return true
        case .compactUnits(let units): return isUnitExpression(units)
        case .binary(.multiply, let left, let right), .binary(.divide, let left, let right):
            return isUnitExpression(left) && isUnitExpression(right)
        case .binary(.power, let base, let exponent):
            return isUnitExpression(base) && exponent.isNumericExpression
        default: return false
        }
    }

    private static func row(_ formulas: [MathFormula]) -> MathFormula {
        let flattened = formulas.flatMap { formula -> [MathFormula] in
            if case .row(let children) = formula { return children }
            return [formula]
        }
        return flattened.count == 1 ? flattened[0] : .row(flattened)
    }

    private static func isRow(_ formula: MathFormula) -> Bool {
        if case .row = formula { return true }
        return false
    }

    static let greek: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε",
        "zeta": "ζ", "eta": "η", "theta": "θ", "iota": "ι", "kappa": "κ",
        "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "omicron": "ο",
        "pi": "π", "rho": "ρ", "sigma": "σ", "tau": "τ", "upsilon": "υ",
        "phi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ",
        "Pi": "Π", "Sigma": "Σ", "Upsilon": "Υ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "hbar": "ℏ"
    ]
    private static let greekLetters = Set(greek.values)

    /// Signs that look like letters of `greek`, such as ∆, which Mac keyboards type for Δ.
    private static let lookalikes: [Character: Character] = ["∆": "Δ", "µ": "μ", "ϵ": "ε", "ϑ": "θ", "ϕ": "φ", "ħ": "ℏ"]

    /// What a name that can be typed in several ways looks like on the sheet: the same for `theta` and
    /// `θ`, for `mu_0`, `μ_0` and `μ₀`, or for `f'` and `f’`. Nil for any other name.
    static func appearance(of name: String) -> String? {
        let isASCII = name.utf8.allSatisfy { $0 < 0x80 }
        let drawn = symbol(isASCII ? name : String(name.map { lookalikes[$0] ?? $0 }))
        // Only `symbol` turns an ASCII name into something else.
        if isASCII { return drawn == name ? nil : drawn }
        return drawn.contains { $0 == "′" || greekLetters.contains(String($0)) } ? drawn : nil
    }

    private static func symbol(_ identifier: String) -> String {
        if let exact = greek[identifier] { return exact }
        if let prime = identifier.firstIndex(where: ExpressionParser.isPrime) {
            // θ′, and A′B′ whose letters are two points.
            return symbol(String(identifier[..<prime])) + identifier[prime...].map { ExpressionParser.isPrime($0) ? "′" : $0 }
        }
        let pieces = identifier.split(separator: "_", omittingEmptySubsequences: false).map(String.init)
        if pieces.count == 2, let base = greek[pieces[0]] ?? (greekLetters.contains(pieces[0]) ? pieces[0] : nil),
           !pieces[1].isEmpty, pieces[1].allSatisfy({ "0123456789".contains($0) }) {
            let subscripts = Array("₀₁₂₃₄₅₆₇₈₉")
            let suffix = pieces[1].compactMap { $0.wholeNumberValue }.map { String(subscripts[$0]) }.joined()
            return base + suffix
        }
        return identifier
    }

    /// The typed spelling is kept, trailing zeros included: the ruler writes 9,0 on
    /// purpose to keep its step. A superscript has none.
    private static func number(_ value: Double, literal: NumberLiteral?) -> MathFormula {
        let (mantissa, exponent) = literal.map(\.displayed) ?? plain(value)
        guard let exponent else { return .atom(mantissa) }
        return row([.atom(mantissa), .atom(" × "),
                    .power(.atom("10"), .atom(String(exponent).replacingOccurrences(of: "-", with: "−")))])
    }

    private static func plain(_ value: Double) -> (mantissa: String, exponent: Int?) {
        let parts = String(value).split(separator: "e", omittingEmptySubsequences: false)
        let mantissa = parts[0].hasSuffix(".0") ? parts[0].dropLast(2) : parts[0]
        return (mantissa.replacingOccurrences(of: ".", with: EvalLanguage.decimalSeparator).replacingOccurrences(of: "-", with: "−"),
                parts.count == 2 ? Int(parts[1]) : nil)
    }
}

private extension Expression {
    /// 360°/T with its number above the fraction bar, beside the degree sign that
    /// starts the units. Nil when another unit does.
    func attachingDegrees(_ amount: Expression) -> Expression? {
        switch self {
        case .unit("°"):
            return .binary(.multiply, amount, self)
        case .binary(let operation, let left, let right):
            return left.attachingDegrees(amount).map { .binary(operation, $0, right) }
        default:
            return nil
        }
    }
}
