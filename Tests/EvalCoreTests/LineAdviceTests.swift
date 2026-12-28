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
        // Three declarations, or two quantities of another kind, state no equation.
        XCTAssertNil(line(["E = 1 J", "m = 2 kg", "E = m * g * 2 m", "E = m * 3 m²/s²"]).advice)
        XCTAssertNil(line(["E = 1000 J", "m = 80 kg", "E = m * g"]).advice)
    }

    // MARK: Products without signs

    func testAProductWrittenAsOneName() {
        assertCorrection("m = 2 kg", "h = 3 m", "E = mgh =", writes: "m * g * h", gives: "58,8399 J")
        assertCorrection("m = 2 kg", "v = 3 m/s", "E = 1/2mv² =", writes: "1/2 * m * v²", gives: "9 J")
        assertCorrection("m = 2 kg", "v = 3 m/s", "E = 0,5 mv² =", writes: "0,5 * m * v²", gives: "9 J")
        assertCorrection("m = 2 g", "E = mc² =", writes: "m * c²", gives: "1,79751 × 10¹⁴ J")
        assertCorrection("λ = 500 nm", "E = hc/λ =", writes: "h * c/λ", gives: "3,97289 × 10⁻¹⁹ J")
        assertCorrection("n1 = 2", "V1 = 3 L", "n1V1 =", writes: "n1 * V1", gives: "0,006 m³")
        assertCorrection("x = 3", "y = 4", "2xy + x² =", writes: "2 * x * y + x²", gives: "33")
        // A product is one divisor, one radicand or one argument.
        assertCorrection("q = 2 C", "B = 3 T", "m = 6 kg", "v = 5 m/s", "mv/qB =", writes: "m * v/(q * B)", gives: "5 m")
        assertCorrection("L = 2 H", "C = 8 F", "T0 = √LC =", writes: "√(L * C)", gives: "4 s")
        assertCorrection("r = 6371 km", "v = √2gr =", writes: "√(2 * g * r)", gives: "11178,4 m·s⁻¹")
        assertCorrection("x0 = 3 cm", "ω = 2 rad/s", "t = 0 s", "x0cos(ωt) =", writes: "x0 * cos(ω * t)", gives: "0,03 m")
        // The other declaration of E is wrong for the same reason.
        XCTAssertEqual(line(["m = 2 kg", "v = 3 m/s", "E = mv²/2", "E = 0,5mv²"]).advice?.corrections.map(\.text), ["0,5 * m * v²"])
        // A name that looks like a declared one is misspelled.
        assertCorrection("a = 1", "b = 2", "s = 3", "base = 5", "basse =", writes: "base", gives: "5")
        XCTAssertNil(line(["m = 2 kg", "volume =  3 L", "masse * 2 ="]).advice)
    }

    func testAProductReadAsAUnit() {
        assertCorrection("m = 80 kg", "P = mg =", writes: "m * g", gives: "784,532 N", says: "mg est lu comme l’unité milligramme.")
        assertCorrection("T = 300 K", "E = 3/2 kT =", writes: "3/2 * k * T", gives: "6,21292 × 10⁻²¹ J")
        assertCorrection("m = 2 kg", "r = 1 m", "a = Gm/r² =", writes: "G * m/r²", gives: "1,33486 × 10⁻¹⁰ m·s⁻²")
        assertCorrection("m = 5,97e24 kg", "r = 6371 km", "v = √(2Gm/r) =", writes: "√(2 * G * m/r)", gives: "11184,1 m·s⁻¹",
                         says: "Gm est lu comme l’unité gigamètre.")
        assertSilent("m = 80 kg", "x = 5 mg =", "y = 5mg =", "x / mg =")
        assertSilent("k = 2", "h = 3", "W = 4", "E = 5 kWh", "E / kWh =", "E → kWh")
    }

    func testAProductReadAsTheNameOfALine() {
        let sheet = ["P = 1 bar", "V = 24 L", "n = 1 mol", "PV = nRT", "T ="]
        XCTAssertEqual(line(sheet, 3).advice?.text, "PV est lu comme un seul nom.")
        // The side ab of a triangle is no product of a and b.
        XCTAssertNil(line(["a = 3 cm", "b = 4 cm", "ab = 5 cm"]).advice)
        XCTAssertEqual(line(sheet, 3).advice?.corrections.map(\.source), ["P * V = n * R * T"])
        XCTAssertEqual(line(sheet[..<3] + ["P * V = n * R * T", "T ="]).formattedValue, "288,654 K")
        // A name that the sheet uses is a name.
        XCTAssertNil(line(["P = 1 bar", "V = 24 L", "PV = 2 kJ", "PV / 2 ="], 2).advice)
    }

    // MARK: Units and constants

    func testUnitsUnderTheirEverydayName() {
        assertCorrection("m = 2 t =", writes: "2 tonnes", gives: "2000 kg")
        assertCorrection("d = 3 d =", writes: "3 jours", gives: "259200 s")
        assertCorrection("A = 2 in² =", writes: "2 pouce²", gives: "0,00129032 m²")
        assertCorrection("x = 3 kilos =", writes: "3 kg", gives: "3 kg")
        assertCorrection("v = 5 mètres/seconde =", writes: "5 m/s", gives: "5 m·s⁻¹")
        assertCorrection("P = 30 psi → bar", writes: "30 lbf/pouce²", gives: "2,06843 bar")
        XCTAssertEqual(line(["5 j ="]).advice?.corrections.map(\.text), ["5 jours", "5 J"])
        XCTAssertEqual(line(["12 kn ="]).advice?.corrections.map(\.text), ["12 kN", "12 nœuds"])
        XCTAssertEqual(line(["12 kn → km/h"]).advice?.corrections.map(\.text), ["12 nœuds"])
        // The sheet gives t a meaning.
        XCTAssertNil(line(["t = 2 s", "3 t =", ""], 1).advice)
    }

    func testUnitsAttachedToNumbersInASum() {
        assertCorrection("m = 500g + 200g =", writes: "500 g + 200 g", gives: "0,7 kg",
                         says: "g est lu comme une constante (pesanteur standard). Pour l’unité gramme, laissez un espace.")
        assertCorrection("1h + 30min =", writes: "1 h + 30min", gives: "5400 s")
        assertCorrection("2h → min", writes: "2 h", gives: "120 min")
        assertCorrection("v = 10km / 2h =", writes: "10km / 2 h", gives: "1,38889 m·s⁻¹")
        assertSilent("a = 3g + 2g =", "P = 10kg * 3g =")
    }

    // MARK: What the engine does not read

    func testFunctionsUnderAnotherName() {
        assertCorrection("log2(8) =", writes: "log(8; 2)", gives: "3")
        assertCorrection("log₂(4 + 4) =", writes: "log(4 + 4; 2)", gives: "3")
        assertCorrection("sen(30°) =", writes: "sin(30°)", gives: "0,5")
        assertCorrection("Tan(45°) =", writes: "tan(45°)", gives: "1")
        assertCorrection("ln(e) =", writes: "ln(exp(1))", gives: "1")
        let derivative = line(["f(x) = x²", "f'(2) ="])
        XCTAssertEqual(derivative.message, "Eval ne calcule pas les dérivées. Définissez f'(x) sur une ligne, par exemple f'(x) = 2x.")
    }

    func testSignsThatTheEngineDoesNotRead() {
        assertCorrection("6 : 2 =", writes: "6 / 2", gives: "3")
        assertCorrection("5 — 3 =", writes: "5 - 3", gives: "2")
        assertCorrection("masse : 80 kg", writes: "masse = 80 kg", gives: "80 kg")
        assertCorrection("m := 5 kg", writes: "m = 5 kg", gives: "5 kg")
        assertCorrection("∛8 =", writes: "cbrt(8)", gives: "2")
        assertCorrection("∜(8 + 8) =", writes: "root(8 + 8; 4)", gives: "2")
        assertCorrection("[(1 + 2) * 3]/2 =", writes: "((1 + 2) * 3)/2", gives: "4,5")
        assertCorrection("20 % de 50 =", writes: "20 % * 50", gives: "10")
        assertCorrection("total = 12,50 € * 2 =", writes: "total = 12,50 * 2", gives: "25")
        assertCorrection("$5 * 2 =", writes: "5 * 2", gives: "10")
        XCTAssertTrue(line(["prix = 12 €"]).message?.hasPrefix("Eval ne connaît pas les monnaies : écrivez le nombre sans « € ».") == true)
        assertCorrection("a) v = 5 m/s", writes: "v = 5 m/s", gives: "5 m·s⁻¹")
        assertCorrection("• v = 5 m/s", writes: "v = 5 m/s", gives: "5 m·s⁻¹")
        assertCorrection("1. m = 80 kg", writes: "m = 80 kg", gives: "80 kg")
        assertCorrection("- m = 80 kg", writes: "m = 80 kg", gives: "80 kg")
        // The = first, as in a spreadsheet, or on the next line of a calculation.
        assertCorrection("=3 + 4", writes: "3 + 4 =", gives: "7")
        assertCorrection("m = 80 kg", " = 2 * m =", writes: "2 * m", gives: "160 kg")
        XCTAssertEqual(line(["=3+4 # note"]).advice?.corrections.map(\.source), ["3+4 = # note"])
        assertCorrection("m = 80 kg.", writes: "m = 80 kg", gives: "80 kg")
        assertCorrection("n = 3 ;", writes: "n = 3", gives: "3")
        for arrow in ["=>", "⇒", "->"] { XCTAssertEqual(line(["50 km/h \(arrow) m/s"]).formattedValue, "13,8889 m/s") }
        assertCorrection("=> v = 5 m/s", writes: "v = 5 m/s", gives: "5 m·s⁻¹")
        // As in an exercise.
        assertCorrection("2 + 3 = ?", writes: "2 + 3 =", gives: "5")
        assertCorrection("5 km = ? m", writes: "5 km → m", gives: "5000 m")
        // A correction that would be another mistake is none.
        XCTAssertNil(line(["a : b ="]).advice)
    }

    func testACorrectionLeavesNoOtherMistake() {
        assertCorrection("5 mètres en km", writes: "5 m → km", gives: "0,005 km")
        assertCorrection("5 km → mètres", writes: "5 km → m", gives: "5000 m")
        assertCorrection("v = 5 mètres par seconde", writes: "5 m/s", gives: "5 m·s⁻¹")
        assertCorrection("90 kilomètres par heure en mètres par seconde", writes: "90 km/heure → m/s", gives: "25 m/s")
        assertCorrection("5 km = … mètres # note", writes: "5 km → m", gives: "5000 m")
        assertCorrection("12 mètres carrés =", writes: "12 m²", gives: "12 m²")
        assertCorrection("d = 2 minutes et 30 secondes", writes: "2 min 30 s", gives: "150 s")
        for source in ["F = 10 N et 5 N", "E = 5 J et 3 m", "t = 5 s et 3 min", "L = 5 m et 20 cm²"] {
            XCTAssertEqual(line([source]).advice?.corrections.map(\.text) ?? [], [], source)
        }
        assertCorrection("100 kilo ohms =", writes: "100 kΩ", gives: "100000 Ω")
        assertCorrection("5 centilitres → mL", writes: "5 cL", gives: "50 mL")
        assertCorrection("25 C en F", writes: "25 °C → °F", gives: "77 °F")
        assertCorrection("3 in to cm", writes: "3 pouce → cm", gives: "7,62 cm")
        // The words of a conversion are no products, whatever the sheet declares.
        assertCorrection("n = 2 mol", "n en mmol", writes: "n → mmol", gives: "2000 mmol")
        assertCorrection("p = 2 bar", "r = 3 cm", "v = 5 m per s", writes: "5 m/s", gives: "5 m·s⁻¹")
        // 2gr is a product where r is declared, and 5 gr a mass.
        assertCorrection("r = 5 m", "v = sqrt(2gr) =", writes: "sqrt(2 * g * r)", gives: "9,90285 m·s⁻¹")
        assertCorrection("r = 5 m", "m = 5 gr", writes: "5 g", gives: "0,005 kg")
        // The circumference is no number of gas constants, and a horsepower no product.
        XCTAssertNil(line(["2 pi r ="]).advice)
        XCTAssertNil(line(["12 ch ="]).advice)
        XCTAssertEqual(line(["2 kilogrammes de farine"]).advice?.corrections.map(\.source), ["# 2 kilogrammes de farine"])
    }

    func testAnArrowInsideParentheses() {
        assertCorrection("E = 6 kWh", "prix = 0,25", "(E → kWh) * prix =", writes: "(E/(1 kWh)) * prix =", gives: "1,5")
        assertCorrection("E = 6 kWh", "(E + E → kWh) =", writes: "((E + E)/(1 kWh)) =", gives: "12")
        let result = line(["E = 6 kWh", "(E → kWh) * 2 ="])
        XCTAssertEqual(result.message, "→ convertit le résultat de la ligne, pas une partie du calcul. Pour un nombre de kWh, divisez par 1 kWh.")
        XCTAssertNil(line(["T = 300 K", "(T → °C) * 2 ="]).advice)
    }

    func testATitleWithoutItsMark() {
        for title in ["Chute libre", "Calcul de l’énergie", "Exercice 1", "Exercice 1 : chute libre", "Question 1 a)", "1) Calculer", "Données :"] {
            let result = line(["m = 80 kg", title])
            XCTAssertEqual(result.advice?.text, "Un titre commence par #, et une note par //.", title)
            XCTAssertEqual(result.advice?.corrections.map(\.source), ["# \(title)"])
        }
        // Names that nothing declares, in a formula.
        for formula in ["masse * vitesse", "masse =", "vitesse =", "f(distance)", "x y"] {
            XCTAssertNil(line([formula]).advice, formula)
        }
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
    /// The products of a line may touch, or share the sign between them.
    func testNeighbouringProductsAreCorrectedTogether() {
        assertCorrection("m = 80 kg", "v = 5 m/s", "E = 0,5 m 5 m v² =", writes: "0,5 * m * 5 * m * v²", gives: "400000 kg²·m²·s⁻²")
        assertCorrection("m = 2 kg", "v = 5 m/s", "h = 3 m", "x = gh mv =", writes: "g * h * m * v", gives: "294,2 kg·m³·s⁻³")
    }

    func testAdviceFollowsTheLanguage() {
        let sheet = ["m = 80 kg", "v = 5 m/s", "E = 0.5 m v² ="]
        EvalLanguage.use(localization: "en")
        XCTAssertEqual(line(sheet).advice?.text, "m is read as the unit meter, although m is declared on line 1.")
        XCTAssertEqual(line(sheet).advice?.corrections.first?.title, "Write 0.5 * m * v²")
        EvalLanguage.use(localization: "es")
        XCTAssertEqual(line(sheet).advice?.text, "m se lee como la unidad metro, aunque m está declarado en la línea 1.")
        XCTAssertEqual(line(sheet).advice?.corrections.first?.title, "Escribir 0.5 * m * v²")
        let sheets = [["m = 80 kg", "P = mg ="], ["P = 1 Pa", "V = 2 L", "n = 1 mol", "PV = nRT"], ["Chute libre"], ["500g + 200g ="]]
        for sheet in sheets {
            let advice = ["fr", "en", "es"].map { language in
                EvalLanguage.use(localization: language)
                return line(sheet).advice
            }
            XCTAssertFalse(advice.contains(nil), sheet.description)
            let texts = advice.map { $0?.text ?? $0?.corrections.first?.title ?? "" }
            XCTAssertEqual(Set(texts).count, 3, texts.description)
        }
    }
}
