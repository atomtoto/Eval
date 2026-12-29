import EvalCore
import SwiftUI

/// « Modifier en texte »: the whole sheet in one multiline field. Terminé applies
/// the text as one undo step; Annuler leaves the sheet as it was.
struct TextSheetEditor: View {
    let notebook: NotebookStore
    var undoManager: UndoManager?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var selection: FormulaSelectionState
    @State private var showsReferences = false
    @State private var confirmsCancelling = false
    @FocusState private var isFocused: Bool

    init(notebook: NotebookStore, undoManager: UndoManager?) {
        self.notebook = notebook
        self.undoManager = undoManager
        _draft = State(initialValue: notebook.source)
        let selection = FormulaSelectionState()
        selection.placeCaretAtEnd(of: notebook.source)
        _selection = State(initialValue: selection)
    }

    private var isModified: Bool { draft != notebook.source }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // A vertical field grows with its text instead of scrolling inside a fixed box.
                    FormulaTextField(title: "Une formule par ligne", text: $draft, selection: selection, axis: .vertical)
                        .font(.body.monospaced())
                        .lineLimit(8...)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($isFocused)
                        .accessibilityLabel("Feuille de formules")
                } footer: {
                    Text("Une ligne par formule ou variable. Terminez une ligne par = pour afficher sa valeur. Les unités suivent les valeurs, séparées par un espace.")
                }
            }
            .warmPage()
            .navigationTitle("Modifier en texte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") {
                        if isModified { confirmsCancelling = true } else { dismiss() }
                    }
                    .keyboardShortcut(.cancelAction)
                    .tint(.primary)
                    .confirmationDialog("Abandonner les modifications ?", isPresented: $confirmsCancelling,
                                        titleVisibility: .visible) {
                        Button("Abandonner les modifications", role: .destructive) { dismiss() }
                        Button("Continuer la modification", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé", action: apply)
                        .keyboardShortcut(.return, modifiers: .command)
                        .tint(.primary)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isFocused { LineKeyboardBar(mode: .text, keyboard: keyboard, onlyHidesKeyboard: true) }
            }
            .animation(.snappy, value: isFocused)
            .sheet(isPresented: $showsReferences) {
                ReferencePickerView(names: SheetNames(source: draft), insert: insert)
            }
        }
        .interactiveDismissDisabled(isModified)
        .onAppear { notebook.isEditedAsText = true }
        .onDisappear { notebook.isEditedAsText = false }
    }

    private var keyboard: LineKeyboard {
        LineKeyboard(variableNames: notebook.declaredNames, insert: insert,
                     showReferences: { isFocused = false; showsReferences = true }, done: { isFocused = false })
    }

    private func insert(_ snippet: FormulaInsertion.Snippet) {
        selection.insert(snippet, into: &draft)
    }

    private func apply() {
        notebook.recording("Modifier en texte", undoManager: undoManager) {
            notebook.source = draft
        }
        dismiss()
    }
}
