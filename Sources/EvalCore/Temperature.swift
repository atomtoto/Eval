import Foundation

/// Temperatures in °C and °F, whose zero is not the absolute zero.
///
/// `20 °C` stands for 293.15 K when it is a temperature, and for 20 K when it is a
/// difference. The place of the literal tells which: alone in `T = 20 °C`, in
/// `T - 20 °C`, it is a temperature; in `ΔT = 60 °C`, in `4180 J/(kg·°C)`, it is a
/// difference. Where both could be meant, as in `m * c * 60 °C`, the line asks.
enum Temperature {
    /// The zero of a scale in kelvins, for the degree Celsius and the degree Fahrenheit.
    static func zero(of symbol: String) -> Double? {
        switch UnitCatalog.lookup(symbol)?.id {
        case "°C": 273.15
        case "°F": 459.67 * 5 / 9
        default: nil
        }
    }

    /// Where water freezes on a scale: what 273.15 K is in its degrees.
    static func freezingPoint(of unit: UnitDefinition) -> Int? { ["°C": 0, "°F": 32][unit.id] }

    /// What the value of an expression stands for, from its place in the line.
    enum Role {
        /// The value of a name such as T.
        case temperature
        /// The value of a name such as ΔT.
        case difference
        /// A factor, an argument or the side of an equation, where `T - 20 °C` is a difference.
        case inner
        /// A line that only calculates: `T - 20 °C` may be a difference or a lower temperature.
        case unknown
    }

    /// Names that announce a difference: ΔT, delta_T, dT, écart.
    static func namesDifference(_ name: String) -> Bool {
        if ["Δ", "∆", "delta", "Delta", "écart", "ecart", "Écart", "diff", "Diff", "variation"].contains(where: name.hasPrefix) {
            return true
        }
        guard name.first == "d", let second = name.dropFirst().first else { return false }
        return second.isUppercase || second == "θ"
    }

    /// The expression with its temperatures in kelvins, or an error that asks which
    /// reading is meant. Differences keep their degrees, which are worth 1 K or 5/9 K.
    static func reading(_ expression: Expression, role: Role) throws -> Expression {
        guard containsLiteral(expression) else { return expression }
        return try read(expression, role: role, depth: 0)
    }

    /// Searched without recursion: nearly every expression has no such literal.
    static func containsLiteral(_ expression: Expression) -> Bool {
        var pending = [expression]
        while let next = pending.popLast() {
            switch next {
            case .binary(_, let left, let right):
                if literal(next) != nil { return true }
                pending.append(contentsOf: [left, right])
            case .unary(_, let argument), .factorial(let argument): pending.append(argument)
            case .function(_, let arguments): pending.append(contentsOf: arguments)
            case .number, .identifier, .unit, .compactUnits: break
            }
        }
        return false
    }

    /// `20 °C` or `-5 °F`: a number of degrees and their symbol.
    static func literal(_ expression: Expression) -> (degrees: Double, symbol: String)? {
        switch expression {
        case .binary(.multiply, let amount, .unit(let symbol)) where zero(of: symbol) != nil && amount.isNumericExpression:
            guard let degrees = try? NotebookEngine.standaloneQuantity(amount).value else { return nil }
            return (degrees, symbol)
        case .unary(let sign, let argument):
            guard case .binary = argument, let inner = literal(argument) else { return nil }
            return (sign == .minus ? -inner.degrees : inner.degrees, inner.symbol)
        default:
            return nil
        }
    }

    /// The temperature in kelvins.
    static func kelvins(_ degrees: Double, _ symbol: String) -> Double {
        degrees * (UnitCatalog.lookup(symbol)?.quantity.value ?? 1) + (zero(of: symbol) ?? 0)
    }

    private static func read(_ expression: Expression, role: Role, depth: Int) throws -> Expression {
        guard depth <= 200 else { return expression }
        if let literal = literal(expression) {
            guard role != .difference else { return expression }
            let kelvins = kelvins(literal.degrees, literal.symbol)
            guard kelvins >= -1e-9 else { throw belowAbsoluteZero(literal) }
            return .binary(.multiply, .number(max(0, kelvins)), .unit("K"))
        }
        switch expression {
        case .number, .identifier, .unit, .compactUnits:
            return expression
        case .unary(let operation, let argument):
            return .unary(operation, try read(argument, role: role, depth: depth + 1))
        case .factorial(let argument):
            return .factorial(try read(argument, role: .inner, depth: depth + 1))
        case .function(let name, let arguments):
            return .function(name, try arguments.map { try read($0, role: .inner, depth: depth + 1) })
        case .binary(.add, _, _), .binary(.subtract, _, _):
            return try readSum(expression, role: role, depth: depth)
        case .binary(let operation, let left, let right):
            // ΔT = 2 * 5 °C only has differences.
            if role != .difference, let literal = literal(left) ?? literal(right) { throw ambiguous(literal) }
            let inner = role == .difference ? role : .inner
            return .binary(operation, try read(left, role: inner, depth: depth + 1),
                           try read(right, role: inner, depth: depth + 1))
        }
    }

    // MARK: Sums

    private struct SumTerm {
        let expression: Expression
        let isNegative: Bool
        var literal: (degrees: Double, symbol: String)?
        var nature = Nature.temperature
    }

    private enum Nature {
        case temperature, difference
        /// 273,15 K added to degrees converts them by hand.
        case conversion
    }

    /// A sum of two temperatures has no meaning, and the difference of two is not one:
    /// at most one of the terms added is a temperature.
    private static func readSum(_ sum: Expression, role: Role, depth: Int) throws -> Expression {
        var terms: [SumTerm] = []
        var node = sum
        while case .binary(let operation, let left, let right) = node, operation == .add || operation == .subtract {
            terms.insert(term(right, isNegative: operation == .subtract), at: 0)
            node = left
        }
        terms.insert(term(node, isNegative: false), at: 0)
        let literals = terms.filter { $0.literal != nil }
        let others = terms.filter { $0.literal == nil }
        var isTemperature = false
        if let literal = literals.first {
            let hasOnlyDifferences = others.allSatisfy { $0.nature == .difference }
            if others.contains(where: { $0.nature == .conversion }) || (role == .difference && hasOnlyDifferences) {
                isTemperature = false
            } else if literals.count == 2, others.isEmpty, literals.contains(where: \.isNegative) {
                // 80 °C - 20 °C
                isTemperature = true
            } else if literals.count == 1, hasOnlyDifferences, !literal.isNegative {
                // 20 °C + Q / (m * c)
                isTemperature = true
            } else if literals.count == 1, others.count == 1, others[0].isNegative != literal.isNegative,
                      !literal.isNegative || role == .inner || role == .difference {
                // 20 °C - T, or m * c * (T - 20 °C)
                isTemperature = true
            } else if let value = literals.last?.literal {
                throw ambiguous(value)
            }
        }
        let read = try terms.map { term in
            if term.literal != nil {
                return try Self.read(term.expression, role: isTemperature ? .temperature : .difference, depth: depth + 1)
            }
            return try Self.read(term.expression, role: .inner, depth: depth + 1)
        }
        return zip(terms, read).dropFirst().reduce(read[0]) { result, next in
            .binary(next.0.isNegative ? .subtract : .add, result, next.1)
        }
    }

    private static func term(_ expression: Expression, isNegative: Bool) -> SumTerm {
        SumTerm(expression: expression, isNegative: isNegative, literal: literal(expression), nature: nature(expression))
    }

    /// What a term without degrees stands for: a name is a temperature unless it
    /// announces a difference; a product such as Q/(m·c) added to one is a difference.
    private static func nature(_ expression: Expression) -> Nature {
        switch expression {
        case .identifier(let name):
            return namesDifference(name) ? .difference : .temperature
        case .unary(_, let argument):
            return nature(argument)
        case .binary(.multiply, let amount, .unit("K")) where amount.isNumericExpression:
            guard let value = try? NotebookEngine.standaloneQuantity(amount).value else { return .difference }
            return (273...273.2).contains(value) ? .conversion : value < 200 ? .difference : .temperature
        case .function(let name, let arguments):
            return ["min", "max"].contains(name) ? arguments.first.map(nature) ?? .difference : .difference
        case .binary(.add, let left, let right):
            return [left, right].contains { nature($0) == .temperature } ? .temperature : .difference
        default:
            return .difference
        }
    }

    // MARK: Messages

    private static func written(_ degrees: Double, _ symbol: String) -> String {
        QuantityFormatter.number(degrees, significantDigits: QuantityFormatter.preciseDigits) + " " + symbol
    }

    private static func ambiguous(_ literal: (degrees: Double, symbol: String)) -> CalculationError {
        let text = written(literal.degrees, literal.symbol)
        let difference = written(literal.degrees * (UnitCatalog.lookup(literal.symbol)?.quantity.value ?? 1), "K")
        let temperature = written(kelvins(literal.degrees, literal.symbol), "K")
        return .invalid(localized(
            "\(text) peut être un écart ou une température. Écrivez \(difference) pour un écart, \(temperature) pour une température.",
            en: "\(text) may be a difference or a temperature. Write \(difference) for a difference, \(temperature) for a temperature.",
            es: "\(text) puede ser una diferencia o una temperatura. Escribe \(difference) para una diferencia, \(temperature) para una temperatura."))
    }

    private static func belowAbsoluteZero(_ literal: (degrees: Double, symbol: String)) -> CalculationError {
        let text = written(literal.degrees, literal.symbol)
        let zero = written(literal.symbol.hasSuffix("F") ? -459.67 : -273.15, literal.symbol)
        return .invalid(localized(
            "\(text) est au-dessous du zéro absolu (\(zero)).",
            en: "\(text) is below absolute zero (\(zero)).",
            es: "\(text) está por debajo del cero absoluto (\(zero))."))
    }
}
