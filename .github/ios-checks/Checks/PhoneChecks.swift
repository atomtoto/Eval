import XCTest

final class PhoneChecks: Checks {
    func test01FirstLaunch() throws {
        try install(nil)
        launch(tips: true)
        appears(button("Actions de la feuille"), "the example opens")
        shot("01 first launch")
        line(1).tap()
        appears(button("Égal"), "the = key is in the bar")
        shot("02 keyboard bar")
        button("Terminé").firstMatch.tap()
        app.swipeUp()
        shot("03 end of the example")
    }

    func test02ListOpensAndDeletes() throws {
        try install(Checks.Sheet.all)
        launch()
        appears(app.navigationBars["Énergie cinétique"], "the latest sheet opens")
        showList()
        shot("10 list")
        tap(starting("Lectures", in: app.cells), "Lectures")
        appears(app.navigationBars["Lectures"], "a tap opens a sheet")
        showList()
        tap(starting("Lectures", in: app.cells), "Lectures again")
        appears(app.navigationBars["Lectures"], "the same sheet opens again")
        showList()

        let row = starting("Lectures", in: app.cells)
        row.swipeLeft()
        shot("11 swipe")
        tap(button("Supprimer"), "Supprimer")
        appears(containing("supprimée"), "the notice of the deletion")
        shot("12 deleted, with undo")
        tap(button("Annuler"), "Annuler")
        appears(starting("Lectures", in: app.cells), "the sheet is back")

        starting("Lectures", in: app.cells).swipeLeft()
        tap(button("Supprimer"), "Supprimer")
        tap(button("Options de la liste"), "Options de la liste")
        shot("13 options of the list")
        tap(button("Supprimées récemment"), "Supprimées récemment")
        appears(app.navigationBars["Supprimées récemment"], "the deleted sheets")
        shot("14 recently deleted")
        tap(starting("Lectures", in: app.cells), "the deleted sheet")
        shot("15 a deleted sheet")
        tap(button("Restaurer"), "Restaurer")
        shot("16 after the restoration")
        tap(button("Terminé"), "Terminé")
        appears(starting("Lectures", in: app.cells), "the sheet is restored")
    }

    func test03Folders() throws {
        try install(Checks.Sheet.all)
        launch()
        showList()
        starting("Énergie", in: app.cells).press(forDuration: 1.2)
        shot("20 menu of a sheet")
        tap(button("Déplacer"), "Déplacer")
        shot("21 folders")
        tap(button("Nouveau dossier…"), "Nouveau dossier…")
        let field = app.alerts.textFields.firstMatch
        appears(field, "the name of the folder")
        field.typeText("Mécanique")
        shot("22 naming a folder")
        app.alerts.buttons.element(boundBy: 1).tap()
        appears(containing("Mécanique"), "the folder is in the list")
        shot("23 folders in the list")
        tap(button("Options de la liste"), "Options de la liste")
        tap(button("Sélectionner des feuilles"), "Sélectionner des feuilles")
        starting("Lectures", in: app.cells).tap()
        starting("Courbes", in: app.cells).tap()
        shot("24 selecting")
        tap(button("Supprimer"), "Supprimer")
        appears(containing("2 feuilles supprimées"), "two sheets are deleted")
        shot("25 two sheets deleted")
    }

    func test04Readings() throws {
        try install([.readings])
        launch()
        appears(app.navigationBars["Lectures"], "the sheet")
        shot("30 advice")
        app.swipeUp()
        shot("31 advice, below")
        app.swipeUp()
        shot("32 advice, end")
        app.swipeDown(); app.swipeDown()
        // The button under the third line, in the row of the line.
        let row = line(2)
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.86)).tap()
        shot("33 corrected")
        line(2).tap()
        shot("34 editing a line with a value")
    }

    func test05Plot() throws {
        try install([.curves])
        launch()
        appears(app.navigationBars["Courbes"], "the sheet")
        line(2).press(forDuration: 1.2)
        shot("40 menu of a line")
        tap(starting("Tracer en fonction de", in: app.buttons), "Tracer")
        let choice = button("t")
        if choice.waitForExistence(timeout: 2) { shot("41 variables"); choice.tap() }
        appears(button("Zoom avant"), "the plot")
        Thread.sleep(forTimeInterval: 1.5)
        shot("42 plot")
        button("Zoom avant").tap()
        Thread.sleep(forTimeInterval: 1)
        shot("43 zoomed")
        button("Rétablir l’intervalle").tap()
        app.swipeUp()
        for name in ["h2", "h3"] {
            let toggle = app.switches[name].firstMatch
            appears(toggle, "the switch of \(name)")
            toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        }
        shot("44 other curves")
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1)
        shot("45 three curves")
        button("Terminé").tap()
        line(5).press(forDuration: 1.2)
        tap(starting("Tracer", in: app.buttons), "Tracer la fonction")
        appears(button("Zoom avant"), "the plot of a function")
        Thread.sleep(forTimeInterval: 1.5)
        shot("46 plot of a function")
    }

    func test06Help() throws {
        try install([.energy])
        launch()
        sheetMenu("Aide")
        appears(app.navigationBars["Utiliser Eval"], "the help")
        shot("50 help")
        tap(starting("Avertissements", in: app.buttons), "Avertissements et corrections")
        shot("51 topic")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let search = app.searchFields.firstMatch
        tap(search, "the search field")
        search.typeText("degrés")
        shot("52 search")
        search.typeText("zzz")
        shot("53 nothing found")
    }

    func test07References() throws {
        try install([.energy])
        launch()
        tap(app.tabBars.buttons["Références"], "Références")
        shot("60 references")
        app.cells.element(boundBy: 0).swipeRight()
        shot("61 swipe on a constant")
        tap(button("Ajouter à la feuille"), "Ajouter à la feuille")
        appears(button("Voir"), "the notice")
        shot("62 added")
        button("Voir").tap()
        appears(app.navigationBars["Énergie cinétique"], "the sheet of the line")
        shot("63 the line added")
    }

    func test08TextEditor() throws {
        try install([.energy])
        launch()
        sheetMenu("Modifier en texte")
        let editor = app.textViews.firstMatch
        appears(editor, "the text editor")
        editor.tap()
        editor.typeText("\nx = 2")
        shot("70 edit as text")
        button("Annuler").tap()
        appears(containing("Abandonner"), "the question before discarding")
        shot("71 discard?")
        tap(button("Continuer la modification"), "Continuer la modification")
        shot("72 still editing")
    }

    func test09Scanner() throws {
        try install([.energy])
        launch()
        sheetMenu("Scanner une formule")
        shot("80 before the scanner")
        let next = button("Continuer")
        if next.waitForExistence(timeout: 3) { next.tap() }
        tap(button("Choisir une photo"), "Choisir une photo")
        Thread.sleep(forTimeInterval: 3)
        shot("81 photos")
        // The picker is another process, whose pictures are images in this tree.
        let pictures = app.scrollViews.images.allElementsBoundByIndex + app.images.allElementsBoundByIndex
        print("CHECK pictures", pictures.count)
        tree("81 photos")
        let latest = app.images.matching(NSPredicate(format: "label CONTAINS[c] 'photo'")).firstMatch
        if latest.waitForExistence(timeout: 5) { latest.tap() } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.42)).tap()
        }
        appears(button("Lire la formule"), "the photo in the scanner", timeout: 12)
        shot("82 the photo under the frame")
        button("Lire la formule").tap()
        appears(app.navigationBars["Vérifier la lecture"], "the review", timeout: 25)
        shot("83 review")
        button("Ajouter").tap()
        appears(app.navigationBars["Énergie cinétique"], "the sheet again")
        shot("84 lines added")
    }

    func test10Languages() throws {
        try install(Checks.Sheet.all)
        launch("en")
        shot("90 en sheet")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap(button("List Options"), "List Options")
        shot("91 en list")
        tap(button("Recently Deleted"), "Recently Deleted")
        shot("92 en recently deleted")
        try install([.readings])
        launch("es")
        shot("93 es sheet")
        tap(button("Acciones de la hoja"), "Acciones de la hoja")
        shot("94 es menu")
        tap(button("Ayuda"), "Ayuda")
        shot("95 es help")
    }

    func test11LargeText() throws {
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"]
        try install(Checks.Sheet.all)
        launch("fr", large)
        shot("A0 large sheet")
        line(1).tap()
        shot("A1 large keyboard bar")
        button("Terminé").firstMatch.tap()
        showList()
        shot("A2 large list")
        tap(starting("Lectures", in: app.cells), "Lectures")
        shot("A3 large advice")
        app.swipeUp()
        shot("A4 large advice, below")
    }

    func test12Math() throws {
        try install([.readings])
        launch("fr", ["-eval.formulaInput.v1", "math", "-eval.lineNumbers.v1", "YES"])
        shot("B0 math, line numbers")
        line(2).tap()
        appears(button("Égal"), "the = key of the mathematical bar")
        shot("B1 math bar")
    }

    func test13Empty() throws {
        try install([Checks.Sheet(source: "")])
        launch()
        shot("C0 empty sheet")
        tap(button("Ajouter une formule"), "Ajouter une formule")
        app.typeText("m = 2 kg\n")
        app.typeText("m * 3 m/s² =")
        shot("C1 typed")
    }
}
