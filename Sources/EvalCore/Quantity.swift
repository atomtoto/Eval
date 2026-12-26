import Foundation
#if canImport(os)
import os
#else
import Synchronization
#endif

/// A numerical value stored in coherent SI units together with its dimension.
public struct Quantity: Hashable, Sendable {
    public let value: Double
    public let dimension: Dimension

    public init(value: Double, dimension: Dimension = .dimensionless) {
        self.value = value
        self.dimension = dimension
    }
}

/// A unit chosen to display a result, as in `E -> kWh`: the symbol as typed
/// (with `·` for `*`) and the size of one such unit in SI.
public struct DisplayUnit: Hashable, Sendable {
    public let symbol: String
    public let scale: Double
    /// The zero of the unit in SI: 273.15 for a temperature in °C, 0 for every other unit.
    public let offset: Double

    public init(symbol: String, scale: Double, offset: Double = 0) {
        self.symbol = symbol
        self.scale = scale
        self.offset = offset
    }

    /// The number written before the symbol for a value in SI.
    public func number(of value: Double) -> Double { (value - offset) / scale }

    /// The value in SI of a number written before the symbol.
    public func value(of number: Double) -> Double { number * scale + offset }
}

public enum QuantityFormatter: Sendable {
    public static func string(_ quantity: Quantity, significantDigits: Int = significantDigits) -> String {
        let value = number(quantity.value, significantDigits: significantDigits)
        guard !quantity.dimension.isDimensionless else { return value }
        let unit = UnitCatalog.preferredSymbol(for: quantity.dimension) ?? quantity.dimension.formatted
        return value + " " + unit
    }

    /// The value expressed in `unit`, followed by its symbol (attached for `°`).
    /// Without a unit, the result is in SI as with `string(_:)`.
    public static func string(_ quantity: Quantity, in unit: DisplayUnit?,
                              significantDigits: Int = significantDigits) -> String {
        guard let unit else { return string(quantity, significantDigits: significantDigits) }
        return number(unit.number(of: quantity.value), significantDigits: significantDigits) + (unit.symbol == "°" ? "" : " ") + unit.symbol
    }

    /// The unit written after a value: the requested one, else the SI unit of the
    /// dimension. Empty for a dimensionless quantity, for axis labels.
    public static func unitSymbol(for dimension: Dimension, in unit: DisplayUnit? = nil) -> String {
        if let unit { return unit.symbol }
        return dimension.isDimensionless ? "" : UnitCatalog.preferredSymbol(for: dimension) ?? dimension.formatted
    }

    /// The significant digits shown for results, 6 by default and clamped to 3...12.
    /// Calculations keep the full `Double`. Safe to read and write from any thread.
    public static var significantDigits: Int {
        get { digitsStorage.withLock { $0 } }
        set { digitsStorage.withLock { $0 = min(maximumDigits, max(minimumDigits, newValue)) } }
    }
    public static let defaultDigits = 6
    public static let minimumDigits = 3
    public static let maximumDigits = 12
    #if canImport(os)
    private static let digitsStorage = OSAllocatedUnfairLock(initialState: defaultDigits)
    #else
    private static let digitsStorage = Mutex(defaultDigits)
    #endif
    /// For text that must tell close values apart, such as an entered number or an exponent.
    public static let preciseDigits = 10

    /// Six significant digits, the decimal separator of the language, readable scientific notation,
    /// and the true minus sign `−` (U+2212), which the parser reads back.
    /// Whole numbers below 10⁹ keep every integer digit, so `c` reads 299792458.
    public static func number(_ value: Double, significantDigits: Int = significantDigits) -> String {
        let text = plainNumber(value, digits: significantDigits)
        return text.hasPrefix("-") ? "−" + text.dropFirst() : text
    }

    private static func plainNumber(_ value: Double, digits: Int) -> String {
        if value.isNaN { return localized("indéfini", en: "undefined", es: "indefinido") }
        if value == .infinity { return "∞" }
        if value == -.infinity { return "−∞" }
        if value == 0 { return "0" }

        // No locale: the C formatting keeps the decimal point and is much faster.
        let separator = EvalLanguage.decimalSeparator
        let formatted = String(format: "%.*e", digits - 1, value).lowercased()
        let components = formatted.split(separator: "e")
        if components.count == 2, let exponent = Int(components[1]) {
            if exponent >= 9 || exponent < -4 {
                let mantissa = trimFraction(String(components[0])).replacingOccurrences(of: ".", with: separator)
                return mantissa + " × 10" + Dimension.superscript(String(exponent))
            }
            let decimalPlaces = max(0, digits - 1 - exponent)
            return trimFraction(String(format: "%.*f", decimalPlaces, value))
                .replacingOccurrences(of: ".", with: separator)
        }
        return formatted.replacingOccurrences(of: ".", with: separator)
    }

    private static func trimFraction(_ number: String) -> String {
        guard number.contains(".") else { return number }
        var trimmed = number
        while trimmed.last == "0" { trimmed.removeLast() }
        if trimmed.last == "." { trimmed.removeLast() }
        return trimmed
    }
}

extension EvaluatedLine {
    /// The value as the sheet shows it: in the unit requested with `→` when
    /// there is one, else in SI. Nil for a line without a value. An unknown with
    /// several solutions shows them all: « (−1 ± √10)/3 ≈ 0,720759 ; −1,38743 ».
    public var formattedValue: String? {
        if let solutions { return solutions.formatted(in: displayUnit) }
        return quantity.map { QuantityFormatter.string($0, in: displayUnit) }
    }

    /// The unit to write after `→` to see the value in SI, when the line would otherwise
    /// take the unit of a declaration: m/s for `v =` after `v = 90 km/h`. Nil for any other
    /// line, which shows SI without an arrow.
    public var explicitSIUnit: String? {
        guard inheritsDisplayUnit, let displayUnit, displayUnit.scale != 1 || displayUnit.offset != 0,
              let dimension = quantity?.dimension else { return nil }
        return UnitCatalog.displaySuggestions(compatibleWith: dimension).first { symbol in
            NotebookEngine.unitQuantity(of: symbol)?.value == 1
        } ?? QuantityFormatter.unitSymbol(for: dimension)
    }
}
