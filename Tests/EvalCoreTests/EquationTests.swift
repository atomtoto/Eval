import XCTest
@testable import EvalCore

final class EquationTests: XCTestCase {
    private func evaluate(_ lines: String...) -> NotebookEvaluation {
        NotebookEngine.evaluate(lines.joined(separator: "\n"))
    }

    func testQuadraticGivesItsExactAndDecimalSolutions() {
        let result = evaluate("3x^2 + 2x - 3 = 0", "x =")
        let line = result.lines[1]
        XCTAssertEqual(line.status, .success, line.message ?? "")
        XCTAssertEqual(line.formattedValue, "(−1 ± √10)/3 ≈ 0,720759 ; −1,38743")
        XCTAssertEqual(line.quantity?.value ?? 0, (-1 + 10.0.squareRoot()) / 3, accuracy: 1e-12)
        XCTAssertEqual(line.solutions?.values.count, 2)
        // The equation then holds with the value the sheet uses.
        XCTAssertEqual(result.lines[0].message, "Égalité vérifiée.")
    }

    func testTheRequestMayComeFirst() {
        let result = evaluate("x =", "x² = 2")
        XCTAssertEqual(result.lines[0].formattedValue, "±√2 ≈ 1,41421 ; −1,41421")
    }

    func testRationalSolutionsNeedNoApproximation() {
        XCTAssertEqual(evaluate("x^2 - 5x + 6 = 0", "x =").lines[1].formattedValue, "2 ; 3")
        XCTAssertEqual(evaluate("2x = 3", "x =").lines[1].formattedValue, "1,5")
        XCTAssertEqual(evaluate("3x = 2", "x =").lines[1].formattedValue, "2/3 ≈ 0,666667")
        XCTAssertEqual(evaluate("x^3 - 6x^2 + 11x - 6 = 0", "x =").lines[1].formattedValue, "1 ; 2 ; 3")
        XCTAssertEqual(evaluate("x^3 = 2x", "x =").lines[1].formattedValue, "0 ; ±√2 ≈ 0 ; 1,41421 ; −1,41421")
    }

    func testADoubleRootIsSaidOnce() {
        let line = evaluate("x^2 - 2x + 1 = 0", "x =").lines[1]
        XCTAssertEqual(line.formattedValue, "1")
        XCTAssertEqual(line.message, "Solution double.")
    }

    func testNoRealSolutionGivesTheComplexOnes() {
        let line = evaluate("3x^2 + 2x + 1 = 0", "x =").lines[1]
        XCTAssertEqual(line.status, .error)
        XCTAssertEqual(line.message, "Aucune solution réelle : les solutions sont complexes, x = (−1 ± i√2)/3.")
    }

    func testDeclaredValuesAndUnitsAreUsed() {
        let result = evaluate("m = 80 kg", "1000 J = 0,5 * m * v^2", "v =")
        let line = result.lines[2]
        XCTAssertEqual(line.status, .success, line.message ?? "")
        XCTAssertEqual(line.formattedValue, "−5 m·s⁻¹ ; 5 m·s⁻¹")
        XCTAssertEqual(line.quantity?.value ?? 0, 5, accuracy: 1e-12)
        XCTAssertEqual(line.quantity?.dimension, Dimension(length: 1, time: -1))
    }

    func testAConversionShowsTheDecimalsInItsUnit() {
        let result = evaluate("1000 J = 0,5 * 80 kg * v^2", "v → km/h =")
        XCTAssertEqual(result.lines[1].formattedValue, "−18 km/h ; 18 km/h")
    }

    func testCoefficientsFromDeclarationsStayExactWhenSmall() {
        let result = evaluate("a = 3", "a x^2 + 2x - 3 = 0", "x =")
        XCTAssertEqual(result.lines[2].formattedValue, "(−1 ± √10)/3 ≈ 0,720759 ; −1,38743")
    }

    func testTheUnknownMayBeReadThroughADeclaration() {
        let result = evaluate("y = 2x + 1", "y^2 = 9", "x =", "y =")
        XCTAssertEqual(result.lines[2].formattedValue, "−2 ; 1")
        XCTAssertEqual(result.lines[2].message, "Les autres lignes utilisent x = 1.")
        XCTAssertEqual(result.lines[3].quantity?.value ?? 0, 3, accuracy: 1e-12)
    }

    func testOtherEquationsAreSolvedNumerically() {
        let line = evaluate("exp(x) = 2", "x =").lines[1]
        XCTAssertEqual(line.status, .success, line.message ?? "")
        XCTAssertEqual(line.quantity?.value ?? 0, Foundation.log(2), accuracy: 1e-12)
        XCTAssertNil(line.solutions)

        // The dimension of d follows from the equation; l would be the litre.
        let pendulum = evaluate("2 s = 2 * pi * sqrt(d / g)", "d =").lines[1]
        XCTAssertEqual(pendulum.status, .success, pendulum.message ?? "")
        XCTAssertEqual(pendulum.formattedValue, "0,993621 m")
    }

    func testPowersOfSumsAreExpanded() {
        XCTAssertEqual(evaluate("(x - 1)^10 = 0", "x =").lines[1].message, "Solution de multiplicité 10.")
        XCTAssertEqual(evaluate("(x + 1)^2 = 4", "x =").lines[1].formattedValue, "−3 ; 1")
    }

    func testHigherDegreesAreSolvedNumerically() {
        let line = evaluate("x^3 + x - 1 = 0", "x =").lines[1]
        XCTAssertEqual(line.status, .success, line.message ?? "")
        XCTAssertEqual(line.quantity?.value ?? 0, 0.6823278038280193, accuracy: 1e-12)
    }

    func testUndeclaredNamesWithoutRequestKeepTheirError() {
        let result = evaluate("F == m * acc", "m = 2 kg", "F = 4 N")
        XCTAssertEqual(result.lines[0].status, .error)
        XCTAssertEqual(result.lines[0].message,
                       "« acc » est inconnu. Pour résoudre l’équation, ajoutez une ligne acc = ; pour une valeur connue, déclarez-la, par exemple acc = 2.")
    }

    func testRequestsNeedExactlyOneEquation() {
        XCTAssertEqual(evaluate("x =").lines[0].message,
                       "Aucune équation ne contient « x ». Donnez sa valeur, par exemple x = 5, ou écrivez une équation, par exemple 2x + 1 = 0.")
        XCTAssertEqual(evaluate("x + 1 = 2", "2x = 2", "x =").lines[2].message,
                       "Plusieurs équations contiennent « x » (lignes 1, 2). Gardez-en une seule pour le calculer.")
        XCTAssertEqual(evaluate("x + y = 2", "x =", "y =").lines[1].message,
                       "La relation de « x » contient aussi l’inconnue « y » : une seule inconnue par relation.")
    }

    func testAnUnknownUnderAFractionBar() {
        let values = [
            "y = 10\ny == 5/(2x)\nx =": "0,25", "v = 90 km/h\nd = 45 km\nv == d/t\nt → min": "30 min",
            "E = 100 J\np = 10 kg*m/s\nE == p²/(2m)\nm =": "0,5 kg", "f = 5 cm\np = 20 cm\n1/f == 1/p + 1/q\nq → cm": "6,66667 cm",
            "U = 12 V\nI = 2 A\nI == U/(2R)\nR = ?": "3 Ω", "2/x² + 3/x³ == 5/x\nx =": "−0,6 ; 1"
        ]
        for (sheet, value) in values { XCTAssertEqual(NotebookEngine.evaluate(sheet).lines.last?.formattedValue, value, sheet) }
        XCTAssertEqual(NotebookEngine.evaluate("5/x == 0\nx =").lines[1].message, "L’équation de la ligne 1 n’a pas de solution.")
    }

    /// What `x =` finds for an equation in x.
    private func solutions(_ equation: String) -> [Double] {
        let line = evaluate(equation, "x =").lines[1]
        return line.solutions?.values.map(\.value) ?? line.quantity.map { [$0.value] } ?? []
    }

    private func assertSolutions(_ equation: String, _ expected: [Double], file: StaticString = #filePath, line: UInt = #line) {
        let found = solutions(equation)
        XCTAssertEqual(found.count, expected.count, "\(equation) : \(found)", file: file, line: line)
        for (value, expected) in zip(found, expected) {
            XCTAssertEqual(value, expected, accuracy: 1e-6 * max(abs(expected), 1e-3), equation, file: file, line: line)
        }
    }

    func testFractionsThatContainTheUnknownAreMultipliedOut() {
        XCTAssertEqual(evaluate("1/(x-1) + 1/(x+1) = 3", "x =").lines[1].formattedValue, "(1 ± √10)/3 ≈ 1,38743 ; −0,720759")
        XCTAssertEqual(evaluate("1/x + 1/(x+1) = 2", "x =").lines[1].formattedValue, "±√2/2 ≈ 0,707107 ; −0,707107")
        // Between an object and its image, a lens has two places.
        XCTAssertEqual(evaluate("f = 5 cm", "L = 25 cm", "1/f == 1/p + 1/(L - p)", "p → cm").lines[3].formattedValue,
                       "6,90983 cm ; 18,0902 cm")
        XCTAssertEqual(evaluate("10 == 1/sqrt(1 - v²/c²)", "v =").lines[1].formattedValue, "−298289729 m·s⁻¹ ; 298289729 m·s⁻¹")
        // What the multiplication adds is no solution.
        assertSolutions("(x^2 - 1)/(x - 1) = 0", [-1])
        XCTAssertEqual(evaluate("(x^2 - 1)/(x - 1) = 2", "x =").lines[1].message, "L’équation de la ligne 1 n’a pas de solution.")
        XCTAssertEqual(evaluate("R1 = 10 ohm", "R = 4 ohm", "1/R == 1/R1 + 1/(R1 + x)", "x =").lines[3].formattedValue, "−3,33333 Ω")
        assertSolutions("x^3/(x + 20) = 5x/(x - 10)", [0, 11.236924873])
    }

    func testSolutionsWithoutAChangeOfSignAreFound() {
        let pi = Double.pi
        assertSolutions("sin(x) = 1", [-5.5, -3.5, -1.5, 0.5, 2.5, 4.5].map { $0 * pi })
        assertSolutions("sin(x + 25) + 3 = 2", [-14.0044257, -7.7212404, -1.4380551, 4.8451302, 11.1283155, 17.4115008])
        assertSolutions("tan(x) = sin(x)", [-3, -2, -1, 0, 1, 2].map { $0 * pi })
        assertSolutions("abs(x - 2) = 0", [2])
        assertSolutions("abs(x^2 - 2) = 0", [-2.0.squareRoot(), 2.0.squareRoot()])
        // Two solutions between the points of the scan, or one exactly on a point.
        assertSolutions("abs(x - 9) = 0,00002", [8.99998, 9.00002])
        assertSolutions("(x - 1)*ln(x/1,1) = 0", [1, 1.1])
    }

    func testSolutionsNearTheEdgesOfTheDomainAreFound() {
        assertSolutions("sqrt(2 - x) = 0,1", [1.99])
        assertSolutions("sqrt(x - 5) = 0", [5])
        assertSolutions("ln(x - 3) = -2", [3 + Foundation.exp(-2.0)])
        assertSolutions("acos(x) = 0", [1])
        assertSolutions("sqrt(1 - (x - 5)^2) = 0,5", [5 - 0.75.squareRoot(), 5 + 0.75.squareRoot()])
    }

    func testAValueThatTheEquationCannotTakeIsNoSolution() {
        // Simplified, they give 0, 0, 1 and −4.
        for equation in ["(x^2 + 3x)/x = 3", "x^2/x = 0", "x*(x - 1)/(x - 1) = 1", "sqrt(x)^2 = -4"] {
            XCTAssertEqual(evaluate(equation, "x =").lines[1].message, "L’équation de la ligne 1 n’a pas de solution.", equation)
        }
        XCTAssertEqual(evaluate("x^2*(x - 5)/x = 0", "x =").lines[1].formattedValue, "5")
        XCTAssertEqual(evaluate("(x^2 - 4)/(x - 2) = 0", "x =").lines[1].formattedValue, "−2")
        // √2 rounded is not quite allowed.
        XCTAssertEqual(evaluate("sqrt(x^2 - 2)^2 = 0", "x =").lines[1].formattedValue, "±√2 ≈ 1,41421 ; −1,41421")
        XCTAssertEqual(evaluate("sqrt(2 - x^2)^2 = 0", "x =").lines[1].formattedValue, "±√2 ≈ 1,41421 ; −1,41421")
    }

    func testASolutionAgainstTheEdgeOfALogarithmIsFound() {
        XCTAssertEqual(evaluate("0,2/(x - 7)*ln(50 - x^2) = 0,2", "x =").lines[1].formattedValue, "−7,07107")
        XCTAssertEqual(evaluate("ln(1 - x) == -20", "x = ? %").lines[1].formattedValue, "100 %")
    }

    func testRoundingErrorsGiveNoSolution() {
        for equation in ["exp(-x) = 0", "tanh(x) = 1", "cos(x)*tan(x) = 20", "sin((0,3x)^2) + 0,3 = 1,5", "sin(x) = 2"] {
            XCTAssertEqual(evaluate(equation, "x =").lines[1].message,
                           "Aucune solution trouvée pour « x » entre 10⁻¹² et 10¹².", equation)
        }
        let line = evaluate("exp(x) = 1 + x", "x =").lines[1]
        XCTAssertEqual(line.formattedValue, "0")
        XCTAssertNil(line.message)
    }

    func testTheSolutionsClosestToZeroAreShown() {
        let closest = "D’autres solutions existent ; les six plus proches de zéro sont affichées."
        assertSolutions("tan(x) = 5", (-3...2).map { Foundation.atan(5.0) + Double($0) * .pi })
        XCTAssertEqual(evaluate("tan(x) = 5", "x =").lines[1].message, closest)
        // A wave that only reaches the other side far from zero, or that starts with the domain.
        assertSolutions("sin(x)*exp(x/50) = 2 + cos(x)/3", [38.985807, 39.890939, 45.052441, 46.352930, 51.179179, 52.758872])
        assertSolutions("ln(x - 100) + 5 = tan(x + 50)", solutions("ln(x - 100) + 5 = sin(x + 50)/cos(x + 50)"))
        assertSolutions("cos(8x) + 20/(x - 6) = abs(x + 50)", [-50.361935, -50.133050, -49.560668, -49.432471, 6.360079])
        // floor(x) = 3 is true up to 4.
        XCTAssertEqual(evaluate("floor(x) = 3", "x =").lines[1].formattedValue, "3")
        XCTAssertEqual(evaluate("floor(x) = 3", "x =").lines[1].message, "D’autres solutions sont possibles.")
    }

    func testDeclarationsThatDoubleTheFormulaAtEachStepStayFast() {
        for (first, last) in [("x = ?", ""), ("", "x =")] {
            let chain = ["a1 = x*x + x"] + (2...25).map { "a\($0) = a\($0 - 1)*a\($0 - 1) + a\($0 - 1)" }
            let start = Date()
            let result = NotebookEngine.evaluate(([first] + chain + ["a25 == 5", last]).joined(separator: "\n"))
            XCTAssertLessThan(Date().timeIntervalSince(start), 5)
            XCTAssertEqual(result.lines[first.isEmpty ? 27 : 0].quantity?.value ?? 0, 0.0467777, accuracy: 1e-6)
        }
    }

    func testPolynomialsKeepZeroAndVerySmallRoots() {
        XCTAssertEqual(evaluate("x^4 - 10x^3 - 5x^2 - 100x = 0", "x =").lines[1].formattedValue, "0 ; 11,2369")
        // (x + 2)(x − 1)(x − 3), for x in units of 10⁻¹⁰, then of 10¹².
        for unit in [1e-10, 1e12] {
            let roots = RealPolynomial.roots([6 * unit * unit * unit, -5 * unit * unit, -2 * unit, 1])
            XCTAssertEqual(roots.count, 3)
            for (root, expected) in zip(roots, [-2.0, 1, 3]) { XCTAssertEqual(root.value / unit, expected, accuracy: 1e-9) }
            XCTAssertEqual(roots.map(\.multiplicity), [1, 1, 1])
        }
        // (x − 0,1)³(x + 5)
        let multiple = RealPolynomial.roots([-0.005, 0.149, -1.47, 4.7, 1])
        XCTAssertEqual(multiple.map(\.multiplicity), [1, 3])
        XCTAssertEqual(multiple.last?.value ?? 0, 0.1, accuracy: 1e-5)
    }

    func testDegenerateEquationsAreExplained() {
        XCTAssertEqual(evaluate("x - x = 1", "x =").lines[1].message,
                       "L’équation de la ligne 1 n’a pas de solution : « x » disparaît en la simplifiant.")
        XCTAssertEqual(evaluate("2x = x + x", "x =").lines[1].message,
                       "L’équation de la ligne 1 est vérifiée pour toute valeur de « x » : elle ne permet pas de le calculer.")
    }

    func testConstantsAndUnitsAreNotUnknowns() {
        // c is the speed of light, so `c =` shows it rather than solving.
        let result = evaluate("c = ", "2c = 6")
        XCTAssertEqual(result.lines[0].kind, .expression)
        XCTAssertNil(result.lines[0].solutions)
    }

    func testDependenciesIncludeTheEquationsNames() {
        let result = evaluate("a = 3", "a x^2 + 2x - 3 = 0", "x =")
        XCTAssertEqual(result.lines[2].dependencies, ["a"])
    }
}
