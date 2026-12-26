import XCTest
@testable import EvalCore

/// The engine in English and Spanish: same results as in French, with every text translated.
final class LanguageTests: XCTestCase {
    override func tearDown() {
        EvalLanguage.current = .french
        super.tearDown()
    }

    private func using<T>(_ language: EvalLanguage, _ body: () throws -> T) rethrows -> T {
        let previous = EvalLanguage.current
        EvalLanguage.current = language
        defer { EvalLanguage.current = previous }
        return try body()
    }

    /// Letters and words that only a French text would hold.
    private func assertNotFrench(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let french = #"[èêàçùœ]|« | »|(?<!=) [;:!] |\b(une|des|les|est|avec|pour|sans|dans|sur|pas|ligne|valeur|unité|et)\b"#
        XCTAssertNil(text.range(of: french, options: [.regularExpression, .caseInsensitive]), text, file: file, line: line)
    }

    func testLocalizationsChooseTheLanguage() {
        EvalLanguage.use(localization: "en")
        XCTAssertEqual(EvalLanguage.current, .english)
        EvalLanguage.use(localization: "es-419", locale: Locale(identifier: "es_ES"))
        XCTAssertEqual(EvalLanguage.current, .spanish)
        EvalLanguage.use(localization: nil)
        XCTAssertEqual(EvalLanguage.current, .french)
    }

    func testDecimalSeparators() {
        XCTAssertEqual(using(.english) { QuantityFormatter.number(-6.62607e-34) }, "−6.62607 × 10⁻³⁴")
        XCTAssertEqual(using(.spanish) { QuantityFormatter.number(0.5) }, "0,5")
        EvalLanguage.use(localization: "es", locale: Locale(identifier: "es_MX"))
        XCTAssertEqual(QuantityFormatter.number(0.5), "0.5")
        XCTAssertTrue(ExampleLibrary.example(id: "free-fall")!.source.contains("d = 0.5 * g"))
        XCTAssertTrue(ConstantCatalog.lookup("p_atm")!.detail.contains("101.325 kPa"))
    }

    func testExamplesGiveTheSameResultsInEveryLanguage() {
        let french = using(.french) { ExampleLibrary.all }
        for language in [EvalLanguage.english, .spanish] {
            let sheets = using(language) { ExampleLibrary.all }
            XCTAssertEqual(sheets.map(\.id), french.map(\.id))
            XCTAssertEqual(sheets.map(\.domain), french.map(\.domain))
            for (sheet, original) in zip(sheets, french) {
                let expected = using(.french) { NotebookEngine.evaluate(original.source).lines }
                // A sheet reads the same whatever the language of the app that opens it.
                for reader in EvalLanguage.allCases {
                    let lines = using(reader) { NotebookEngine.evaluate(sheet.source).lines }
                    XCTAssertEqual(lines.map(\.status), expected.map(\.status), sheet.id)
                    XCTAssertEqual(lines.map(\.kind), expected.map(\.kind), sheet.id)
                    XCTAssertEqual(lines.map(\.quantity), expected.map(\.quantity), sheet.id)
                    XCTAssertEqual(lines.map(\.requestsValue), expected.map(\.requestsValue), sheet.id)
                }
                XCTAssertNotEqual(sheet.source, original.source, sheet.id)
                assertNotFrench(sheet.title + ". " + sheet.summary)
                sheet.source.split(separator: "\n").filter { $0.hasPrefix("#") }.forEach { assertNotFrench(String($0)) }
            }
        }
    }

    func testCatalogsAreTranslated() {
        let french = using(.french) { ConstantCatalog.all.map { ($0.id, $0.name, $0.detail) } }
        for language in [EvalLanguage.english, .spanish] {
            using(language) {
                XCTAssertEqual(Set(ConstantCatalog.texts.keys), Set(ConstantCatalog.all.map(\.id)))
                XCTAssertEqual(Set(UnitCatalog.names.keys), Set(UnitCatalog.baseAndDerived.map(\.id)))
                XCTAssertEqual(Set(UnitCatalog.prefixNames.keys), Set(UnitCatalog.prefixes.map(\.symbol)))
                for (constant, original) in zip(ConstantCatalog.all, french) {
                    XCTAssertNotEqual(constant.detail, original.2, constant.id)
                    [constant.name, constant.detail, constant.sourceName, constant.category.title, constant.nature.title]
                        .forEach { assertNotFrench($0) }
                    // The formulas and numbers of a description are those of the French one.
                    let numbers = { (text: String) in
                        text.replacingOccurrences(of: ".", with: ",").matches(of: /[0-9]+(,[0-9]+)?/).map { String($0.0) }.sorted()
                    }
                    XCTAssertEqual(numbers(constant.detail), numbers(original.2), constant.id)
                }
                for unit in UnitCatalog.all {
                    assertNotFrench(unit.name)
                    XCTAssertEqual(UnitCatalog.lookup(unit.symbol)?.id, unit.id, "\(unit.symbol) is not read back")
                }
                for domain in ExampleDomain.allCases { assertNotFrench(domain.title) }
            }
        }
        XCTAssertEqual(using(.english) { UnitCatalog.lookup("kWh")?.name }, "kilowatt-hour")
        XCTAssertEqual(using(.spanish) { UnitCatalog.lookup("mm")?.name }, "milímetro")
        XCTAssertEqual(using(.spanish) { UnitCatalog.lookup("mg")?.name }, "miligramo")
        XCTAssertEqual(using(.english) { UnitCatalog.lookup("kΩ")?.name }, "kilohm")
        XCTAssertEqual(using(.french) { UnitCatalog.lookup("mm")?.name }, "millimètre")
    }

    func testDisplaySuggestionsAreReadBack() {
        let time = Dimension(time: 1)
        XCTAssertTrue(using(.english) { UnitCatalog.displaySuggestions(compatibleWith: time) }.contains("day"))
        XCTAssertTrue(using(.spanish) { UnitCatalog.displaySuggestions(compatibleWith: time) }.contains("día"))
        XCTAssertTrue(using(.french) { UnitCatalog.displaySuggestions(compatibleWith: time) }.contains("jour"))
        for language in EvalLanguage.allCases {
            using(language) {
                for dimension in [time, .dimensionless, .dimensionless - .time] {
                    for symbol in UnitCatalog.displaySuggestions(compatibleWith: dimension) {
                        XCTAssertEqual(NotebookEngine.unitQuantity(of: symbol)?.dimension, dimension, symbol)
                    }
                }
            }
        }
    }

    /// Lines that go through the messages of the parser and the engine.
    private static let mistakes = [
        "2 +", ")", "2 $ 3", "2 ; 3 =", "a, b", "2 3", "(2", "()", "2 * * 3", "sqrt(2, 3)", "max(2, 3)", "max 2 =", "max(2,3)",
        "sqrt(2; 3)", "log(2; 3; 4)", "atan2(1; 2; 3)", "min(2)", "1,2,3", "1e999", "2^⁻", "= 3", "x = ", "a = b = c", "2 ≠ 3",
        "2 m → km → m", "2 m →", "→ km", "x = ? foo", "x = ?", "x = ? m\nx = ? m\nx == 2 m", "a = 1\na = 2\na =", "a = b\nb = a\na =",
        "m = 2 kg\nm + 3 s =", "1 / 0 =", "e^2 =", "2^(3 m) =", "0^-1 =", "2^20000 =", "sqrt(-1) =", "ln(0) =", "asin(2) =",
        "max(2 m; 3 s) =", "atan2(1 m; 2 s) =", "atan2(0; 0) =", "root(2; 1,5) =", "log(2; 1) =", "root(-2; 4) =", "(-1)! =",
        "tan(90 deg) =", "exp(1000) =", "2 m → s =", "2 m → 3 =", "2 m → foo =", "20 degC =", "3 in =", "sin =", "m2 =", "foo =",
        "x^2 = 2\nx + foo =", "sin(3 m) =", "floor(3 m) =", "exp(3 m) =", "sin(30) =", "2 m == 3 s", "2 == 3", "2 == 2",
        "x^2 + 1 = 0\nx =", "x^2 - 2x + 1 = 0\nx =", "x^3 - 1 = 0\nx =", "(x - 1)^3 = 0\nx =", "x = x\nx =", "x + 1 = x\nx =",
        "x = ? m\nx^2 == 4 m²", "x = ? m\nx == 2 s", "x = ? m\n-1 m² == x^2", "sin(x) = 0,5\nx =", "exp(x) = -1\nx =",
        "2x = 1\n3x = 2\nx =", "x^2 = 2\nx =\ny = x + 1\ny =", "y = foo + 1\ny =", "x =", "x^2 + x = 3 m\nx =", "x = ?\nx == 2\n2x == 4",
        "x = ?\ny = ?\nx == y", "12 € =", "E = 2 kWh\n(E → kWh) * 2 =", "f(x) = x²\nf'(2) ="
    ]

    func testMessagesAreTranslated() {
        for source in Self.mistakes {
            let french = using(.french) { NotebookEngine.evaluate(source).lines }
            for language in [EvalLanguage.english, .spanish] {
                let lines = using(language) { NotebookEngine.evaluate(source).lines }
                XCTAssertEqual(lines.map(\.status), french.map(\.status), source)
                for (line, original) in zip(lines, french) {
                    XCTAssertEqual(line.message == nil, original.message == nil, source)
                    if let message = line.message {
                        assertNotFrench(message)
                        XCTAssertNotEqual(message, original.message, source)
                    }
                    line.dimensionMessage.map { assertNotFrench($0) }
                }
            }
        }
    }

    func testUndeclaredNamesArePlottedInEveryLanguage() {
        for language in EvalLanguage.allCases {
            let line = using(language) { NotebookEngine.evaluate("y = 2 * x").lines[0] }
            XCTAssertEqual(using(language) { VariableSweep.freeVariable(in: line) }, "x")
        }
    }

    func testSolutionsUseTheLanguage() {
        let line = using(.english) { NotebookEngine.evaluate("3x^2 + 2x - 3 = 0\nx =").lines[1] }
        XCTAssertEqual(using(.english) { line.formattedValue }, "(−1 ± √10)/3 ≈ 0.720759; −1.38743")
        XCTAssertEqual(using(.english) { line.spokenResult }, "0.720759 or minus 1.38743")
    }

    func testEnglishSpeech() {
        using(.english) {
            XCTAssertEqual(MathSpeech.description("E = 0.5 * m * v^2 ="), "E equals 0.5 times m times v squared equals")
            XCTAssertEqual(MathSpeech.description("m = 80 kg # mass"), "m equals 80 kilograms, note: mass")
            XCTAssertEqual(MathSpeech.description("a = 9.81 m/s²"), "a equals 9.81 meters per second squared")
            XCTAssertEqual(MathSpeech.description("v → km/h ="), "v, shown in kilometers per hour, equals")
            XCTAssertEqual(MathSpeech.description("v = ? m/s"), "v equals unknown in meters per second")
            XCTAssertEqual(MathSpeech.description("sqrt(a + b) / 2"),
                           "square root of open parenthesis a plus b close parenthesis over 2")
            XCTAssertEqual(MathSpeech.description("root(x; 3)"), "cube root of x")
            XCTAssertEqual(MathSpeech.description("(a + b) / c"), "fraction, numerator: a plus b; denominator: c; end of fraction")
            XCTAssertEqual(MathSpeech.description("rho_0 - 1"), "rho sub 0 minus 1")
            XCTAssertEqual(Dimension(length: 2, mass: 1, time: -2).spokenDescription, "kilogram meter squared per second squared")
            XCTAssertEqual(QuantityFormatter.spokenString(Quantity(value: 0.5, dimension: .length)), "0.5 meters")
            XCTAssertEqual(QuantityFormatter.spokenString(Quantity(value: 3.01e11, dimension: .length)),
                           "3.01 times 10 to the power of 11 meters")
        }
    }

    func testSpanishSpeech() {
        using(.spanish) {
            XCTAssertEqual(MathSpeech.description("E = 0,5 * m * v^2 ="), "E es igual a 0,5 por m por v al cuadrado es igual a")
            XCTAssertEqual(MathSpeech.description("a = 9,81 m/s²"), "a es igual a 9,81 metros por segundo al cuadrado")
            XCTAssertEqual(MathSpeech.description("S = 3 m²"), "S es igual a 3 metros cuadrados")
            XCTAssertEqual(MathSpeech.description("V = 1 cm³"), "V es igual a 1 centímetro cúbico")
            XCTAssertEqual(MathSpeech.description("a - -b"), "a menos abre paréntesis menos b cierra paréntesis")
            XCTAssertEqual(MathSpeech.description("α + φ"), "alfa más fi")
            XCTAssertEqual(QuantityFormatter.spokenString(Quantity(value: 1000, dimension: Dimension(length: 2, mass: 1, time: -2))),
                           "1000 julios")
        }
    }

    func testTitlesAndCopies() {
        let record = SheetRecord(source: "x = 2")
        XCTAssertEqual(using(.english) { record.displayTitle }, "New Sheet")
        XCTAssertEqual(using(.spanish) { record.duplicate().displayTitle }, "Nueva hoja – copia")
        XCTAssertEqual(using(.english) { AutomaticSheetTitle.sanitized("Title: “Free fall”.") }, "Free fall")
        XCTAssertNil(using(.english) { AutomaticSheetTitle.sanitized("New sheet") })
    }
}
