import XCTest
@testable import EvalCore

/// Everyday notations that the sheet accepts: grouped numbers, temperatures, durations,
/// functions without parentheses and functions of the sheet.
final class NotationTests: XCTestCase {
    private func evaluate(_ lines: String...) -> NotebookEvaluation {
        NotebookEngine.evaluate(lines.joined(separator: "\n"))
    }

    private func value(_ lines: String..., file: StaticString = #filePath, line: UInt = #line) -> String? {
        let result = NotebookEngine.evaluate(lines.joined(separator: "\n")).lines.last
        XCTAssertEqual(result?.status, .success, result?.message ?? "", file: file, line: line)
        return result?.formattedValue
    }

    private func message(_ lines: String...) -> String? {
        let result = NotebookEngine.evaluate(lines.joined(separator: "\n")).lines.last
        return result?.status == .error ? result?.message : nil
    }

    // MARK: Numbers

    func testDigitsInGroupsOfThree() {
        for source in ["2 500", "2\u{202F}500", "2\u{00A0}500", "2’500", "2'500"] { XCTAssertEqual(value(source), "2500", source) }
        XCTAssertEqual(value("1 234 567,8 m"), "1234568 m")
        XCTAssertEqual(value("1,234,567 / 1 000 000"), "1,23457")
        XCTAssertEqual(value("1.234,5 * 2"), "2469")
        XCTAssertEqual(value("1,234.5 * 2"), "2469")
        XCTAssertEqual(value("299 792 458 m/s / c"), "1")
        // A lone separator stays decimal, in every language.
        XCTAssertEqual(value("1,500"), "1,5")
        XCTAssertEqual(value("1.500"), "1,5")
        for source in ["1 00", "10 00", "1 0000", "0 500", "1 2 3"] {
            XCTAssertTrue(message(source)?.hasPrefix("Deux nombres consécutifs") == true, source)
        }
    }

    func testConstantsOfTablesKeepTheirGroupsOfDecimals() {
        XCTAssertEqual(NotebookEngine.evaluate("1,602 176 634e-19").lines[0].quantity?.value, 1.602176634e-19)
        XCTAssertEqual(NotebookEngine.evaluate("9.109 383 7139 * 1").lines[0].quantity?.value, 9.1093837139)
    }

    func testFractionsPercentagesAndPowersOfTen() {
        XCTAssertEqual(value("½ + ¼"), "0,75")
        XCTAssertEqual(value("2½ m"), "2,5 m")
        XCTAssertEqual(value("35 %"), "0,35")
        XCTAssertEqual(value("200 * 10%"), "20")
        XCTAssertEqual(value("5,2.10^3"), "5200")
        XCTAssertEqual(value("6,63.10⁻³⁴ J.s / h"), "1,00059")
        XCTAssertEqual(value("U = 2 V", "I = 3 A", "U.I"), "6 W")
        XCTAssertEqual(value("4180 J.kg⁻¹.K⁻¹ * 1 kg * 1 K"), "4180 J")
    }

    // MARK: Units

    func testAUnitWithoutASpaceStaysWithItsNumber() {
        let values = [
            "12V/4A =": "3 Ω", "10N/2m =": "5 kg·s⁻²", "100m/9,58s → km/h": "37,5783 km/h", "0,5mol/250mL → mol/L": "2 mol/L",
            "A = 12V/4A =": "3 Ω", "V = 12V =": "12 V", "x = 2m² =": "2 m²",
            // Half a kilogram, unlike 1/(2 kg).
            "1/2kg =": "0,5 kg", "3/4L → mL": "750 mL"
        ]
        for (source, value) in values { XCTAssertEqual(NotebookEngine.evaluate(source).lines[0].formattedValue, value, source) }
        // The names of the sheet, of its unknowns and of its parameters come first.
        for (sheet, value) in ["m = 3\n12/4m =": "9", "E = 1000 J\nv = 5 m/s\nE == 1/2m*v²\nm =": "80 kg", "f(m) = 12/4m\nf(3) =": "9"] {
            XCTAssertEqual(NotebookEngine.evaluate(sheet).lines.last?.formattedValue, value, sheet)
        }
    }

    func testPiStartsNoName() {
        let values = [
            "r = 2 cm\nA = πr² =": "0,00125664 m²", "r = 2 cm\nC = 2πr =": "0,125664 m", "f = 50 Hz\n2πf =": "314,159 s⁻¹",
            "4πε0 =": "1,11265 × 10⁻¹⁰ kg⁻¹·m⁻³·s⁴·A²", "x = 3\ncos πx =": "−1", "f(R) = πR²\nf(2) =": "12,5664",
            "πr = 3 m\n2πr =": "6 m", "π1 = 3\nπ1 + 1 =": "4"
        ]
        for (sheet, value) in values { XCTAssertEqual(NotebookEngine.evaluate(sheet).lines.last?.formattedValue, value, sheet) }
    }

    func testSeveralUnitsOfOneQuantityAddUp() {
        XCTAssertEqual(value("1 h 30 min → h"), "1,5 h")
        XCTAssertEqual(value("5 m 20 cm"), "5,2 m")
        XCTAssertEqual(value("1h30 → min"), "90 min")
        XCTAssertEqual(value("1 h 30 → min"), "90 min")
        XCTAssertEqual(value("2 min 05 s"), "125 s")
        XCTAssertEqual(value("-1 h 30 min → h"), "−1,5 h")
        XCTAssertEqual(value("v = 90 km/h", "t = 1 h 30 min", "v * t → km"), "135 km")
        // The units must follow one another in size; anything else is a product.
        XCTAssertEqual(value("20 cm 5 m"), "1 m²")
        XCTAssertEqual(value("2 m 3 s"), "6 m·s")
        XCTAssertEqual(value("5 m 20 cm²"), "0,01 m³")
    }

    func testAValueKeepsTheUnitOfItsDeclaration() {
        XCTAssertEqual(value("v = 90 km/h", "v ="), "90 km/h")
        XCTAssertEqual(value("v = 90 km/h", "w = v", "w ="), "25 m·s⁻¹")
        XCTAssertEqual(value("v = 90 km/h", "v → m/s"), "25 m/s")
        XCTAssertEqual(value("v = 90 km/h → m/s", "v ="), "25 m/s")
        XCTAssertEqual(value("v = 90 km/h", "2 * v ="), "50 m·s⁻¹")
        let line = evaluate("v = 90 km/h", "v =").lines[1]
        XCTAssertTrue(line.inheritsDisplayUnit)
        XCTAssertEqual(line.explicitSIUnit, "m/s")
        XCTAssertNil(evaluate("v = 25 m/s", "v =").lines[1].explicitSIUnit)
    }

    // MARK: Temperatures

    func testTemperaturesAreReadOnTheirScale() {
        XCTAssertEqual(value("T = 20 °C ="), "293,15 K")
        XCTAssertEqual(value("T = 20 °C", "T ="), "20 °C")
        XCTAssertEqual(value("20 degC → K"), "293,15 K")
        XCTAssertEqual(value("68 °F → °C"), "20 °C")
        XCTAssertEqual(value("0 K → °C"), "−273,15 °C")
        XCTAssertEqual(value("T = 300 K", "T → °C"), "26,85 °C")
        XCTAssertEqual(value("20℃ → K"), "293,15 K")
        XCTAssertEqual(value("n = 1 mol", "V = 24 L", "T = 20 °C", "n * R * T / V → bar"), "1,01558 bar")
    }

    func testTheDegreeSignMayStandApart() {
        for source in ["20° C", "20 ° C", "20 º C", "20 deg C", "20 degrés Celsius", "20 °C"] {
            XCTAssertEqual(value("T = \(source)"), "293,15 K", source)
            XCTAssertEqual(value("T = \(source)", "T ="), "20 °C", source)
        }
        XCTAssertEqual(value("T = 293,15 K", "T → ° F"), "68 °F")
        XCTAssertEqual(value("T = 20 ℃", "T → ℉"), "68 °F")
        XCTAssertEqual(value("ΔT = 5 ° C"), "5 K")
        for source in ["300 °K", "300° K", "300 ° K"] { XCTAssertEqual(value("T = \(source)"), "300 K", source) }
        // In a sheet of chemistry, C is a concentration.
        XCTAssertEqual(value("C = 0,1 mol/L", "T = 25° C"), "298,15 K")
        XCTAssertEqual(value("F = 10 N", "F * cos(60°) ="), "5 N")
        XCTAssertEqual(evaluate("T = 20 °c").lines[0].advice?.corrections.map(\.source), ["T = 20 °C"])
    }

    func testTemperatureDifferences() {
        XCTAssertEqual(value("80 °C - 20 °C"), "60 K")
        XCTAssertEqual(value("ΔT = 20 °C ="), "20 K")
        XCTAssertEqual(value("ΔT = 20 °C", "ΔT ="), "20 °C")
        XCTAssertEqual(value("T1 = 20 °C", "T2 = 80 °C", "T2 - T1 → °C"), "60 °C")
        XCTAssertEqual(value("m = 2 kg", "c_eau = 4180 J/(kg·K)", "m * c_eau * (80 °C - 20 °C) → kJ"), "501,6 kJ")
        // Nothing tells whether 20 °C is a temperature or a difference here.
        XCTAssertEqual(message("2 kg * 4180 J/(kg*K) * 20 °C"),
                       "20 °C peut être un écart ou une température. Écrivez 20 K pour un écart, 293,15 K pour une température.")
        XCTAssertTrue(message("T = -300 °C")?.contains("zéro absolu") == true)
    }

    // MARK: Functions

    func testFunctionsWithoutParentheses() {
        XCTAssertEqual(value("sin 30°"), "0,5")
        XCTAssertEqual(value("ln 2"), "0,693147")
        XCTAssertEqual(value("θ = 60°", "2 cos θ + 1"), "2")
        XCTAssertEqual(value("θ = 30°", "sin²θ + cos²(θ)"), "1")
        for square in ["sin²(30°)", "sin² 30°", "sin²30°", "sin^2 30°", "sin^(2)30°", "sin^(2)(30°)"] {
            XCTAssertEqual(value(square), "0,25", square)
        }
        XCTAssertEqual(value("θ = 30°", "4 sin^(2)θ"), "1")
        XCTAssertTrue(message("sin^(-1)0,5")?.contains("asin(x)") == true)
        XCTAssertEqual(value("√ 16"), "4")
        XCTAssertTrue(message("x = 2", "sin x/2")?.contains("deux façons") == true)
        XCTAssertTrue(message("sin⁻¹(0,5)")?.contains("asin(x)") == true)
        // A variable named as a function stays a variable.
        XCTAssertEqual(value("exp = 3", "exp * 2"), "6")
        XCTAssertEqual(value("log = 3 m", "log 2"), "6 m")
    }

    func testAbsoluteValue() {
        XCTAssertEqual(value("|−3 m|"), "3 m")
        XCTAssertEqual(value("x = −2", "|x|² + |x - 1|"), "7")
        XCTAssertEqual(value("||−3| − 5|"), "2")
        XCTAssertEqual(value("|x - 2| == 3", "x ="), "−1 ; 5")
        XCTAssertTrue(message("|2 + 3")?.contains("valeur absolue") == true)
    }

    func testFunctionsOfTheSheet() {
        XCTAssertEqual(value("f(x) = x² + 1", "f(3)"), "10")
        XCTAssertEqual(value("g(2)", "f(x) = x² + 1", "g(x) = 2 * f(x)", "g(2)"), "10")
        XCTAssertEqual(value("z(t) = z0 - 0,5 * g * t²", "z0 = 10 m", "z(1 s)"), "5,09668 m")
        XCTAssertEqual(value("aire(a; b) = a * b", "aire(2 m; 3 m)"), "6 m²")
        // A parameter hides the variable of the same name.
        XCTAssertEqual(value("x = 100", "f(x) = 2x", "f(3) + x"), "106")
        XCTAssertEqual(evaluate("f(x) = x² + 1").lines[0].kind, .definition)
        XCTAssertEqual(evaluate("f(x) = x² + 1").lines[0].function?.signature, "f(x)")
        XCTAssertEqual(message("f(x) = x²", "f(1; 2)"), "f attend un seul argument.")
        XCTAssertTrue(message("f(x) = f(x) + 1", "f(2)")?.contains("s’appelle elle-même") == true)
        XCTAssertEqual(value("f(x) = x² - 4", "f(y) == 0", "y ="), "−2 ; 2")
        // An equality of two calls still compares.
        XCTAssertEqual(evaluate("sin(0) = 0").lines[0].message, "Égalité vérifiée.")
    }

    func testAFunctionWithoutItsArgumentIsExplained() {
        for line in ["f =", "f", "2f + 1 =", "h(y) = f + y"] {
            XCTAssertEqual(message("f(x) = x² + 1", line),
                           "f est une fonction, définie ligne 1. Donnez son argument entre parenthèses, par exemple f(2).", line)
        }
        XCTAssertEqual(evaluate("f(x) = x² + 1", "f =").lines[1].citedLines, [0])
        // g is not the gravity in a sheet that defines a function g.
        XCTAssertTrue(message("g(a; b) = a * b", "g =")?.contains("ses arguments entre parenthèses, par exemple g(2; 3)") == true)
        XCTAssertEqual(value("f(x) = x²", "g ="), "9,80665 m·s⁻²")
    }

    func testNewNotationsAreReadAloud() {
        let names = evaluate("f(x) = x² + 1").names
        XCTAssertEqual(MathSpeech.description("f(3)", names: names), "f de 3")
        XCTAssertEqual(MathSpeech.description("f(3)"), "f fois 3")
        XCTAssertEqual(MathSpeech.description("1 h 30 min"), "1 heure 30 minutes")
        XCTAssertEqual(MathSpeech.description("sin 30°"), "sinus de 30 degrés")
        XCTAssertEqual(MathSpeech.description("|x|"), "valeur absolue de x")
        XCTAssertEqual(MathSpeech.description("2 500 m"), "2500 mètres")
    }

    // MARK: Equations

    func testARequestedNameThatIsAlsoAUnitIsAnUnknown() {
        XCTAssertEqual(value("P = 100000 Pa", "V = 24 L", "n = 1 mol", "P * V = n * R * T", "T ="), "288,654 K")
        XCTAssertEqual(value("U == R * I", "U = 12 V", "R = 6 Ω", "I ="), "2 A")
        XCTAssertEqual(value("5 N = F", "F ="), "5 N")
        // Nobody asks for it: T stays the tesla.
        XCTAssertEqual(value("B = 2 T", "B ="), "2 T")
        XCTAssertEqual(value("T"), "1 T")
    }

    // MARK: Names

    func testAGreekLetterAndItsNameAreOneName() {
        XCTAssertEqual(value("θ = 30°", "sin(theta)"), "0,5")
        XCTAssertEqual(value("lambda_1 = 500 nm", "λ_1 ="), "500 nm")
        XCTAssertEqual(value("μ₀ = 2", "mu_0 * 3"), "6")
        XCTAssertEqual(value("µ = 0,3", "10 N * mu"), "3 N")
        XCTAssertEqual(value("∆T = 5 K", "ΔT ="), "5 K")
        XCTAssertEqual(value("φ(x) = x²", "phi(3)"), "9")
        XCTAssertEqual(value("5 V = θ", "theta ="), "5 V")
        // The sheet comes before the constants, whichever spelling it uses.
        XCTAssertEqual(value("α = 30°", "sin(alpha)"), "0,5")
        XCTAssertEqual(value("sigma = 3", "2 σ"), "6")
        // A unit stays a unit.
        XCTAssertEqual(value("Omega = 3 rad/s", "R = 5 Ω", "R ="), "5 Ω")
        XCTAssertTrue(message("θ = 30°", "sin(phi)")?.contains("« phi »") == true)
        // The parameter of a function comes before a name of the sheet.
        XCTAssertEqual(value("theta = 30°", "f(θ) = sin(θ)", "f(90°)"), "1")
        XCTAssertEqual(value("f(theta) = 2 θ", "f(4)"), "8")
        // Declared in both spellings, the name is declared twice.
        for line in evaluate("α = 1", "alpha = 2", "2 * alpha =").lines {
            XCTAssertTrue(line.message?.contains("« α » est déclaré plusieurs fois (lignes 1, 2)") == true, line.message ?? "")
        }
    }

    func testANameMayEndWithAPrime() {
        XCTAssertEqual(value("f' = 10 cm", "OA = -30 cm", "OA' = 1/(1/f' + 1/OA)", "OA'/OA"), "−0,5")
        // Every keyboard has its own prime.
        XCTAssertEqual(value("x' = 2", "x’ + x′"), "4")
        XCTAssertEqual(value("x = 1", "x' = 2", "x'' = 3", "x + 10 x' + 100 x''"), "321")
        XCTAssertEqual(value("f(x) = x²", "f'(x) = 2x", "f'(3)"), "6")
        XCTAssertEqual(value("l'énergie = 5 J", "l’énergie * 2"), "10 J")
        XCTAssertNotNil(message("' = 2"))
    }

    /// What a web page, a document or a formula of a chat leaves in a text.
    func testCharactersThatNobodySeesAreIgnored() {
        for hidden in ["\u{200B}", "\u{FEFF}", "\u{200E}", "\u{2060}", "\u{AD}", "\u{FE0F}", "\u{200D}"] {
            let source = "\(hidden)v\(hidden) = 5\(hidden) m/\(hidden)s\(hidden)"
            let sheet = evaluate(source, "2 * v \(hidden)=", "\(hidden)", "\(hidden)# note")
            XCTAssertEqual(sheet.lines.map(\.formattedValue), ["5 m·s⁻¹", "10 m·s⁻¹", nil, nil], hidden.debugDescription)
            XCTAssertEqual(sheet.lines.map(\.kind), [.definition, .expression, .empty, .comment], hidden.debugDescription)
            // The line stays as it was pasted, for the app that shows it.
            XCTAssertEqual(sheet.lines[0].source, source)
            XCTAssertEqual(MathNotation.formula(source), MathNotation.formula("v = 5 m/s"))
            XCTAssertEqual(MathSpeech.description(source), MathSpeech.description("v = 5 m/s"))
            XCTAssertEqual(AdjustableVariable(source: source)?.source(replacingValue: 6), "v = 6 m/s")
            XCTAssertEqual(MathEditorState(source: source).source, "v = 5 m/s")
        }
        XCTAssertEqual(value("sin\u{2061}(30°) + 2\u{2062}cos\u{2061}60°"), "1,5")
        // A note keeps the parts of its emojis.
        XCTAssertEqual(LineSyntax("x\u{200B} = 5 # 👩\u{200D}🔬").source, "x = 5 # 👩\u{200D}🔬")
        // A name without mark, after a hidden space.
        XCTAssertEqual(evaluate("\u{200B}Mouvement").lines[0].advice?.corrections.map(\.source), ["# Mouvement"])
    }

    func testSignsThatLookLikeAnother() {
        for minus in ["-", "−", "–", "\u{2010}", "\u{2011}", "\u{2012}"] { XCTAssertEqual(value("8 \(minus) 2"), "6", minus) }
        for times in ["*", "×", "·", "⋅", "•", "∗", "∙", "‧", "✕"] { XCTAssertEqual(value("8 \(times) 2"), "16", times) }
        for slash in ["/", "÷", "∕", "⁄"] { XCTAssertEqual(value("8 \(slash) 2"), "4", slash) }
        XCTAssertEqual(value("10^\u{2011}3 m"), "0,001 m")
    }

    func testAConstantTakesANameThatTheSheetLeavesFree() throws {
        func name(_ id: String, _ source: String) throws -> String {
            SheetNames(source: source).name(of: try XCTUnwrap(ConstantCatalog.lookup(id)))
        }
        XCTAssertEqual(try name("c", "m = 80 kg"), "c")
        XCTAssertEqual(try name("c", "c = 0,1 mol/L"), "c0")
        XCTAssertEqual(try name("c", "c0 = 1 mol/L\nc(x) = x + 1"), "c_0")
        XCTAssertEqual(try name("h", "h = 3 m"), "h_const")
        XCTAssertEqual(try name("alpha", "α = 30°"), "alpha_const")
        let symbols = try ["c", "ε0"].map { id in
            SheetNames(source: "c = 0,1 mol/L").symbol(of: try XCTUnwrap(ConstantCatalog.lookup(id)))
        }
        XCTAssertEqual(symbols, ["c0", "ε₀"])
        // Every single letter has another name.
        for constant in ConstantCatalog.all where constant.id.count == 1 || ["alpha", "tau"].contains(constant.id) {
            let source = "\(constant.id) = 5"
            let other = try name(constant.id, source)
            XCTAssertNotEqual(other, constant.id)
            let quantity = NotebookEngine.evaluate("\(source)\n\(other) =").lines[1].quantity
            XCTAssertEqual(quantity?.value, constant.quantity.value, constant.id)
        }
    }

    func testTheNumbersOfAMessageAreThoseOfTheLinesShown() {
        let lines = evaluate("# Titre", "", "a = 2", "", "a = 3").lines
        XCTAssertEqual(lines.map(\.number), [1, nil, 2, nil, 3])
        XCTAssertTrue(lines[2].message?.contains("(lignes 2, 3)") == true, lines[2].message ?? "")
        XCTAssertEqual(lines[2].citedLines, [4])
    }
}
