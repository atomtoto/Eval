import EvalCore
import SwiftUI

/// One sheet, on a single page: its lines, each with the value it asks for,
/// then the constants and unit symbols the sheet relies on. A line is edited
/// where it is; a last row adds a line, as in Reminders.
struct NotebookView: View {
    @Bindable var notebook: NotebookStore
    /// Shows another sheet in this window, such as a copy or a new example.
    let open: (UUID) -> Void
    @Environment(SheetLibrary.self) private var library
    @AppStorage(FormulaInputMode.storageKey) private var inputMode = FormulaInputMode.text
    @Environment(\.undoManager) private var undoManager
    @Environment(\.colorScheme) private var colorScheme
    /// The line whose field has the keyboard.
    @FocusState private var focusedLineID: UUID?
    /// The line edited in place, from the moment it is touched to the loss of its focus.
    @State private var editing: NotebookStore.LineEditingSession?
    /// The editing whose field has got the keyboard: before, a loss of the focus is only a request refused.
    @State private var settledSessionID: UUID?
    /// The line that the last Return has ended, whose field keeps the keyboard until the one of the new line has it.
    @State private var splitLine: SplitLine?
    @State private var textSelection = FormulaSelectionState()
    /// How the bar reaches the mathematical editor of the edited line.
    @State private var mathKeys = MathKeyHandler()
    @State private var editMode = EditMode.inactive
    @State private var showsHelp = false
    @State private var showsSettings = false
    @State private var showsTextEditor = false
    @State private var showsReferences = false
    @State private var showsScanner = false
    @State private var showsReadingWarning = false
    /// Set when the warning before the scanner was accepted: the scanner opens once it is gone.
    @State private var opensScannerAfterWarning = false
    /// The line edited when the scanner was opened from the keyboard bar: the lines read go below it.
    @State private var scanAnchor: ScanAnchor?
    @State private var scannedLines: [String] = []
    @AppStorage(ReadingWarningSetting.storageKey) private var hidesReadingWarning = false
    @State private var plotRequest: PlotRequest?
    @State private var showsClearConfirmation = false
    @State private var showsUndoRefusal = false
    @State private var renaming: SheetRecord?
    /// The list of an emptied sheet is another one: else the field of its last line, hidden but
    /// still there, may take the keyboard from the next line.
    @State private var listID = 0
    @State private var canUndo = false
    @State private var canRedo = false

    private var isEmpty: Bool {
        notebook.formulaLines.isEmpty
    }

    /// The row « Nouvelle ligne » stands in for a blank last line being edited,
    /// whose field shows the same placeholder in the same place.
    private var showsNewLineRow: Bool {
        guard !editMode.isEditing else { return false }
        guard let editing, let last = notebook.formulaLines.last, last.id == editing.lineID else { return true }
        return !last.entry.source.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let issue = notebook.sheetIssue {
                    Section {
                        Label(issue, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                }
                if !isEmpty {
                    sheetSection
                    constantsSection
                    symbolUnitsSection
                }
            }
            .id(listID)
            .onChange(of: isEmpty) { if isEmpty { listID += 1 } }
            .warmPage()
            .environment(\.editMode, $editMode)
            .scrollDismissesKeyboard(.interactively)
            // The keyboard bar of the edited line floats above the keyboard, which the list keeps avoiding.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if editing != nil {
                    LineKeyboardBar(mode: inputMode, keyboard: lineKeyboard)
                }
            }
            .animation(.snappy, value: editing != nil)
            .overlay {
                if isEmpty { emptyState }
            }
            .onChange(of: notebook.activeRulerLineID) { _, ruler in
                if ruler != nil { RulerTip().invalidate(reason: .actionPerformed) }
            }
            .onChange(of: notebook.revealRequest) { _, request in
                guard let request else { return }
                withAnimation { proxy.scrollTo(request.lineID, anchor: .center) }
            }
            .task {
                // A sheet opened for one of its lines shows it, once the list is there.
                guard let request = notebook.revealRequest, request.isRecent else { return }
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                withAnimation { proxy.scrollTo(request.lineID, anchor: .center) }
            }
            .task(id: editing?.id) { await giveKeyboard(scrollingWith: proxy) }
            // Once the keyboard is up, the edited line moves into view above it.
            .task(id: focusedLineID) { await showEditedLine(scrollingWith: proxy, after: .milliseconds(350)) }
            // The errors that come under other lines while it is typed push it down: it comes back.
            .task(id: notebook.messagesRevision) { await showEditedLine(scrollingWith: proxy, after: .milliseconds(100)) }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarTitleMenu {
            Button("Renommer", systemImage: "character.cursor.ibeam") { renaming = notebook.record }
            Button("Dupliquer", systemImage: "plus.square.on.square") {
                if let copy = library.duplicateSheet(id: notebook.id) { open(copy) }
            }
            ShareLink(item: notebook.sharedText(includingResults: true),
                      subject: Text("Feuille Eval"),
                      preview: SharePreview("Feuille Eval", image: Image(systemName: "function"))) {
                Label("Partager la feuille", systemImage: "square.and.arrow.up")
            }
        }
        .toolbar { toolbarContent }
        .environment(\.editMode, $editMode)
        .environment(\.sheetNames, notebook.names)
        .focusedSceneValue(\.notebookActions, commandActions)
        .sheet(isPresented: $showsHelp) { HelpView() }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .sheet(isPresented: $showsTextEditor) { TextSheetEditor(notebook: notebook, undoManager: undoManager) }
        .sheet(isPresented: $showsReferences, onDismiss: {
            // The line keeps its session while the catalog is open: it gets the keyboard back.
            if let editing { focusedLineID = editing.lineID }
        }) {
            ReferencePickerView(names: notebook.names) { snippet in insertIntoLine(snippet) }
        }
        .sheet(item: $plotRequest) { request in
            PlotView(notebook: notebook, request: request, undoManager: undoManager)
        }
        .sheet(isPresented: $showsReadingWarning, onDismiss: {
            if opensScannerAfterWarning {
                opensScannerAfterWarning = false
                showsScanner = true
            } else {
                finishScanBelowLine()
            }
        }) {
            ReadingWarningView(reason: FormulaRecognizer.unavailabilityReason) { opensScannerAfterWarning = true }
        }
        .fullScreenCover(isPresented: $showsScanner, onDismiss: finishScanBelowLine) {
            if #available(iOS 18, *) {
                FormulaScannerView(sheet: notebook.source,
                                   destination: scanAnchor == nil ? .endOfSheet : .belowLine,
                                   appearance: colorScheme) { lines in
                    // Below a line, once the scanner is gone, so that the new line gets the keyboard.
                    if scanAnchor != nil {
                        scannedLines = lines
                    } else {
                        notebook.appendLines(lines, undoManager: undoManager)
                    }
                }
            }
        }
        .confirmationDialog("Effacer la feuille ?", isPresented: $showsClearConfirmation, titleVisibility: .visible) {
            Button("Effacer", role: .destructive) {
                closeEditedLine()
                library.keepCopy(of: notebook.record)
                notebook.clear(undoManager: undoManager)
            }
        } message: {
            Text("Son contenu reste 30 jours dans Supprimées récemment.")
        }
        .alert("Annulation impossible", isPresented: $showsUndoRefusal) {
            Button("OK") {}
        } message: {
            Text("La feuille a été modifiée dans une autre fenêtre ou sur un autre appareil depuis cette action : l’annuler effacerait ces modifications.")
        }
        .onChange(of: notebook.undoRefusal) { _, refusal in
            // Only the window that asked for it tells it.
            guard let undoManager, refusal?.undoManager == ObjectIdentifier(undoManager) else { return }
            showsUndoRefusal = true
        }
        .sheetRenameAlert($renaming)
        .onAppear {
            undoManager?.levelsOfUndo = 50
            refreshUndoState()
        }
        .onChange(of: focusedLineID) { old, new in
            focusDidChange(from: old, to: new)
        }
        .onChange(of: editMode) { _, mode in
            if mode.isEditing {
                closeEditedLine()
                notebook.activeRulerLineID = nil
            }
        }
        .onDisappear { finishEditing() }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidCloseUndoGroup)) { _ in
            // A step closes its group while the list is still deleting its line: the buttons follow just after.
            Task { refreshUndoState() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidUndoChange)) { _ in refreshUndoState() }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidRedoChange)) { _ in refreshUndoState() }
    }

    private func createFromExample(_ example: ExampleSheet) {
        open(library.createSheet(from: example))
    }

    /// The title in the bar, renamed in place from its menu, with the same
    /// rules as the Renommer alert.
    private var title: Binding<String> {
        Binding {
            notebook.displayTitle
        } set: { title in
            library.renameSheet(id: notebook.id, to: title)
        }
    }

    private func refreshUndoState() {
        canUndo = undoManager?.canUndo ?? false
        canRedo = undoManager?.canRedo ?? false
    }

    /// The sheet’s commands for the menu bar and the shortcut overlay.
    private var commandActions: NotebookActions {
        NotebookActions(canClear: !isEmpty, newLine: newLine, editAsText: editAsText,
                        clear: { showsClearConfirmation = true })
    }

    // MARK: Editing in place

    /// A line starts its session when touched; the focus follows.
    private func startEditing(_ lineID: UUID) {
        guard !editMode.isEditing else { return }
        if editing?.lineID == lineID {
            focusedLineID = lineID
            return
        }
        finishEditing()
        guard let session = notebook.beginEditing(lineID: lineID) else { return }
        textSelection = FormulaSelectionState()
        // The field of the line takes the focus once it appears. Asked for now, before the
        // field exists, the focus would be dropped, and that loss would close the line:
        // the first line of an empty sheet then needed a second tap.
        editing = session
    }

    /// Ends the session of the edited line: one undo step, and a blank line goes away.
    private func finishEditing() {
        guard let session = editing else { return }
        editing = nil
        splitLine = nil
        notebook.endEditing(session, undoManager: undoManager)
    }

    /// Validates the edited line before an action on another one or on the whole sheet: each
    /// is an undo step of its own, and one inside the other could not be undone.
    private func closeEditedLine() {
        focusedLineID = nil
        finishEditing()
    }

    /// The same before an action on rows, with their new places: a line left blank goes away.
    private func rowsOnceClosed(_ rows: IndexSet) -> IndexSet {
        let lines = notebook.formulaLines.map(\.id)
        closeEditedLine()
        let remaining = notebook.formulaLines.map(\.id)
        return IndexSet(rows.compactMap { lines.indices.contains($0) ? remaining.firstIndex(of: lines[$0]) : nil })
    }

    /// The focus leaving the edited line ends its session, unless the catalog
    /// of constants took it for a moment. A field focused by other means starts one.
    private func focusDidChange(from old: UUID?, to new: UUID?) {
        // Refused by the field of a new line, the keyboard is back in the one above.
        if let splitLine, new == splitLine.lineID { return }
        if let old, old != new, let editing, editing.lineID == old, !showsReferences,
           new != nil || editing.id == settledSessionID {
            finishEditing()
        }
        if let new, editing?.lineID != new {
            startEditing(new)
        }
    }

    private func showEditedLine(scrollingWith proxy: ScrollViewProxy, after delay: Duration) async {
        guard let lineID = focusedLineID else { return }
        do { try await Task.sleep(for: delay) } catch { return }
        withAnimation { proxy.scrollTo(lineID, anchor: UnitPoint(x: 0.5, y: 0.6)) }
    }

    /// Keeps the keyboard on the line just opened. Its field asks for it when it appears, but it may lose it
    /// with the field of the line above, or not be there at all, out of sight after a few quick Returns.
    private func giveKeyboard(scrollingWith proxy: ScrollViewProxy) async {
        guard let session = editing else { return }
        var timesSeen = 0
        for attempt in 0..<24 where timesSeen < 9 {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            if showsReferences { break }
            if attempt == 14 { splitLine = nil }
            if focusedLineID == session.lineID {
                timesSeen += 1
                if timesSeen == 4 { splitLine = nil }
            } else {
                timesSeen = 0
                proxy.scrollTo(session.lineID)
                // While the line above has the keyboard, the new field takes it as soon as it is there.
                if focusedLineID == nil || attempt > 9 { focusedLineID = session.lineID }
            }
        }
        splitLine = nil
        settledSessionID = session.id
    }

    /// A new blank line at the end of the sheet, edited at once.
    private func newLine() {
        if editMode.isEditing { editMode = .inactive }
        finishEditing()
        guard let session = notebook.insertLines([""], at: nil) else { return }
        textSelection = FormulaSelectionState()
        // Its field takes the focus once it appears, as in `startEditing(_:)`.
        editing = session
    }

    /// A line ended by a Return, with what its field still needs, and the line edited since.
    private struct SplitLine {
        let lineID: UUID
        let selection: FormulaSelectionState
        let next: UUID
        /// The whole text of the field, and how many of its breaks became lines.
        var text: String
        let breaks: Int
    }

    /// A Return, or a paste of several lines, in the edited line: the line keeps
    /// the text before the break, the rest goes to new lines below, and the last
    /// of them is edited. A Return on a blank line only closes it.
    private func breakLine(_ text: String, lineID: UUID) {
        let parts = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        if let split = splitLine, split.lineID == lineID, editing?.lineID == split.next {
            // The keys typed before the new field has the keyboard reach the one of the line just
            // ended, which sends its whole text each time: only its end is for the new line.
            guard text != split.text else { return }
            let end = parts.dropFirst(split.breaks).joined(separator: "\n")
            if parts.count - 1 == split.breaks {
                splitLine?.text = text
                notebook.updateLine(end, lineID: split.next)
            } else if parts.count - 1 > split.breaks {
                breakLine(end, lineID: split.next)
                splitLine = editing.map {
                    SplitLine(lineID: lineID, selection: split.selection,
                              next: $0.lineID, text: text, breaks: parts.count - 1)
                }
            }
            return
        }
        guard editing?.lineID == lineID, let first = parts.first,
              let position = notebook.lineIndex(of: lineID) else { return }
        let rest = Array(parts.dropFirst())
        let isBlank = { (line: String) in line.trimmingCharacters(in: .whitespaces).isEmpty }
        notebook.updateLine(first, lineID: lineID)
        if isBlank(first) && rest.allSatisfy(isBlank) { return closeEditedLine() }
        finishEditing()
        // A blank first part has just been removed, so the new lines take its place.
        let removed = notebook.lineIndex(of: lineID) == nil
        guard let session = notebook.insertLines(rest, at: removed ? position : position + 1) else { return }
        splitLine = SplitLine(lineID: lineID, selection: textSelection,
                              next: session.lineID, text: text, breaks: rest.count)
        textSelection = FormulaSelectionState()
        // Its field takes the focus once it appears, as in `startEditing(_:)`.
        editing = session
    }

    /// The keyboard bar of the edited line.
    private var lineKeyboard: LineKeyboard { makeKeyboard(sessionID: editing?.id) }

    private func makeKeyboard(sessionID: UUID?) -> LineKeyboard {
        var keyboard = LineKeyboard(mathKeys: mathKeys, variableNames: notebook.declaredNames, insert: insertIntoLine,
                                    showReferences: { showsReferences = true }, done: closeEditedLine,
                                    sessionID: sessionID, isNewLine: editing?.isNew == true)
        if FormulaRecognizer.isSupported { keyboard.scan = scanBelowLine }
        return keyboard
    }

    private func insertIntoLine(_ snippet: FormulaInsertion.Snippet) {
        guard let lineID = editing?.lineID, var text = notebook.lineSource(of: lineID) else { return }
        textSelection.insert(snippet, into: &text)
        notebook.updateLine(text, lineID: lineID)
    }

    private func editAsText() {
        closeEditedLine()
        showsTextEditor = true
    }

    /// The camera, or a photo, whose formulas go to the end of the sheet. Without Apple
    /// Intelligence a warning comes first, unless the person turned it off.
    private func scan() {
        if editMode.isEditing { editMode = .inactive }
        closeEditedLine()
        if FormulaRecognizer.engine == .textRecognition && !hidesReadingWarning {
            showsReadingWarning = true
        } else {
            showsScanner = true
        }
    }

    /// Where the lines scanned from the keyboard bar go: below the line, or in its
    /// place if it was blank, since a blank line goes away when its editing ends.
    private struct ScanAnchor {
        let lineID: UUID
        let position: Int
    }

    /// The scanner from the keyboard bar: the edited line is validated, as for any scan.
    private func scanBelowLine() {
        guard let lineID = editing?.lineID, let position = notebook.lineIndex(of: lineID) else { return }
        scanAnchor = ScanAnchor(lineID: lineID, position: position)
        scannedLines = []
        scan()
    }

    /// Once the scanner opened from the keyboard bar is gone: the lines read go below the
    /// line, as one undo step with the editing of the last of them, which gets the keyboard.
    /// Without any, the keyboard comes back where it was.
    private func finishScanBelowLine() {
        guard let anchor = scanAnchor else { return }
        let lines = scannedLines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        scanAnchor = nil
        scannedLines = []
        if let index = notebook.lineIndex(of: anchor.lineID) {
            if lines.isEmpty {
                startEditing(anchor.lineID)
            } else {
                editNewLines(lines, at: index + 1)
            }
        } else {
            // The blank line went away: the lines take its place, or a blank one comes back.
            editNewLines(lines.isEmpty ? [""] : lines, at: anchor.position)
        }
    }

    /// Lines inserted at a position, the last of them edited; its field takes the focus once it appears.
    private func editNewLines(_ lines: [String], at position: Int) {
        guard let session = notebook.insertLines(lines, at: position) else { return }
        textSelection = FormulaSelectionState()
        editing = session
    }

    /// Undo and Redo of the menu apply to whole lines: the line being edited is validated first.
    private func undo() {
        closeEditedLine()
        undoManager?.undo()
    }

    private func redo() {
        closeEditedLine()
        undoManager?.redo()
    }

    // MARK: Sheet

    private var sheetSection: some View {
        Section {
            ForEach(notebook.formulaLines) { item in
                let split = splitLine?.lineID == item.id ? splitLine : nil
                FormulaRowView(notebook: notebook, item: item, isEditing: editing?.lineID == item.id,
                               endedText: split?.text, inputMode: inputMode, focus: $focusedLineID,
                               selection: split?.selection ?? textSelection,
                               keyboard: makeKeyboard(sessionID: split == nil ? editing?.id : nil), edit: startEditing,
                               breakLine: { breakLine($0, lineID: item.id) },
                               closeEditedLine: closeEditedLine,
                               plot: { request in
                                   closeEditedLine()
                                   plotRequest = request
                               })
            }
            .onMove { offsets, destination in
                let above = Set(notebook.formulaLines.prefix(destination).map(\.id))
                let moving = rowsOnceClosed(offsets)
                notebook.moveLines(fromOffsets: moving,
                                   toOffset: notebook.formulaLines.filter { above.contains($0.id) }.count,
                                   undoManager: undoManager)
            }
            .onDelete { offsets in
                notebook.removeLines(atOffsets: rowsOnceClosed(offsets), undoManager: undoManager)
            }
            if editing == nil && !editMode.isEditing {
                SheetTipView(hasRuler: !notebook.adjustableVariables.isEmpty)
            }
            if showsNewLineRow {
                Button(action: newLine) {
                    Label("Nouvelle ligne", systemImage: "plus")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Ajoute une ligne à la fin de la feuille.")
            }
        } footer: {
            Text(sheetFooter)
        }
    }

    private var sheetFooter: LocalizedStringKey {
        if editMode.isEditing {
            return "Faites glisser les lignes pour les réorganiser, puis touchez Terminé. L’ordre n’influe pas sur le calcul."
        }
        return "Touchez une ligne pour la modifier. Terminez-la par = pour afficher sa valeur, comme E =. Maintenez une valeur teintée pour la régler avec la réglette."
    }

    // MARK: Empty sheet

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Feuille vide", systemImage: "function")
        } description: {
            Text("Écrivez une formule ou partez d’un exemple.")
        } actions: {
            Button("Ajouter une formule", action: newLine)
                .buttonStyle(.borderedProminent)
            if FormulaRecognizer.isSupported {
                Button("Scanner une formule", action: scan)
            }
            Menu("Partir d’un exemple") {
                ExampleMenuContent(choose: createFromExample)
            }
        }
    }

    // MARK: Constants and units

    @ViewBuilder
    private var constantsSection: some View {
        if !notebook.constants.isEmpty {
            Section {
                ForEach(notebook.constants) { constant in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(notebook.names.symbol(of: constant)).font(.body.monospaced())
                            Text(constant.name).foregroundStyle(.secondary)
                        }
                        Text(QuantityFormatter.string(constant.quantity, significantDigits: QuantityFormatter.preciseDigits))
                            .font(.callout.monospacedDigit())
                            .textSelection(.enabled)
                            .accessibilityLabel(QuantityFormatter.spokenString(constant.quantity))
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Label("Constantes reconnues", systemImage: "sparkle.magnifyingglass")
            } footer: {
                Text("Ces valeurs sont proposées pour les symboles non déclarés. Une déclaration explicite, comme c = 12 m/s, les remplace dans cette feuille.")
            }
        }
    }

    @ViewBuilder
    private var symbolUnitsSection: some View {
        if !notebook.symbolUnits.isEmpty {
            Section {
                ForEach(notebook.symbolUnits) { unit in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(unit.symbol).font(.body.monospaced())
                            Text(unit.name).foregroundStyle(.secondary)
                        }
                        Text(unit.valueText)
                            .font(.callout.monospacedDigit())
                            .accessibilityLabel(unit.spokenValue)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Label("Symboles lus comme des unités", systemImage: "ruler")
            } footer: {
                Text("Ces symboles ne sont pas déclarés dans la feuille et ont été interprétés comme des unités. S’il s’agit de variables, déclarez-les, par exemple T = 300 K.")
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if notebook.isEvaluating {
            ToolbarItem(placement: .topBarTrailing) {
                ProgressView()
                    .accessibilityLabel("Calcul en cours")
            }
        }
        if editMode.isEditing {
            // The way out of reordering; it starts from the actions menu.
            ToolbarItem(placement: .topBarTrailing) {
                Button("Terminé") { editMode = .inactive }
                    .fontWeight(.semibold)
                    .tint(.primary)
            }
        }
        ToolbarItem(placement: .primaryAction) {
            if FormulaRecognizer.isSupported {
                // A tap adds a line; a press offers the other ways to add some, as Safari's + does.
                Menu {
                    Button("Scanner une formule", systemImage: "text.viewfinder", action: scan)
                } label: {
                    Label("Nouvelle ligne", systemImage: "plus")
                } primaryAction: {
                    newLine()
                }
                .tint(.primary)
            } else {
                Button("Nouvelle ligne", systemImage: "plus", action: newLine)
                    .tint(.primary)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                // Side by side, so that the end of the menu shows without scrolling.
                ControlGroup {
                    Button(String(localized: "Annuler (dernière action)", defaultValue: "Annuler"),
                           systemImage: "arrow.uturn.backward", action: undo)
                        .disabled(!canUndo && editing == nil)
                    Button("Rétablir", systemImage: "arrow.uturn.forward", action: redo)
                        .disabled(!canRedo)
                }
                Section {
                    if !isEmpty {
                        Button("Réorganiser", systemImage: "arrow.up.arrow.down") { editMode = .active }
                    }
                    Button("Modifier en texte", systemImage: "text.alignleft", action: editAsText)
                    if FormulaRecognizer.isSupported {
                        Button("Scanner une formule", systemImage: "text.viewfinder", action: scan)
                    }
                    Button("Renommer", systemImage: "character.cursor.ibeam") { renaming = notebook.record }
                    Menu("Nouvelle à partir d’un exemple", systemImage: "text.book.closed") {
                        ExampleMenuContent(choose: createFromExample)
                    }
                }
                Section {
                    Menu("Partager", systemImage: "square.and.arrow.up") {
                        ShareLink(item: notebook.sharedText(includingResults: true),
                                  subject: Text("Feuille Eval"),
                                  preview: SharePreview("Feuille Eval", image: Image(systemName: "function"))) {
                            Text("Partager la feuille")
                        }
                        ShareLink(item: notebook.sharedText(includingResults: false), subject: Text("Feuille Eval")) {
                            Text("Partager sans les résultats")
                        }
                    }
                    Button("Effacer la feuille", systemImage: "trash", role: .destructive) {
                        showsClearConfirmation = true
                    }
                    .tint(.red)
                    .disabled(isEmpty)
                }
                Section {
                    Button("Réglages", systemImage: "gearshape") { showsSettings = true }
                    Button("Aide", systemImage: "questionmark.circle") { showsHelp = true }
                }
            } label: {
                Label("Actions de la feuille", systemImage: "ellipsis.circle")
            }
            .tint(.primary)
        }
    }
}

