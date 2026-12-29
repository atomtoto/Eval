import XCTest

final class PadChecks: Checks {
    func test01Launch() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        try install(Checks.Sheet.all)
        launch()
        shot("P0 launch")
        let sidebar = app.navigationBars.buttons.element(boundBy: 0)
        sidebar.tap()
        shot("P1 list beside the sheet")
        tap(row("Lectures"), "Lectures")
        appears(app.navigationBars["Lectures"], "a tap opens a sheet")
        shot("P2 another sheet")
        row("Courbes").press(forDuration: 1.2)
        shot("P3 menu of a sheet")
    }

    func test02Portrait() throws {
        XCUIDevice.shared.orientation = .portrait
        try install([.curves])
        launch()
        shot("P4 portrait")
        line(2).press(forDuration: 1.2)
        tap(starting("Tracer en fonction de", in: app.buttons), "Tracer")
        let choice = button("t")
        if choice.waitForExistence(timeout: 2) { choice.tap() }
        Thread.sleep(forTimeInterval: 2)
        shot("P5 plot")
    }

    func test03Selecting() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        try install(Checks.Sheet.all)
        launch()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap(button("Options de la liste"), "Options de la liste")
        tap(button("Sélectionner des feuilles"), "Sélectionner des feuilles")
        shot("P6 selecting")
        row("Courbes").tap()
        shot("P7 one chosen")
    }

    func test04References() throws {
        XCUIDevice.shared.orientation = .portrait
        try install([.energy])
        launch()
        button("Références").tap()
        appears(app.searchFields.firstMatch, "the search field of the constants")
        shot("P8 references")
        tap(button("Unités"), "Unités")
        appears(app.searchFields.firstMatch, "the search field of the units")
        shot("P9 units")
    }
}
