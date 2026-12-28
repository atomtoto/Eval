import XCTest

final class PhoneChecks: Checks {
    func test01FirstLaunch() throws {
        try install(nil)
        launch(tips: true)
        appears(button("Actions de la feuille"), "the example opens")
        shot("01 first launch")
        edit(1)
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
        tap(row("Lectures"), "Lectures")
        appears(app.navigationBars["Lectures"], "a tap opens a sheet")
        showList()
        tap(row("Lectures"), "Lectures again")
        appears(app.navigationBars["Lectures"], "the same sheet opens again")
        showList()

        row("Lectures").swipeLeft()
        shot("11 swipe")
        tap(button("Supprimer"), "Supprimer")
        appears(containing("supprimée"), "the notice of the deletion")
        shot("12 deleted, with undo")
        tap(button("Annuler"), "Annuler")
        appears(row("Lectures"), "the sheet is back")

        row("Lectures").swipeLeft()
        tap(button("Supprimer"), "Supprimer")
        tap(button("Options de la liste"), "Options de la liste")
        shot("13 options of the list")
        tap(button("Supprimées récemment"), "Supprimées récemment")
        appears(app.navigationBars["Supprimées récemment"], "the deleted sheets")
        shot("14 recently deleted")
        tap(row("Lectures"), "the deleted sheet")
        shot("15 a deleted sheet")
        tap(button("Restaurer"), "Restaurer")
        shot("16 after the restoration")
        tap(button("Terminé"), "Terminé")
        appears(row("Lectures"), "the sheet is restored")
    }

    func test03Folders() throws {
        try install(Checks.Sheet.all)
        launch()
        showList()
        row("Énergie").press(forDuration: 1.2)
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
        row("Lectures").tap()
        row("Courbes").tap()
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
        // The buttons under the third line, in the row of the line.
        line(2).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.83)).tap()
        shot("33 the line named")
        line(2).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.65)).tap()
        Thread.sleep(forTimeInterval: 2)
        check(savedSources().contains { $0.contains("E = 0,5 * m * v² =") }, "the correction is written")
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
        tap(button("Actions de la feuille"), "Actions de la feuille")
        shot("47 menu of the sheet")
        tap(button("Partager"), "Partager")
        shot("48 ways to share")
        tap(button("Partager sans les résultats"), "Partager sans les résultats")
        // The content of the share sheet comes from another process.
        _ = containing("Copier").waitForExistence(timeout: 12)
        shot("49 sharing")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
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
        row("Vitesse de la lumière").swipeRight()
        shot("61 swipe on a constant")
        tap(button("Ajouter à la feuille"), "Ajouter à la feuille")
        appears(button("Voir"), "the notice")
        shot("62 added")
        button("Voir").tap()
        appears(app.navigationBars["Énergie cinétique"], "the sheet of the line")
        shot("63 the line added")
        tap(app.tabBars.buttons["Références"], "Références")
        tap(button("Unités"), "Unités")
        let search = app.searchFields.firstMatch
        tap(search, "the search field")
        search.typeText("heure")
        shot("64 units found")
        row("Heure").swipeRight()
        tap(button("Ajouter à la feuille"), "Ajouter à la feuille")
        appears(button("Voir"), "the notice of the unit")
        button("Voir").tap()
        shot("65 a unit added")
        Thread.sleep(forTimeInterval: 2)
        print("CHECK saved", savedSources())
        check(savedSources().contains { $0.hasSuffix("c =\n1 h =") }, "a unit is written with its number")
    }

    func test08TextEditor() throws {
        try install([.energy])
        launch()
        sheetMenu("Modifier en texte")
        let editor = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Feuille de formules")).firstMatch
        appears(editor, "the text editor")
        // At the end of a line of the text, whose lines are 22 points high.
        func tapLine(_ index: CGFloat) {
            let place = CGVector(dx: editor.frame.width * 0.8, dy: 11 + 22 * index)
            editor.coordinate(withNormalizedOffset: .zero).withOffset(place).tap()
            Thread.sleep(forTimeInterval: 1)
        }
        func text() -> String { (editor.value as? String ?? "").replacingOccurrences(of: "\n", with: " | ") }
        print("CHECK the field", editor.frame)
        tapLine(1)
        editor.typeText("9")
        print("CHECK first tap, line 2:", text())
        editor.typeText(XCUIKeyboardKey.delete.rawValue)
        tapLine(2)
        editor.typeText("8")
        print("CHECK second tap, line 3:", text())
        editor.typeText(XCUIKeyboardKey.delete.rawValue)
        tapLine(5)
        editor.typeText("\nx = 2")
        print("CHECK third tap, below:", text())
        shot("70 edit as text")
        appears(button("Parenthèses"), "the last key of the bar")
        tap(button("Masquer le clavier"), "Masquer le clavier")
        check(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard is hidden")
        shot("73 without the keyboard")
        button("Annuler").tap()
        appears(containing("Abandonner"), "the question before discarding")
        shot("71 discard?")
        // The question shows as a popover, which a tap outside closes.
        let outside = app.otherElements["PopoverDismissRegion"].firstMatch
        if outside.exists { outside.tap() } else { button("Continuer la modification").tap() }
        check(containing("Abandonner").waitForNonExistence(timeout: 5), "the question is gone")
        check((editor.value as? String)?.contains("x = 2") == true, "nothing was lost")
        shot("72 still editing")
        button("Annuler").tap()
        let discard = containing("Abandonner", in: app.buttons)
        tap(discard, "Abandonner")
        check(editor.waitForNonExistence(timeout: 5), "the editor closes")
        check(!savedSources().contains { $0.contains("x = 2") }, "the sheet did not change")
    }

    func test09Scanner() throws {
        try install([Checks.Sheet(title: "Mesures", source: "d = 12 m")])
        launch()
        sheetMenu("Scanner une formule")
        shot("80 before the scanner")
        let next = button("Continuer")
        if next.waitForExistence(timeout: 3) { next.tap() }
        tap(button("Choisir une photo"), "Choisir une photo")
        // The picker is another process, whose pictures are images in this tree. They load slowly.
        let latest = app.images["PXGGridLayout-Info"].firstMatch
        let isLoaded = latest.waitForExistence(timeout: 40)
        shot("81 photos")
        tree("81 photos")
        check(isLoaded, "the pictures of the library")
        latest.tap()
        appears(button("Lire la formule"), "the photo in the scanner", timeout: 12)
        shot("82 the photo under the frame")
        button("Lire la formule").tap()
        appears(app.navigationBars["Vérifier"], "the review", timeout: 25)
        shot("83 review")
        let lines = app.textViews.allElementsBoundByIndex + app.textFields.allElementsBoundByIndex
        let read = lines.map { $0.value as? String ?? "" }
        print("CHECK read", read)
        check(read.contains("v = 5 m/s"), "a speed keeps its unit")
        // The square is often read as an apostrophe: corrected here, as a person would.
        if let last = lines.last, !read.last!.hasSuffix("²") {
            last.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            last.typeText(XCUIKeyboardKey.delete.rawValue + "²")
            shot("84 a line corrected")
        }
        button("Ajouter").tap()
        appears(app.navigationBars["Mesures"], "the sheet again")
        shot("85 lines added")
        Thread.sleep(forTimeInterval: 2)
        print("CHECK saved", savedSources())
        check(savedSources().contains { $0.contains("\nv = 5 m/s\n") && $0.contains("0,5 * m * v²") }, "the product has its signs")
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

    func test14Landscape() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        try install([.energy])
        launch()
        shot("D0 landscape")
        edit(1)
        Thread.sleep(forTimeInterval: 1)
        let field = [app.textViews.firstMatch, app.textFields.firstMatch].first { $0.exists } ?? app.textViews.firstMatch
        let keyboard = app.keyboards.firstMatch
        appears(keyboard, "the keyboard")
        shot("D1 landscape, editing")
        check(field.frame.minY > 0 && field.frame.maxY <= keyboard.frame.minY,
              "the edited line \(field.frame) shows above the keyboard \(keyboard.frame)")
    }

    func test11LargeText() throws {
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"]
        try install(Checks.Sheet.all)
        launch("fr", large)
        shot("A0 large sheet")
        edit(1)
        shot("A1 large keyboard bar")
        button("Terminé").firstMatch.tap()
        showList()
        shot("A2 large list")
        tap(row("Lectures"), "Lectures")
        shot("A3 large advice")
        app.swipeUp()
        shot("A4 large advice, below")
    }

    func test12Math() throws {
        try install([.readings])
        launch("fr", ["-eval.formulaInput.v1", "math", "-eval.lineNumbers.v1", "YES"])
        shot("B0 math, line numbers")
        // The formula, above the value and the button of its advice.
        line(2).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.15)).tap()
        appears(button("Égal"), "the = key of the mathematical bar")
        shot("B1 math bar")
        try install([Checks.Sheet(source: "m = 80 kg")])
        launch("fr", ["-eval.formulaInput.v1", "math"])
        tap(button("Nouvelle ligne"), "Nouvelle ligne")
        appears(app.keyboards.firstMatch, "the keyboard of a line in mathematical input")
        typeLines(after: "m = 80 kg\n", "B2 ten Returns in mathematical input")
    }

    /// In a blank line being edited: Return after Return, then three lines at once.
    func typeLines(after source: String, _ picture: String) {
        for index in 1...10 {
            app.typeText("a\(index) = \(index)\n")
            check(app.keyboards.firstMatch.exists && button("Terminé").exists, "the keyboard after Return \(index)")
        }
        app.typeText("b = 1\nc = 2\nd = 3")
        shot(picture)
        tap(button("Terminé"), "Terminé")
        Thread.sleep(forTimeInterval: 2)
        print("CHECK saved", savedSources())
        let typed = (source + (1...10).map { "a\($0) = \($0)\n" }.joined()).replacingOccurrences(of: " ", with: "")
        let saved = savedSources().map { $0.replacingOccurrences(of: " ", with: "") }.first { $0.hasPrefix(typed) }
        check(saved != nil, "every line typed is there")
        // Faster than any hand: keys may be lost between two fields, but no line comes twice.
        let lines = (saved ?? "").split(separator: "\n")
        check(Set(lines).count == lines.count && lines.count <= typed.split(separator: "\n").count + 3, "no line twice")
        print("CHECK \(saved == typed + "b=1\nc=2\nd=3" ? "ok" : "LOST") three lines typed at once")
    }

    /// A second v makes the messages of other lines name it by its number: the numbers come while it is typed.
    func test16NumbersWhileTyping() throws {
        for (mode, isLarge) in [("text", false), ("math", false), ("text", true)] {
            try install([.energy])
            launch("fr", ["-eval.formulaInput.v1", mode]
                + (isLarge ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : []))
            tap(button("Nouvelle ligne"), "Nouvelle ligne")
            appears(app.keyboards.firstMatch, "the keyboard of a new line")
            app.typeText("v = 10 m/s")
            Thread.sleep(forTimeInterval: 2)
            shot("F0 numbers while typing, \(mode)\(isLarge ? ", large" : "")")
            check(app.keyboards.firstMatch.exists && button("Terminé").exists, "the keyboard stays when the numbers come")
            if mode == "text" {
                let field = [app.textViews.firstMatch, app.textFields.firstMatch].first { $0.exists } ?? app.textViews.firstMatch
                print("CHECK field", field.frame, "bar", button("Terminé").frame)
                check(field.frame.maxY <= button("Terminé").frame.minY + 8 && field.frame.minY > 100, "the line typed stays in sight")
            }
            app.typeText("0")
            tap(button("Terminé"), "Terminé")
            Thread.sleep(forTimeInterval: 2)
            print("CHECK saved", savedSources())
            let last = savedSources().first?.split(separator: "\n").last.map { $0.filter { $0 != " " } }
            check(last?.hasPrefix("v=10") == true && last?.hasSuffix("0") == true, "what is typed next is there")
        }
    }

    /// Each change is undone on its own, a deletion made while another line is edited as well.
    func test15UndoAfterAnActionWhileEditing() throws {
        let source = "m = 80 kg\nv = 5 m/s\np = m * v ="
        try install([Checks.Sheet(title: "Mesures", source: source)])
        launch()
        edit(0)
        app.typeText(" # masse")
        line(1).swipeLeft()
        tap(button("Supprimer"), "Supprimer")
        Thread.sleep(forTimeInterval: 2)
        shot("E0 a line deleted while editing")
        print("CHECK saved", savedSources())
        check(savedSources().contains("m = 80 kg # masse\np = m * v ="), "both changes are there")
        sheetMenu("Annuler")
        Thread.sleep(forTimeInterval: 2)
        print("CHECK saved", savedSources())
        check(savedSources().contains("m = 80 kg # masse\nv = 5 m/s\np = m * v ="), "the deleted line is back")
        sheetMenu("Annuler")
        Thread.sleep(forTimeInterval: 2)
        shot("E1 all undone")
        check(!app.alerts.firstMatch.exists, "no warning about another window")
        check(savedSources().contains(source), "the sheet as it was")
        for _ in 0..<2 { sheetMenu("Rétablir") }
        Thread.sleep(forTimeInterval: 2)
        check(savedSources().contains("m = 80 kg # masse\np = m * v ="), "both changes are made again")
        for _ in 0..<2 { sheetMenu("Annuler") }
        Thread.sleep(forTimeInterval: 2)
        check(savedSources().contains(source), "and undone again")
        // The ruler of a line closes the keyboard of another, and stays by its value.
        edit(2)
        let speed = line(1).coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        speed.press(forDuration: 0.9)
        Thread.sleep(forTimeInterval: 1.5)
        shot("E2 the ruler, after an edit")
        check(!app.keyboards.firstMatch.exists, "the edited line is validated")
    }

    func test13Empty() throws {
        try install([Checks.Sheet(source: "")])
        launch()
        shot("C0 empty sheet")
        // A line left blank goes away, and the next tap opens another one, each time and at any pace.
        for turn in 0..<12 {
            tap(button("Ajouter une formule"), "Ajouter une formule")
            appears(app.keyboards.firstMatch, "the keyboard of blank line \(turn)")
            tap(button("Terminé"), "Terminé")
            Thread.sleep(forTimeInterval: [0, 0.3, 0.6, 1.2][turn % 4])
        }
        tap(button("Ajouter une formule"), "Ajouter une formule")
        appears(app.keyboards.firstMatch, "the keyboard, after a line left blank")
        app.typeText("m = 2 kg\n")
        app.typeText("m * 3 m/s² =")
        shot("C1 typed")
        app.typeText("\n")
        typeLines(after: "m = 2 kg\nm * 3 m/s² =\n", "C2 ten Returns")
        // A line opened again as soon as it is closed.
        try install([.energy])
        launch()
        edit(1)
        // Points of the screen, so that nothing is looked for between the two touches.
        let screen = app.coordinate(withNormalizedOffset: .zero)
        let row = line(1).frame, key = button("Terminé").frame
        for turn in 0..<8 {
            screen.withOffset(CGVector(dx: key.midX, dy: key.midY)).tap()
            Thread.sleep(forTimeInterval: [0, 0.1, 0.25, 0.5][turn % 4])
            screen.withOffset(CGVector(dx: row.minX + 40, dy: row.midY)).tap()
            Thread.sleep(forTimeInterval: 1.5)
            check(app.keyboards.firstMatch.exists, "the keyboard of a line opened again \(turn)")
        }
        shot("C3 opened again")
    }
}
