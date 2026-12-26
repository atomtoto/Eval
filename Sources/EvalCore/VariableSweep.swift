import Foundation

/// One successful sample of a sweep. `index` is the position among the requested
/// samples, so a jump between two consecutive points marks a gap.
public struct SweepPoint: Sendable, Equatable {
    public let index: Int
    /// The variable, in the unit it was entered in.
    public let x: Double
    /// The result, in SI or in the unit requested with `->`.
    public let y: Double

    public init(index: Int, x: Double, y: Double) {
        self.index = index
        self.x = x
        self.y = y
    }
}

/// Evaluates a sheet again for evenly spaced values of one literal declaration
/// and collects one result line, to plot it against that variable.
public enum VariableSweep {
    public static let maximumCount = 2_000

    /// `count` samples (2 to `maximumCount`) from the lower to the upper bound of
    /// `range`. A sample whose evaluation fails, for example a square root of a
    /// negative number, is skipped. Returns nothing when the variable line is not
    /// an adjustable literal or the indexes are out of range. A cancelled task
    /// stops early with the points computed so far.
    public static func sample(source: String, variableLineIndex: Int, resultLineIndex: Int,
                              range: VariableAdjustmentRange, count: Int = 101) -> [SweepPoint] {
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        guard lines.indices.contains(variableLineIndex), lines.indices.contains(resultLineIndex),
              let variable = AdjustableVariable(source: lines[variableLineIndex]) else { return [] }
        let count = min(max(count, 2), maximumCount)
        let span = range.upperBound - range.lowerBound
        var points: [SweepPoint] = []
        for index in 0..<count {
            if Task.isCancelled { break }
            let x = index == count - 1 ? range.upperBound : range.lowerBound + span * Double(index) / Double(count - 1)
            guard let replaced = variable.source(replacingValue: x) else { continue }
            lines[variableLineIndex] = replaced
            let evaluation = NotebookEngine().evaluate(lines.joined(separator: "\n"), advises: false)
            let line = evaluation.lines[resultLineIndex]
            guard line.status == .success, let quantity = line.quantity else { continue }
            let y = line.displayUnit?.number(of: quantity.value) ?? quantity.value
            if y.isFinite { points.append(SweepPoint(index: index, x: x, y: y)) }
        }
        return points
    }

    /// The name a line fails on because nothing declares it, as in `y = 2·x`
    /// without a line for `x`: the variable such a line can be plotted against.
    /// Nil for any other line, and for a name that cannot be declared with a number.
    public static func freeVariable(in line: EvaluatedLine) -> String? {
        guard line.status == .error, line.kind == .expression || line.kind == .definition,
              let name = line.message.flatMap(Diagnostics.undeclaredName) else { return nil }
        guard !name.isEmpty, AdjustableVariable(source: "\(name) = 1") != nil else { return nil }
        return name
    }

    /// Like `sample(source:variableLineIndex:…)`, for a name that the sheet does
    /// not declare: a line `name = value` is put above the sheet for each sample.
    /// `resultLineIndex` is the line of the sheet itself.
    public static func sample(source: String, freeVariable name: String, resultLineIndex: Int,
                              range: VariableAdjustmentRange, count: Int = 101) -> [SweepPoint] {
        sample(source: "\(name) = 1\n" + source, variableLineIndex: 0,
               resultLineIndex: resultLineIndex + 1, range: range, count: count)
    }

    /// The parameter that a line defining a function of one variable, `f(x) = x² + 1`,
    /// can be plotted against.
    public static func parameter(in line: EvaluatedLine) -> String? {
        guard line.status == .success, let parameters = line.function?.parameters, parameters.count == 1 else { return nil }
        return parameters[0]
    }

    /// Samples a function of one parameter that the sheet defines.
    public static func sample(source: String, function: SheetFunction,
                              range: VariableAdjustmentRange, count: Int = 101) -> [SweepPoint] {
        guard function.parameters.count == 1 else { return [] }
        // The argument has a name of its own, since the sheet may declare x as well.
        let argument = "x_\(function.name)_plot"
        let lines = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
            + ["\(argument) = 1", "\(function.name)(\(argument))"]
        return sample(source: lines.joined(separator: "\n"), variableLineIndex: lines.count - 2,
                      resultLineIndex: lines.count - 1, range: range, count: count)
    }

    /// The unit of the values of a function: that of its first value in the range.
    public static func unit(source: String, function: SheetFunction, range: VariableAdjustmentRange) -> String {
        for index in 0...8 {
            let x = range.lowerBound + (range.upperBound - range.lowerBound) * (Double(index) + 0.37) / 9
            let lines = source + "\n\(function.name)(\(QuantityFormatter.number(x, significantDigits: QuantityFormatter.preciseDigits)))"
            if let quantity = NotebookEngine().evaluate(lines, advises: false).lines.last?.quantity {
                return QuantityFormatter.unitSymbol(for: quantity.dimension, in: nil)
            }
        }
        return ""
    }

    /// The values that the vertical axis covers: hardly more than those of the curves, which then fill the
    /// height. An axis starts at zero when a curve does, and a constant sits in the middle of its own.
    public static func verticalRange(of points: [SweepPoint]) -> ClosedRange<Double> {
        let values = points.map(\.y).filter(\.isFinite)
        guard let lowest = values.min(), let highest = values.max() else { return 0...1 }
        let span = highest - lowest, size = max(abs(lowest), abs(highest))
        guard span.isFinite else { return lowest...highest }
        // Rounding errors are no variation.
        guard span > size * 1e-9 else {
            let margin = size > 0 ? size / 2 : 1
            return lowest - margin...highest + margin
        }
        let margin = span * 0.05
        return (lowest >= 0 ? max(0, lowest - margin) : lowest - margin)...(highest <= 0 ? min(0, highest + margin) : highest + margin)
    }

    /// The runs of consecutive samples: draw each as its own line so that
    /// no segment joins two sides of a gap.
    public static func segments(_ points: [SweepPoint]) -> [[SweepPoint]] {
        var result: [[SweepPoint]] = []
        for point in points {
            if let last = result.last?.last, point.index == last.index + 1 {
                result[result.count - 1].append(point)
            } else {
                result.append([point])
            }
        }
        return result
    }
}
