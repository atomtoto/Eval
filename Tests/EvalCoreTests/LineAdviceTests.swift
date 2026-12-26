import XCTest
@testable import EvalCore

/// What a line says when its reading may not be what was meant, and the corrections it offers.
final class LineAdviceTests: XCTestCase {
    override func tearDown() {
        EvalLanguage.use(localization: "fr")
        super.tearDown()
    }

    private func line(_ lines: [String], _ index: Int? = nil) -> EvaluatedLine {
        let evaluated = NotebookEngine.evaluate(lines.joined(separator: "\n")).lines
        return evaluated[index ?? evaluated.count - 1]
    }

    /// Checks the first correction of the last line, and the value that the sheet gives once it is applied.
    private func assertCorrection(_ lines: String..., writes text: String, gives value: String?,
                                  says advice: String? = nil, file: StaticString = #filePath, at sourceLine: UInt = #line) {
        let result = line(lines)
        guard let correction = result.advice?.corrections.first else {
            return XCTFail("Aucune correction : \(result.advice?.text ?? result.message ?? "–")", file: file, line: sourceLine)
        }
        XCTAssertEqual(correction.text, text, file: file, line: sourceLine)
        if let advice { XCTAssertEqual(result.advice?.text, advice, file: file, line: sourceLine) }
        let corrected = line(lines.dropLast() + [correction.source])
        XCTAssertEqual(corrected.formattedValue, value, corrected.message ?? "", file: file, line: sourceLine)
        XCTAssertNil(corrected.advice?.corrections.first, file: file, line: sourceLine)
    }

    private func assertSilent(_ lines: String..., file: StaticString = #filePath, at sourceLine: UInt = #line) {
        for result in NotebookEngine.evaluate(lines.joined(separator: "\n")).lines {
            XCTAssertNil(result.advice, "\(result.source) : \(result.advice?.text ?? "correction")", file: file, line: sourceLine)
        }
    }

    // MARK: Symbols

    func testAVariableReadAsAUnitIsSignalled() {
        assertCorrection("m = 80 kg", "v = 5 m/s", "E = 0,5 m v² =", writes: "0,5 * m * v²", gives: "1000 J",
                         says: "m est lu comme l’unité mètre, alors que m est déclaré ligne 1.")
        assertCorrection("m = 80 kg", "h = 10 m", "2 m g h =", writes: "2 * m * g * h", gives: "15690,6 J")
        assertCorrection("m = 80 kg", "v = 5 m/s", "0,5 m * v² =", writes: "0,5 * m", gives: "1000 J")
        assertCorrection("A = 3 cm", "ω = 2 rad/s", "t = 0 s", "2 A cos(ω*t) =", writes: "2 * A * cos(ω*t)", gives: "0,06 m")
        let cited = line(["m = 80 kg", "v = 5 m/s", "E = 0,5 m v² ="])
        XCTAssertEqual(cited.citedLines, [0])
        XCTAssertEqual(cited.formattedValue, "12,5 m³·s⁻²")
    }

    func testUnitsBesideVariablesOfTheSameNameStaySilent() {
        assertSilent("m = 2 kg", "d = 5 m", "v = 10 m/s", "t = 3 s", "x = v * t + 3 m =", "F = 5 N", "W = 3 m * F =")
        assertSilent("N = 200", "L = 0,5 m", "I = 2 A", "B = mu_0 * N * I / L =", "F = 5 N * 2 =")
        assertSilent("A = 2 m * 3 m =", "V = A * 4 m =")
        assertSilent("m = 80 kg", "2 m =", "5 m → cm")
        // Units written with spaces: nothing else gives s a meaning.
        assertSilent("m = 80 kg", "a = 9,81 m s⁻² =")
        assertSilent("N = 500", "C = 3 N m =")
    }

    func testAnAttachedUnitReadAsVariablesIsSignalled() {
        assertCorrection("m = 80 kg", "s = 2 s", "v = 5m/s =", writes: "5 m/s", gives: "5 m·s⁻¹")
        assertCorrection("m = 500g =", writes: "500 g", gives: "0,5 kg",
                         says: "g est lu comme une constante (pesanteur standard). Pour l’unité gramme, laissez un espace.")
        assertCorrection("t = 2h =", writes: "2 h", gives: "7200 s")
        assertSilent("a = 3g =", "m=80kg", "v=5m/s", "m*v =")
    }

    func testASymbolThatNothingDeclaresIsNamedOnce() {
        let sheet = ["m = 2 kg", "ΔT = 10 K", "Q = m * c * ΔT =", "P = m * c * ΔT / 1 s ="]
        XCTAssertEqual(line(sheet, 2).advice?.text,
                       "c est lu comme une constante (vitesse de la lumière), car la feuille ne déclare pas c.")
        XCTAssertNil(line(sheet, 3).advice)
        XCTAssertEqual(line(["P = 100 Pa", "V = 24 L", "n = 1 mol", "P * V == n * R * T"]).advice?.text,
                       "T est lu comme l’unité tesla, car la feuille ne déclare pas T. Pour calculer T, ajoutez une ligne T =.")
        assertSilent("m = 2 kg", "E = m * c² =", "λ = 500 nm", "h * c / λ → eV", "T = 300 K", "k * T =", "M = sigma * T⁴ =")
    }

    func testARequestedConstantOfferedAsAnUnknown() {
        assertCorrection("2c = 6", "c =", writes: "c = ?", gives: "3",
                         says: "c est lu comme une constante (vitesse de la lumière), et non comme l’inconnue de la ligne 1.")
        assertSilent("c =", "E = 2 kg * c² =")
    }

    func testTheExponentialIsNotTheElementaryCharge() {
        assertCorrection("e^2 =", writes: "exp(2)", gives: "7,38906")
        assertCorrection("t = 1 s", "tau = 2 s", "e^(-t/tau) =", writes: "exp(-t/tau)", gives: "0,606531")
        assertSilent("r = 0,1 nm", "e²/(4*pi*epsilon_0*r) =")
    }

    // MARK: Numbers and angles

    func testSchoolPowersOfTen() {
        assertCorrection("5.10^3 =", writes: "5*10^3", gives: "5000", says: "Ici, 5.10 est le nombre décimal 5,10.")
        assertCorrection("F = 5.10³ N =", writes: "5*10³", gives: "5000 N")
        assertCorrection("5x10^3 =", writes: "5*10^3", gives: "5000")
        assertCorrection("5 x 10^-3 m =", writes: "5*10^-3 m", gives: "0,005 m")
        assertSilent("5,2.10^3 =", "5.1^2 =")
    }

    func testPercentagesAreNotSharesOfTheRest() {
        assertCorrection("200 + 10 % =", writes: "200 * (1 + 10 %)", gives: "220",
                         says: "10 % vaut 0,1 : ce n’est pas une part de 200.")
        assertCorrection("80 kg + 10 % =", writes: "80 kg * (1 + 10 %)", gives: "88 kg")
        assertCorrection("prix = 200", "remise = 20 %", "prix - remise =", writes: "prix * (1 - remise)", gives: "160")
        assertCorrection("a = 100", "a + 20 - 10 % =", writes: "(a + 20) * (1 - 10 %)", gives: "108")
        assertSilent("100 % - 5 % =", "x = 0,5 + 5 % =", "200 * 10 % =", "200 * (1 + 10 %) =")
    }

    func testDegreesInATrigonometricFunction() {
        assertCorrection("sin(30) =", writes: "sin(30°)", gives: "0,5",
                         says: "L’angle 30 est lu en radians, pas en degrés.")
        assertCorrection("theta = 30", "sin(theta) =", writes: "sin(theta°)", gives: "0,5")
        assertCorrection("a = 30", "cos(2*a) =", writes: "cos((2*a)°)", gives: "0,5")
        XCTAssertEqual(line(["sin(30)"]).quantity?.value ?? 0, -0.9880316240928618, accuracy: 1e-15)
        assertSilent("sin(0,5) =", "sin(30 deg) =", "sin(pi/6) =", "sin(31) =", "sin(10) =", "sin(375) =", "cos(2 rad) =",
                     "sqrt(30) =", "f = 50 Hz", "omega = 2*pi*f", "sin(omega * 5 ms) =")
    }

    func testANumberAfterAUnit() {
        assertCorrection("1 m 80 =", writes: "1,80 m", gives: "1,8 m", says: "1 m 80 est lu comme un produit : 1 m × 80.")
        assertCorrection("1m80 =", writes: "1,80 m", gives: "1,8 m")
        assertSilent("1 h 30 =", "5 m 20 cm =")
    }

    func testGroupsOfThousandsInEnglish() {
        EvalLanguage.use(localization: "en")
        assertCorrection("m = 1,500 kg =", writes: "1500 kg", gives: "1500 kg",
                         says: "1,500 is read as 1.5, because Eval also accepts a comma as a decimal separator.")
        assertSilent("m = 1.500 kg =", "x = 1,5 =", "0,500 =", "1,234,567 =")
        EvalLanguage.use(localization: "fr")
        assertSilent("m = 1,500 kg =", "1.500 =")
    }

    // MARK: Mistakes

    func testASecondDeclarationBecomesAnEquation() {
        let sheet = ["E = 1000 J", "m = 80 kg", "E = 0,5*m*v² =", "v ="]
        XCTAssertNil(line(sheet, 0).advice)
        let correction = line(sheet, 2).advice?.corrections.first
        XCTAssertEqual(correction?.source.trimmingCharacters(in: .whitespaces), "E == 0,5*m*v²")
        XCTAssertEqual(line([sheet[0], sheet[1], correction?.source ?? "", "v ="]).formattedValue, "−5 m·s⁻¹ ; 5 m·s⁻¹")
    }

    func testANameWrittenWithSpaces() {
        assertCorrection("vitesse moyenne = 12 m/s =", writes: "vitesse_moyenne = 12 m/s", gives: "12 m·s⁻¹")
        XCTAssertEqual(line(["vitesse moyenne = 12 m/s"]).message, "Un nom s’écrit sans espace ni tiret, par exemple vitesse_moyenne.")
        assertCorrection("vitesse_moyenne = 12 m/s", "t = 2 s", "vitesse moyenne * t =", writes: "vitesse_moyenne * t", gives: "24 m")
        // A product of symbols is an equation.
        XCTAssertEqual(line(["m a = 6 N", "m = 2 kg", "a ="]).formattedValue, "3 m·s⁻²")
    }

    func testMisspelledNamesAndUnits() {
        assertCorrection("vitesse = 12 m/s", "Vitesse * 2 =", writes: "vitesse * 2", gives: "24 m·s⁻¹")
        assertCorrection("vitesse = 12 m/s", "vitese * 2 =", writes: "vitesse * 2", gives: "24 m·s⁻¹")
        assertCorrection("énergie = 12 J", "energie * 2 =", writes: "énergie * 2", gives: "24 J")
        for name in ["v₀", "v0", "V_0"] { assertCorrection("v_0 = 5 m/s", "\(name) * 2 s =", writes: "v_0 * 2 s", gives: "10 m") }
        assertCorrection("80 Kg =", writes: "80 kg", gives: "80 kg")
        assertCorrection("5 kw =", writes: "5 kW", gives: "5000 W")
        assertCorrection("90 kmh =", writes: "90 km/h", gives: "25 m·s⁻¹")
        assertCorrection("3 m2 =", writes: "3 m²", gives: "3 m²")
        assertCorrection("P = 1500 W", "P → kw =", writes: "P → kW", gives: "1,5 kW")
        assertCorrection("θ = 30°", "sinθ =", writes: "sin(θ)", gives: "0,5")
        assertCorrection("ln2 =", writes: "ln(2)", gives: "0,693147")
        // Two short names one letter apart are two names.
        XCTAssertNil(line(["x1 = 2", "x2 * 3"]).advice)
    }

    func testALetterInTheOtherCase() {
        assertCorrection("m = 80 kg", "V = 5 m/s", "E = 0,5 * m * v² =", writes: "0,5 * m * V²", gives: "1000 J")
        assertCorrection("m = 80 kg", "v = 5 m/s", "E = 0,5 * m * V² =", writes: "0,5 * m * v²", gives: "1000 J",
                         says: "V est lu comme l’unité volt, car la feuille ne déclare pas V.")
        assertCorrection("K = 200 N/m", "x = 2 cm", "F = k * x =", writes: "K * x", gives: "4 N",
                         says: "k est lu comme une constante (constante de Boltzmann), car la feuille ne déclare pas k.")
        assertCorrection("m = 2 g", "E = m * C² =", writes: "m * c²", gives: "1,79751 × 10¹⁴ J")
        // m/s times a tesla is an electric field, but the sheet declares t.
        assertCorrection("v = 3 m/s", "t = 5 s", "d = v * T =", writes: "v * t", gives: "15 m",
                         says: "T est lu comme l’unité tesla, car la feuille ne déclare pas T.")
        // A volume is no speed, and nothing is said of a letter that gives no usual quantity.
        let volume = line(["m = 80 kg", "V = 10 m³", "E = 0,5 * m * v² ="])
        XCTAssertEqual(volume.advice?.corrections.count ?? 0, 0)
        let gas = line(["t = 5 s", "P * V = 2 mol * R * T"])
        XCTAssertEqual(gas.advice?.corrections.count ?? 0, 0)
    }

    func testRepairedSyntax() {
        assertCorrection("max(2, 3) =", writes: "max(2; 3)", gives: "3")
        assertCorrection("max(2,3) =", writes: "max(2; 3)", gives: "3")
        assertCorrection("sqrt(2 + 2 =", writes: "sqrt(2 + 2)", gives: "2")
        assertCorrection("(2 + 3)) =", writes: "(2 + 3)", gives: "5")
        assertCorrection("E = 2 kJ", "E en J =", writes: "E → J", gives: "2000 J")
        assertCorrection("m == 80 kg", writes: "m = 80 kg", gives: "80 kg")
    }

    /// The remark never changes a value, and a correct sheet has none.
    func testExamplesNeedNoAdvice() {
        for language in ["fr", "en", "es"] {
            EvalLanguage.use(localization: language)
            for example in ExampleLibrary.all {
                for line in NotebookEngine.evaluate(example.source).lines where line.status != .error {
                    XCTAssertNil(line.advice, "\(language) \(example.id) : \(line.source) – \(line.advice?.text ?? "")")
                }
            }
        }
    }

    /// Every text exists in the three languages, and a correction reads the same in each.
    func testAdviceFollowsTheLanguage() {
        let sheet = ["m = 80 kg", "v = 5 m/s", "E = 0.5 m v² ="]
        EvalLanguage.use(localization: "en")
        XCTAssertEqual(line(sheet).advice?.text, "m is read as the unit meter, although m is declared on line 1.")
        XCTAssertEqual(line(sheet).advice?.corrections.first?.title, "Write 0.5 * m * v²")
        EvalLanguage.use(localization: "es")
        XCTAssertEqual(line(sheet).advice?.text, "m se lee como la unidad metro, aunque m está declarado en la línea 1.")
        XCTAssertEqual(line(sheet).advice?.corrections.first?.title, "Escribir 0.5 * m * v²")
    }
}
