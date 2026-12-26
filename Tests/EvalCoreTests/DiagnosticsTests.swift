import XCTest
@testable import EvalCore

final class DiagnosticsTests: XCTestCase {
    private let engine = NotebookEngine()

    func testUndeclaredSymbolResolvedAsUnitIsReported() {
        let evaluation = engine.evaluate("p = 101325 Pa\nV = 24 L\nn = 1 mol\np*V/(n*R*T)")
        XCTAssertEqual(evaluation.lines[3].status, .success)
        XCTAssertEqual(evaluation.symbolUnits.map(\.symbol), ["T"])
        XCTAssertEqual(evaluation.symbolUnits.first?.name, "Tesla")
        XCTAssertEqual(evaluation.constants.map(\.id), ["R"])
    }

    func testSymbolUnitsAreListedOnceInOrderOfFirstUseThroughDeclarations() {
        let evaluation = engine.evaluate("E = m*g*h\nF2 = T + V\nE\nE\nT")
        XCTAssertEqual(evaluation.symbolUnits.map(\.symbol), ["m", "T", "V"])
        XCTAssertEqual(evaluation.constants.map(\.id), ["g", "h"])
    }

    func testSuffixUnitsAreNotReported() {
        for source in ["5 m", "72 km/h", "v = 20 m/s\nv * 2 kg", "3 g/cm³"] {
            XCTAssertTrue(engine.evaluate(source).symbolUnits.isEmpty, source)
        }
    }

    func testPercentAndDegreeNotationAreNotReported() {
        for source in ["35%", "P = 200 W\nP * 15%", "sin(30°)", "θ = 30°\nθ", "x = 30deg\nx", "50 %"] {
            let evaluation = engine.evaluate(source)
            XCTAssertTrue(evaluation.lines.allSatisfy { $0.status != .error }, source)
            XCTAssertTrue(evaluation.symbolUnits.isEmpty, "\(source): \(evaluation.symbolUnits.map(\.symbol))")
        }
    }

    func testDeclaredSymbolIsNotReported() {
        XCTAssertTrue(engine.evaluate("T = 300 K\nT * 2").symbolUnits.isEmpty)
        XCTAssertTrue(engine.evaluate("m = 80 kg\n5 m").symbolUnits.isEmpty)
    }

    func testCompactNumberUnitIsReported() {
        XCTAssertEqual(engine.evaluate("2m").symbolUnits.map(\.symbol), ["m"])
        XCTAssertEqual(engine.evaluate("10N").symbolUnits.map(\.symbol), ["N"])
    }

    func testBareUnitFallbackRemainsUsable() throws {
        let evaluation = engine.evaluate("an\n1 mi")
        XCTAssertEqual(evaluation.lines[0].quantity?.value, 31_557_600)
        XCTAssertEqual(evaluation.symbolUnits.map(\.symbol), ["an"])
    }

    func testUnitPowerTypoSuggestsSuperscript() {
        XCTAssertEqual(engine.evaluate("2 m2").lines[0].message,
                       "« m2 » est inconnu. Pour une puissance d’unité, écrivez m² ou m^2 ; pour une variable, ajoutez une déclaration m2 = ….")
        XCTAssertTrue(engine.evaluate("3 cm3").lines[0].message?.contains("cm²") == true)
        // A declaration stays valid, and a stem that is no unit gets the general message.
        XCTAssertEqual(engine.evaluate("m2 = 3 kg\nm2 * 2").lines[1].quantity?.value, 6)
        XCTAssertTrue(engine.evaluate("x2 + 1").lines[0].message?.hasPrefix("« x2 » n’est ni une variable déclarée") == true)
    }

    func testGeneralUnknownSymbolMessage() {
        XCTAssertEqual(engine.evaluate("banane * 2").lines[0].message,
                       "« banane » n’est ni une variable déclarée, ni une constante, ni une unité connue. Ajoutez une déclaration, par exemple banane = 7,2 m, ou consultez Références › Unités.")
    }

    func testRadianAdviceDoesNotReplaceTheEqualityMessage() {
        XCTAssertEqual(engine.evaluate("sin(30) == sin(30)").lines[0].message, "Égalité vérifiée.")
    }

    func testAnErrorColumnCountsFromTheStartOfTheLine() {
        XCTAssertTrue(engine.evaluate("x = 2 +").lines[0].message?.hasSuffix("(colonne 8)") == true)
        XCTAssertTrue(engine.evaluate("2 +").lines[0].message?.hasSuffix("(colonne 4)") == true)
    }
}
