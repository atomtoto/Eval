import Foundation

/// A function that a sheet defines, such as `f(x) = x² + 1`.
public struct SheetFunction: Hashable, Sendable {
    public let name: String
    public let parameters: [String]

    /// The function as its definition writes it: `f(x; y)`.
    public var signature: String { "\(name)(\(parameters.joined(separator: "; ")))" }

    /// The function that `name(x; y) = …` defines, or nil for any other line.
    public init?(definedBy line: LineSyntax) {
        guard line.separatorCount == 1, !line.isComparison, let separator = line.separatorRange else { return nil }
        let left = line.source[line.bodyRange.lowerBound..<separator.lowerBound].trimmingCharacters(in: .whitespaces)
        guard left.hasSuffix(")"), let open = left.firstIndex(of: "(") else { return nil }
        let name = left[..<open].trimmingCharacters(in: .whitespaces)
        let parameters = left[left.index(after: open)...].dropLast()
            .split(whereSeparator: { $0 == ";" || $0 == "," }).map { $0.trimmingCharacters(in: .whitespaces) }
        guard ExpressionParser.isIdentifier(name), ExpressionParser.function(named: name) == nil,
              (1...10).contains(parameters.count), parameters.allSatisfy(ExpressionParser.isIdentifier),
              Set(parameters).count == parameters.count else { return nil }
        self.name = name
        self.parameters = parameters
    }
}

/// The names a sheet gives a meaning to. The parser and the drawing of a formula need
/// them: `f(3)` is a call when the sheet defines f, and f times 3 otherwise.
public struct SheetNames: Hashable, Sendable {
    /// The names declared with `=`: `exp 2` multiplies when `exp` is one of them.
    var variables: Set<String> = []
    var functions: [String: SheetFunction] = [:]
    /// The names asked for alone, as in `x =`.
    private var requested: Set<String> = []
    /// The names above that hold Greek letters, by what they look like: the first one written.
    private var greekNames: [String: String] = [:]

    public init() {}

    /// The names that a sheet declares, from its text.
    public init(source: String) {
        self.init(lines: source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { LineSyntax(String($0)) })
    }

    /// The names that the lines of a sheet declare. A name declared as a variable is not a function.
    init(lines: [LineSyntax]) {
        let declared = lines.compactMap(\.definitionName)
        variables = Set(declared)
        for line in lines {
            guard let function = SheetFunction(definedBy: line), !variables.contains(function.name),
                  functions[function.name] == nil else { continue }
            functions[function.name] = function
        }
        let asked = lines.compactMap { line in
            let body = line.body.trimmingCharacters(in: .whitespaces)
            return line.requestsValue && ExpressionParser.isIdentifier(body) ? body : nil
        }
        requested = Set(asked)
        for name in declared + functions.keys.sorted() + asked {
            guard let appearance = MathNotation.greekAppearance(of: name), greekNames[appearance] == nil else { continue }
            greekNames[appearance] = name
        }
    }

    /// The name that a word stands for. `theta` and `θ` look alike on the sheet, so they are one
    /// name, written as the sheet first does, even when it is also the name of a constant.
    func spelling(of word: String) -> String {
        guard !greekNames.isEmpty, let name = MathNotation.greekAppearance(of: word).flatMap({ greekNames[$0] }) else { return word }
        // 5 Ω stays a resistance where Omega is declared.
        return variables.contains(word) || UnitCatalog.lookup(word) == nil ? name : word
    }

    /// The names inside the formula of a function, whose parameters come before those of the sheet.
    func inside(_ function: SheetFunction) -> SheetNames {
        var names = self
        for parameter in function.parameters {
            guard let appearance = MathNotation.greekAppearance(of: parameter) else { continue }
            names.greekNames[appearance] = parameter
        }
        return names
    }

    /// How to write a constant in the sheet: by its symbol, or by another of its names when the
    /// sheet declares that one, such as `c0` where `c` is a concentration.
    public func name(of constant: ConstantDefinition) -> String {
        let names = [constant.id] + ConstantCatalog.aliases(for: constant)
        return names.first { name in
            let name = spelling(of: name)
            return !variables.contains(name) && functions[name] == nil
        } ?? constant.id
    }

    /// The functions that the sheet defines, by name.
    public var definedFunctions: [SheetFunction] { functions.values.sorted { $0.name < $1.name } }

    /// The name that words meant to be: `vitesse_moyenne` for `vitesse moyenne` or
    /// `vitesse-moyenne`. Nil for a product of symbols, such as `m a`.
    func joinedName(_ text: String) -> String? {
        guard let parser = try? ExpressionParser(text, names: self) else { return nil }
        var words: [String] = []
        for token in parser.tokens.dropLast() {
            switch token.kind {
            case .identifier(let word): words.append(word)
            case .number where !words.isEmpty && token.literal?.normalized.allSatisfy(NumberLiteral.isDigit) == true:
                words.append(token.literal?.normalized ?? "")
            case .minus where !words.isEmpty && !token.hasLeadingWhitespace: break
            default: return nil
            }
        }
        let joined = words.joined(separator: "_")
        guard words.count > 1, ExpressionParser.isIdentifier(joined), words.contains(where: { word in
            word.count >= 3 && word.allSatisfy(\.isLetter) && !variables.contains(word) && !requested.contains(word)
                && ConstantCatalog.lookup(word) == nil && UnitCatalog.lookup(word) == nil && ExpressionParser.function(named: word) == nil
        }) else { return nil }
        return joined
    }

    /// The same names with the function that `line` defines, so that a definition is drawn
    /// before the sheet around it is known.
    func including(_ line: LineSyntax) -> SheetNames {
        guard let function = SheetFunction(definedBy: line), !variables.contains(function.name),
              functions[function.name] == nil else { return self }
        var names = self
        names.functions[function.name] = function
        return names
    }
}

/// The numbers shown beside the lines of a sheet, which messages use to name a line.
public enum SheetNumbering {
    /// The rank of each line among those that are not blank, from 1; nil for a blank line.
    /// Blank lines only space out the sheet: counting them would leave gaps on screen.
    public static func numbers(of lines: some Sequence<String>) -> [Int?] {
        var count = 0
        return lines.map { line in
            guard line.contains(where: { !$0.isWhitespace }) else { return nil }
            count += 1
            return count
        }
    }
}

// MARK: - Calls to the functions of the sheet

/// Replaces the calls to the functions of a sheet by their formulas, so that the engine,
/// the solver and the units see a plain expression.
struct FunctionExpander {
    private let definitions: [String: ParsedLine]
    private let names: SheetNames
    private var bodies: [String: Result<Expression, CalculationError>] = [:]
    private var open: [String] = []
    /// What is left to write: nested calls grow exponentially.
    private var budget = 20_000

    init(lines: [ParsedLine], names: SheetNames) {
        self.names = names
        definitions = Dictionary(lines.compactMap { line in line.function.map { ($0.name, line) } },
                                 uniquingKeysWith: { first, _ in first })
    }

    var isEmpty: Bool { definitions.isEmpty }

    /// The expression with its calls replaced; unchanged when it calls none.
    mutating func expand(_ expression: Expression) throws -> Expression {
        guard calls(expression) else { return expression }
        return try rewrite(expression, values: [:], depth: 0)
    }

    /// Searched without recursion: most lines call none.
    private func calls(_ expression: Expression) -> Bool {
        var pending = [expression]
        while let next = pending.popLast() {
            switch next {
            case .function(let name, let arguments):
                if definitions[name] != nil { return true }
                pending.append(contentsOf: arguments)
            case .binary(_, let left, let right): pending.append(contentsOf: [left, right])
            case .unary(_, let argument), .factorial(let argument): pending.append(argument)
            case .number, .identifier, .unit, .compactUnits: break
            }
        }
        return false
    }

    /// The formula of a function, with the calls it makes replaced.
    private mutating func body(of name: String) throws -> Expression {
        if let known = bodies[name] { return try known.get() }
        guard let line = definitions[name], let function = line.function else { throw Self.tooComplex }
        if let start = open.firstIndex(of: name) {
            let path = (open[start...] + [name]).joined(separator: " → ")
            throw CalculationError.circular(localized(
                "La fonction \(name) s’appelle elle-même : \(path).",
                en: "The function \(name) calls itself: \(path).",
                es: "La función \(name) se llama a sí misma: \(path)."))
        }
        guard line.issue == nil, let expression = line.functionBody else {
            throw CalculationError.dependency(localized(
                "La définition de \(function.signature) (ligne \(line.number)) contient une erreur.",
                en: "The definition of \(function.signature) (line \(line.number)) contains an error.",
                es: "La definición de \(function.signature) (línea \(line.number)) contiene un error."), lines: [line.id])
        }
        open.append(name)
        defer { open.removeLast() }
        let result: Result<Expression, CalculationError>
        do {
            result = .success(calls(expression) ? try rewrite(expression, values: [:], depth: 0) : expression)
        } catch let error as CalculationError {
            result = .failure(error)
        } catch {
            result = .failure(.invalid(error.localizedDescription))
        }
        bodies[name] = result
        return try result.get()
    }

    /// The expression where each parameter of `values` is replaced by its argument.
    private mutating func rewrite(_ expression: Expression, values: [String: Expression], depth: Int) throws -> Expression {
        budget -= 1
        guard depth <= 200, budget > 0 else { throw Self.tooComplex }
        switch expression {
        case .identifier(let name):
            return values[name] ?? expression
        case .number, .unit:
            return expression
        case .compactUnits(let units):
            // 2x/m with a parameter among the symbols: names, as in the sheet.
            guard !values.isEmpty else { return expression }
            let reading = units.compactReading { values[$0] != nil || names.variables.contains($0) }
            if case .compactUnits = reading { return expression }
            return try rewrite(reading, values: values, depth: depth + 1)
        case .unary(let operation, let argument):
            return .unary(operation, try rewrite(argument, values: values, depth: depth + 1))
        case .factorial(let argument):
            return .factorial(try rewrite(argument, values: values, depth: depth + 1))
        case .binary(let operation, let left, let right):
            return .binary(operation, try rewrite(left, values: values, depth: depth + 1),
                           try rewrite(right, values: values, depth: depth + 1))
        case .function(let name, let arguments):
            var written: [Expression] = []
            for argument in arguments { written.append(try rewrite(argument, values: values, depth: depth + 1)) }
            guard let parameters = definitions[name]?.function?.parameters, parameters.count == written.count else {
                return .function(name, written)
            }
            let formula = try body(of: name)
            return try rewrite(formula, values: Dictionary(uniqueKeysWithValues: zip(parameters, written)), depth: depth + 1)
        }
    }

    private static var tooComplex: CalculationError { .invalid(localized(
        "Cette ligne appelle trop de fonctions imbriquées.",
        en: "This line nests too many function calls.",
        es: "Esta línea anida demasiadas llamadas a funciones.")) }
}
