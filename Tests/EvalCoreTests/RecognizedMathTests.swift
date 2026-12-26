import XCTest
@testable import EvalCore

final class RecognizedMathTests: XCTestCase {
    private typealias Box = RecognizedMath.Box
    private typealias Fragment = RecognizedMath.Fragment

    /// Characters of equal width on one baseline, with some of them raised and smaller.
    private func fragment(_ text: String, x: Double = 0.1, y: Double = 0.5, raised: Set<Int> = []) -> Fragment {
        let width = 0.03, height = 0.06
        let boxes = text.indices.enumerated().map { offset, _ -> Box in
            raised.contains(offset)
                ? Box(x: x + Double(offset) * width, y: y - height * 0.3, width: width * 0.7, height: height * 0.5)
                : Box(x: x + Double(offset) * width, y: y, width: width, height: height)
        }
        let box = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }
        return Fragment(text: text, box: box, characterBoxes: boxes)
    }

    func testRaisedDigitsBecomeExponents() {
        XCTAssertEqual(RecognizedMath.lines(from: [fragment("3x2+2x-3=0", raised: [2])]), ["3x²+2x-3=0"])
        XCTAssertEqual(RecognizedMath.lines(from: [fragment("E=mc2", raised: [4])]), ["E=mc²"])
        XCTAssertEqual(RecognizedMath.lines(from: [fragment("x-12", raised: [1, 2, 3])]), ["x⁻¹²"])
        // Digits on the line stay digits.
        XCTAssertEqual(RecognizedMath.lines(from: [fragment("x2+10")]), ["x2+10"])
    }

    func testFragmentsJoinIntoLinesTopToBottom() {
        let lines = RecognizedMath.lines(from: [
            Fragment(text: "x =", box: Box(x: 0.1, y: 0.4, width: 0.1, height: 0.05)),
            Fragment(text: "m = 80 kg", box: Box(x: 0.1, y: 0.1, width: 0.3, height: 0.05)),
            Fragment(text: "v = 5 m/s", box: Box(x: 0.1, y: 0.2, width: 0.3, height: 0.05)),
            Fragment(text: "+ 1", box: Box(x: 0.6, y: 0.21, width: 0.1, height: 0.05)),
        ])
        XCTAssertEqual(lines, ["m = 80 kg", "v = 5 m/s + 1", "x ="])
    }

    func testABarBetweenTwoFragmentsIsAFraction() {
        let lines = RecognizedMath.lines(from: [
            Fragment(text: "E =", box: Box(x: 0.05, y: 0.47, width: 0.1, height: 0.06)),
            Fragment(text: "m v2", box: Box(x: 0.22, y: 0.38, width: 0.12, height: 0.06)),
            Fragment(text: "——", box: Box(x: 0.2, y: 0.49, width: 0.16, height: 0.01)),
            Fragment(text: "2", box: Box(x: 0.26, y: 0.52, width: 0.03, height: 0.06)),
        ])
        XCTAssertEqual(lines, ["E = (m v2)/2"])
    }

    func testLookAlikesAreSpelledForTheSheet() {
        XCTAssertEqual(RecognizedMath.normalized("F = m − a"), "F = m - a")
        XCTAssertEqual(RecognizedMath.normalized("x**2 = 1O5"), "x^2 = 105")
        XCTAssertEqual(RecognizedMath.normalized("$E = \\frac{1}{2} m v^{2}$"), "E = 1/2 * m v^2")
        XCTAssertEqual(RecognizedMath.normalized("\\frac{a+b}{\\sqrt{2}}"), "(a+b)/√2")
        XCTAssertEqual(RecognizedMath.normalized("\\sqrt{x+1} \\cdot \\pi"), "√(x+1) * π")
        XCTAssertEqual(RecognizedMath.normalized("\\frac{1}{2} g t^2"), "1/2 * g t^2")
        // Outside LaTeX, the sheet's own reading applies: 2 m is two metres.
        XCTAssertEqual(RecognizedMath.normalized("d = 2 m"), "d = 2 m")
        XCTAssertEqual(RecognizedMath.normalized("```x = 2```"), "x = 2")
    }

    func testBrokenLinesAreJoined() {
        XCTAssertEqual(RecognizedMath.joiningBrokenLines(["2 x =", "4"]), ["2 x = 4"])
        XCTAssertEqual(RecognizedMath.joiningBrokenLines(["3x^2", "+ 2x", "- 3", "= 0"]), ["3x^2 + 2x - 3 = 0"])
        // A request followed by another equation stays apart, and so do notes.
        XCTAssertEqual(RecognizedMath.joiningBrokenLines(["x =", "2x + 1 = 5"]), ["x =", "2x + 1 = 5"])
        XCTAssertEqual(RecognizedMath.joiningBrokenLines(["# Titre", "- note"]), ["# Titre", "- note"])
        XCTAssertEqual(RecognizedMath.joiningBrokenLines(["m = 80 kg", "v = 5 m/s"]), ["m = 80 kg", "v = 5 m/s"])
    }

    func testReadingsAgreeWhenTheyShareTheirCharacters() {
        XCTAssertEqual(RecognizedMath.agreement(["3x^2 + 2x - 3 = 0"], ["3x²+2x-3=0"]), 1)
        XCTAssertGreaterThan(RecognizedMath.agreement(["2x = 4"], ["2×=4"]), 0.6)
        // An invented sheet shares almost nothing with what was written.
        XCTAssertLessThan(RecognizedMath.agreement(["v_0 = (1/2) * g * h", "h = (v_0^2) / (2 * g)", "# Chute libre"],
                                                   ["2x=4"]), 0.2)
    }

    func testHandwrittenProductsTakeTheirSigns() {
        let lines = RecognizedMath.fitting(["m = 80 kg", "1000 J = 0,5 m v^2", "V ="], to: "")
        XCTAssertEqual(lines, ["m = 80 kg", "1000 J = 0,5 * m * v^2", "v ="])
        let evaluation = NotebookEngine.evaluate(lines.joined(separator: "\n"))
        XCTAssertEqual(evaluation.lines[2].formattedValue, "−5 m·s⁻¹ ; 5 m·s⁻¹")
        // The names of the sheet count, even while another one is missing.
        XCTAssertEqual(RecognizedMath.fitting(["E = 0,5 m v²"], to: "m = 80 kg"), ["E = 0,5 * m * v²"])
        XCTAssertEqual(RecognizedMath.fitting(["P = 2 m g"], to: "m = 80 kg"), ["P = 2 * m * g"])
        XCTAssertEqual(RecognizedMath.fitting(["S = 3 A + 2 B ="], to: "A = 2 m²\nB = 3 m²"), ["S = 3 * A + 2 B ="])
    }

    /// By hand, a product has no signs at all.
    func testHandwrittenProductsWithoutSpaces() {
        XCTAssertEqual(RecognizedMath.fitting(["m = 2 kg", "h = 3 m", "E = mgh"], to: ""), ["m = 2 kg", "h = 3 m", "E = m * g * h"])
        XCTAssertEqual(RecognizedMath.fitting(["E = 1/2 mv²"], to: "m = 2 kg\nv = 3 m/s"), ["E = 1/2 * m * v²"])
        XCTAssertEqual(RecognizedMath.fitting(["E = 0,5 m gh"], to: "m = 2 kg\nh = 3 m"), ["E = 0,5 * m * g * h"])
        XCTAssertEqual(RecognizedMath.fitting(["P = mg"], to: "m = 2 kg"), ["P = m * g"])
        XCTAssertEqual(RecognizedMath.fitting(["E = mc²"], to: ""), ["E = m * c²"])
        XCTAssertEqual(RecognizedMath.fitting(["P = 1 bar", "V = 24 L", "n = 1 mol", "PV = nRT"], to: ""),
                       ["P = 1 bar", "V = 24 L", "n = 1 mol", "P * V = n * R * T"])
        XCTAssertEqual(RecognizedMath.fitting(["x = 5 mg"], to: "m = 2 kg"), ["x = 5 mg"])
    }

    func testASmallTwoReadAsAnotherCharacter() {
        let sheet = "m = 80 kg\nv = 5 m/s"
        for power in ["v'", "v’", "v2"] { XCTAssertEqual(RecognizedMath.fitting(["E = 0,5 m \(power)"], to: sheet), ["E = 0,5 * m * v²"]) }
        XCTAssertEqual(RecognizedMath.fitting(["m = 80 kg", "v = 5 m/s", "E = 0,5 m v'"], to: "d = 12 m"),
                       ["m = 80 kg", "v = 5 m/s", "E = 0,5 * m * v²"])
        XCTAssertEqual(RecognizedMath.fitting(["E = m * c2"], to: "m = 2 kg"), ["E = m * c²"])
        XCTAssertEqual(RecognizedMath.fitting(["V = a3"], to: "a = 2 cm"), ["V = a³"])
        // Names of the sheet or of the photo, and those that nothing explains.
        for lines in [["v2 = 3 m/s", "p = m * v2"], ["v' = 3 m/s", "p = m * v'"], ["p = m * x2"]] {
            XCTAssertEqual(RecognizedMath.fitting(lines, to: sheet), lines)
        }
    }

    func testPrimesReadInAPhoto() {
        XCTAssertEqual(RecognizedMath.normalized("OA´ = 3 cm"), "OA′ = 3 cm")
        XCTAssertEqual(RecognizedMath.fitting(["f' = 10 cm", "1/OA' - 1/OA = 1/f'"], to: "OA = -30 cm"),
                       ["f' = 10 cm", "1/OA' - 1/OA = 1/f'"])
    }

    func testMeasuresReadInAPhotoKeepTheirUnits() {
        for line in ["v = 5 m/s", "a = 9,81 m s⁻²", "d = 2 m", "V = 3 m³", "F = m * 9,81 m/s² =", "x = 5 m + 20 cm ="] {
            XCTAssertEqual(RecognizedMath.fitting([line], to: "m = 80 kg"), [line])
        }
        // A photo of the formulas that the sheet already holds.
        let photo = ["m = 80 kg", "v = 5 m/s", "E = 0,5 m v²"]
        XCTAssertEqual(RecognizedMath.fitting(photo, to: "m = 80 kg\nv = 5 m/s\nE = 0,5 * m * v² ="),
                       ["m = 80 kg", "v = 5 m/s", "E = 0,5 * m * v²"])
        XCTAssertEqual(RecognizedMath.fitting(["E ="], to: "m = 80 kg"), ["E ="])
    }

    func testBulletsAndUnitPowersAreSpelledForTheSheet() {
        XCTAssertEqual(RecognizedMath.normalized("F =m•a"), "F =m·a")
        XCTAssertEqual(RecognizedMath.normalized("a = 9,81 m/s2"), "a = 9,81 m/s²")
        XCTAssertEqual(RecognizedMath.normalized("V = 3 cm3"), "V = 3 cm³")
        // A variable that looks like a unit with a digit is left as written.
        XCTAssertEqual(RecognizedMath.normalized("m2 = 3 kg"), "m2 = 3 kg")
        XCTAssertEqual(RecognizedMath.normalized("x2 - 5x + 6 = 0"), "x2 - 5x + 6 = 0")
    }

    func testARequestTakesTheCaseOfTheNameUsedElsewhere() {
        XCTAssertEqual(RecognizedMath.harmonizingCase(["v = g * t", "V ="], declared: []), ["v = g * t", "v ="])
        XCTAssertEqual(RecognizedMath.harmonizingCase(["V ="], declared: ["v"]), ["v ="])
        // A name written in the same case elsewhere, or found nowhere else, stays.
        XCTAssertEqual(RecognizedMath.harmonizingCase(["U = R * I", "U ="], declared: []), ["U = R * I", "U ="])
        XCTAssertEqual(RecognizedMath.harmonizingCase(["V ="], declared: []), ["V ="])
    }

    func testANameKeepsOneCaseInAPhoto() {
        // Recognizers like a line to start with a capital.
        XCTAssertEqual(RecognizedMath.fitting(["m = 80 kg", "V=5 m/s", "E = 0,5 m v²"], to: "d = 12 m"),
                       ["m = 80 kg", "v=5 m/s", "E = 0,5 * m * v²"])
        XCTAssertEqual(RecognizedMath.fitting(["X = 4", "y = 2x + 3 ="], to: ""), ["x = 4", "y = 2x + 3 ="])
        XCTAssertEqual(RecognizedMath.fitting(["x = 4", "y = 2X + 3 ="], to: ""), ["x = 4", "y = 2x + 3 ="])
        XCTAssertEqual(RecognizedMath.fitting(["K = 200 N/m", "F = k * x ="], to: "x = 2 cm"), ["k = 200 N/m", "F = k * x ="])
        XCTAssertEqual(RecognizedMath.fitting(["V0 = 3 m/s", "v = v0 + g * t ="], to: "t = 2 s"), ["v0 = 3 m/s", "v = v0 + g * t ="])
        XCTAssertEqual(RecognizedMath.fitting(["f(X) = 3x + 2", "f(2) ="], to: ""), ["f(x) = 3x + 2", "f(2) ="])
        XCTAssertEqual(RecognizedMath.fitting(["f(x) = 3X + 2", "f(2) ="], to: ""), ["f(x) = 3x + 2", "f(2) ="])
        XCTAssertEqual(RecognizedMath.fitting(["V = 5 m/s", "K = 3 N/m", "X = 2 cm", "F = k * x", "E = 0,5 m v²", "P = m * v", "C = 3 µF",
                                               "q = c * u", "u = 12 V", "W = q * U", "s = 3 m²", "p = F / S"], to: "m = 80 kg"),
                       ["v = 5 m/s", "k = 3 N/m", "x = 2 cm", "F = k * x", "E = 0,5 * m * v²", "P = m * v", "c = 3 µF",
                        "q = c * u", "u = 12 V", "W = q * u", "s = 3 m²", "p = F / s"])
        XCTAssertEqual(RecognizedMath.fitting(["v = 5 m/s", "p = F / s"], to: "F = 3 N\nS = 3 m²"), ["v = 5 m/s", "p = F / S"])
        // The sheet decides.
        XCTAssertEqual(RecognizedMath.fitting(["E = 0,5 m V²"], to: "m = 80 kg\nv = 5 m/s"), ["E = 0,5 * m * v²"])
        XCTAssertEqual(RecognizedMath.fitting(["E = 0,5 m v²"], to: "m = 80 kg\nV = 5 m/s"), ["E = 0,5 * m * V²"])
        XCTAssertEqual(RecognizedMath.fitting(["V = 5 m/s"], to: "m = 80 kg\nE = 0,5 * m * v² ="), ["v = 5 m/s"])
        XCTAssertEqual(RecognizedMath.fitting(["E = m * C²"], to: "m = 2 kg"), ["E = m * c²"])
    }

    func testNamesThatMakeSenseKeepTheirCase() {
        for (lines, sheet) in [
            // A volume is no speed, even beside a name that changes.
            (["V = 10 m³", "E = 0,5 * m * v²"], "m = 80 kg"),
            (["P = 3 W", "p = 2 bar", "y = z + 1"], "t = 2 s"),
            (["v = 5 m/s", "V = 3 m³", "d = v * t =", "Q = V / t ="], "t = 2 s"),
            (["U = 12 V", "R = U / I ="], "v = 5 m/s\nI = 2 A"),
            (["a = 9,81 m s⁻²", "S = 5 m²", "p = F / S"], "P = 3 W"),
            (["C = 3 µF", "E = m * c²"], "m = 2 kg")
        ] {
            XCTAssertEqual(RecognizedMath.fitting(lines, to: sheet), lines)
        }
        XCTAssertEqual(RecognizedMath.fitting(["V = 10 m³", "E = 0,5 * m * v²", "X = 2", "y = 2x + 3 ="], to: "m = 80 kg"),
                       ["V = 10 m³", "E = 0,5 * m * v²", "x = 2", "y = 2x + 3 ="])
    }

    func testRecognizedLinesEvaluate() {
        let lines = RecognizedMath.lines(from: [fragment("3x2+2x-3=0", raised: [2]), fragment("x=", y: 0.7)])
        let evaluation = NotebookEngine.evaluate(lines.joined(separator: "\n"))
        XCTAssertEqual(evaluation.lines[1].formattedValue, "(−1 ± √10)/3 ≈ 0,720759 ; −1,38743")
    }
}
