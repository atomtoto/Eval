import Foundation
#if canImport(os)
import os
#else
import Synchronization
#endif

/// The language of everything the engine writes or says: messages, catalogs,
/// examples and spoken formulas. What a sheet accepts does not depend on it,
/// so a sheet gives the same results in every language.
public enum EvalLanguage: String, CaseIterable, Sendable {
    case french = "fr", english = "en", spanish = "es"

    /// French until the app chooses, before it shows anything. Safe from any thread.
    public static var current: EvalLanguage {
        get { storage.withLock { $0.language } }
        set { storage.withLock { $0 = State(language: newValue) } }
    }

    /// The decimal separator written in numbers: a point in English, a comma in French.
    /// In Spanish it follows the region: a comma in Spain, a point in Mexico.
    public static var decimalSeparator: String {
        storage.withLock { $0.decimalSeparator }
    }

    /// Follows the localization the system chose for the app, such as `en` or `es-MX`.
    public static func use(localization: String?, locale: Locale = .current) {
        let language = localization.flatMap { EvalLanguage(rawValue: String($0.prefix(2))) } ?? .french
        storage.withLock {
            $0 = State(language: language)
            if language == .spanish, locale.decimalSeparator == "." { $0.decimalSeparator = "." }
        }
    }

    /// What separates the values of a list. French puts a space before the semicolon.
    static var listSeparator: String { current == .french ? " ; " : "; " }

    /// A text written with decimal commas, with the decimal separator in use: `0,5` or `0.5`.
    public static func withRegionalDecimals(_ text: String) -> String {
        guard decimalSeparator == "." else { return text }
        return text.replacingOccurrences(of: "(?<=[0-9]),(?=[0-9])", with: ".", options: .regularExpression)
    }

    private struct State: Sendable {
        var language: EvalLanguage
        var decimalSeparator: String

        init(language: EvalLanguage) {
            self.language = language
            decimalSeparator = language == .english ? "." : ","
        }
    }

    #if canImport(os)
    private static let storage = OSAllocatedUnfairLock(initialState: State(language: .french))
    #else
    private static let storage = Mutex(State(language: .french))
    #endif
}

/// The text of the current language. Every translation sits beside the French
/// text, so that none can be forgotten; only the one needed is built.
func localized(_ french: @autoclosure () -> String, en: @autoclosure () -> String,
               es: @autoclosure () -> String) -> String {
    switch EvalLanguage.current {
    case .french: french()
    case .english: en()
    case .spanish: es()
    }
}
