import XCTest

/// Drives the app on a simulator, with sheets written in its folder first, and keeps a
/// screenshot of each step. `EVAL_DATA` is the path of the app's data container.
class Checks: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "atom.Eval")

    struct Sheet {
        var title: String?
        var folder: String?
        var source: String
        var daysAgo = 0.0
    }

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Launching

    var sheetFolder: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["EVAL_DATA"] ?? "/")
            .appendingPathComponent("Library/Application Support/Sheets", isDirectory: true)
    }

    /// Replaces the sheets of the app. Nil leaves a new installation.
    func install(_ sheets: [Sheet]?) throws {
        app.terminate()
        let files = FileManager.default
        try? files.removeItem(at: sheetFolder)
        guard let sheets else { return }
        try files.createDirectory(at: sheetFolder, withIntermediateDirectories: true)
        for sheet in sheets {
            let id = UUID().uuidString
            let date = Date.timeIntervalSinceReferenceDate - sheet.daysAgo * 86_400
            var record: [String: Any] = ["id": id, "source": sheet.source, "createdAt": date - 60, "modifiedAt": date,
                                         "schemaVersion": 2, "automaticTitleAttempted": true]
            record["customTitle"] = sheet.title
            record["folder"] = sheet.folder
            try JSONSerialization.data(withJSONObject: record).write(to: sheetFolder.appendingPathComponent("\(id).json"))
        }
    }

    /// The text of the sheets as they are on disk.
    func savedSources() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: sheetFolder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            guard let data = try? Data(contentsOf: file),
                  let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return record["source"] as? String
        }
    }

    func launch(_ language: String = "fr", _ arguments: [String] = [], tips: Bool = false) {
        let region = ["fr": "fr_FR", "en": "en_US", "es": "es_ES"][language] ?? language
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", region,
                               "-com.apple.TipKit.\(tips ? "ShowAllTips" : "HideAllTips")", "1"] + arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
    }

    // MARK: Looking

    func shot(_ name: String) {
        // Animations end first.
        Thread.sleep(forTimeInterval: 0.8)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        print("CHECK shot \(name)")
    }

    /// Keeps the tree of the screen, to find why an element is missing.
    func tree(_ name: String) {
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = name + ".tree"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func check(_ condition: Bool, _ what: String) {
        print("CHECK \(condition ? "ok" : "FAILED") \(what)")
        if !condition {
            shot("FAILED \(what)")
            tree("FAILED \(what)")
            XCTFail(what)
        }
    }

    func appears(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 8) {
        check(element.waitForExistence(timeout: timeout), what)
    }

    // MARK: Acting

    func tap(_ element: XCUIElement, _ what: String) {
        appears(element, "« \(what) » is there")
        element.tap()
    }

    func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }

    /// The row of a list that shows a text: its label is on an element inside the cell.
    func row(_ text: String) -> XCUIElement {
        app.cells.containing(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    /// An element whose label begins with a text.
    func starting(_ text: String, in query: XCUIElementQuery? = nil) -> XCUIElement {
        (query ?? app.descendants(matching: .any)).matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    func containing(_ text: String, in query: XCUIElementQuery? = nil) -> XCUIElement {
        (query ?? app.descendants(matching: .any)).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// From a sheet to the list, on iPhone.
    func showList() {
        let bar = app.navigationBars.firstMatch
        tap(bar.buttons.element(boundBy: 0), "Back")
        appears(button("Options de la liste"), "the list of sheets")
    }

    func sheetMenu(_ item: String) {
        tap(button("Actions de la feuille"), "Actions de la feuille")
        tap(button(item), item)
        // The simulator loses a touch now and then: the menu is still there.
        Thread.sleep(forTimeInterval: 1.5)
        if button("Réorganiser").exists, button(item).isHittable {
            print("CHECK again « \(item) »")
            button(item).tap()
        }
    }

    /// Opens a line for editing. The simulator loses a touch now and then: the line is touched again.
    func edit(_ index: Int) {
        // The start of the formula: its value opens a menu.
        let start = line(index).coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        start.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 6) {
            print("CHECK again line \(index)")
            start.tap()
        }
        appears(app.keyboards.firstMatch, "the keyboard")
    }

    /// The row of a line of the open sheet.
    func line(_ index: Int) -> XCUIElement { app.cells.element(boundBy: index) }
}

extension Checks.Sheet {
    static let energy = Checks.Sheet(title: "Énergie cinétique", source: "m = 80 kg\nv = 5 m/s\nE = 0,5 * m * v² =\np = m * v =")
    static let readings = Checks.Sheet(title: "Lectures", source: """
        m = 80 kg
        v = 5 m/s
        E = 0,5 m v² =
        theta = 30
        sin(theta) =
        a = 200 + 10 % =
        b = m * vitesse =
        c = v + m =
        F = m * a2 =
        """, daysAgo: 1)
    static let curves = Checks.Sheet(title: "Courbes", source: """
        v0 = 12 m/s
        t = 0,8 s
        h = v0 * t - 0,5 * g * t² =
        h2 = v0 * t =
        h3 = 0,5 * g * t² =
        f(x) = x² - 2x
        g2(x) = 3x + 1
        """, daysAgo: 2)
    static let physics = Checks.Sheet(title: "Gaz parfait", folder: "Physique", source: "P = 100000 Pa\nV = 24 L\nn = 1 mol\nP * V = n * R * T\nT =", daysAgo: 3)
    static let notes = Checks.Sheet(source: "# Trajet\nd = 120 km\nt = 1 h 30 min\nd / t → km/h", daysAgo: 40)
    static let all = [energy, readings, curves, physics, notes]
}
