import EvalCore
import SwiftUI

/// How the list of sheets is shown. Preferences shared by every window.
enum SheetListSetting {
    static let orderKey = "eval.sheetOrder.v1"
    /// The folders closed in the list, one name per line.
    static let closedFoldersKey = "eval.closedFolders.v1"
}

/// The sheets of this device, in the chosen order, those of each folder under its name.
struct SheetListView: View {
    @Environment(SheetLibrary.self) private var library
    @Environment(\.undoManager) private var undoManager
    @AppStorage(SheetListSetting.orderKey) private var order = SheetOrder.modified
    @AppStorage(SheetListSetting.closedFoldersKey) private var closedFolders = ""
    @Binding var selection: UUID?
    /// The list is the sidebar of a wide window, whose own size class is compact.
    let isBesideSheet: Bool
    var searchRequest = 0
    let open: (UUID) -> Void
    @State private var search = ""
    @State private var editMode = EditMode.inactive
    /// The sheets chosen while selecting several.
    @State private var chosen: Set<UUID> = []
    @State private var renaming: SheetRecord?
    @State private var folderNaming: FolderNaming?
    @State private var deletion: [DeletedSheet] = []
    @State private var undoTimeout: Task<Void, Never>?
    @State private var showsSettings = false
    @State private var showsDeletedSheets = false
    @State private var showsUnreadableFiles = false
    @State private var showsImporter = false

    var body: some View {
        let sheets = order.sorted(library.sheets)
        let found = matches(in: sheets)
        List(selection: listSelection) {
            if library.hasUnsavedChanges { unsavedSection }
            if search.isEmpty {
                let folders = library.folders
                Section {
                    rows(sheets.filter { $0.folder == nil })
                }
                ForEach(folders, id: \.self) { folder in
                    Section(isExpanded: isOpen(folder)) {
                        rows(sheets.filter { $0.folder == folder })
                    } header: {
                        folderHeader(folder)
                    }
                }
            } else {
                Section { rows(found) }
            }
            if !library.unreadableFiles.isEmpty { unreadableSection }
        }
        .listStyle(.sidebar)
        .environment(\.editMode, $editMode)
        .overlay {
            if library.sheets.isEmpty && library.unreadableFiles.isEmpty {
                ContentUnavailableView {
                    Label("Aucune feuille", systemImage: "doc.text")
                } description: {
                    Text("Créez une feuille pour commencer un calcul.")
                } actions: {
                    Button("Nouvelle feuille") { open(library.createSheet()) }
                }
            } else if !search.isEmpty && found.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .navigationTitle("Feuilles")
        .sidebarTitle(isShown: !isBesideSheet || editMode.isEditing)
        .searchable(text: $search, prompt: "Rechercher dans les feuilles")
        .focusesSearch(on: searchRequest)
        .toolbar { toolbarContent(sheets) }
        // The bar of the chosen sheets takes the place of the tabs.
        .toolbar(editMode.isEditing && !isBesideSheet ? .hidden : .automatic, for: .tabBar)
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .sheet(isPresented: $showsDeletedSheets) { DeletedSheetsView() }
        .sheet(isPresented: $showsUnreadableFiles) { UnreadableFilesView(files: library.unreadableFiles) }
        .sheetImporter(isPresented: $showsImporter, open: open)
        .sheetRenameAlert($renaming)
        .folderNamingAlert($folderNaming)
        .safeAreaInset(edge: .bottom) {
            if let first = deletion.first, !library.contains(first.id) {
                NoticeBar(deletionText, actionTitle: String(localized: "Annuler (dernière action)", defaultValue: "Annuler"),
                          action: restoreDeletion)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth, value: deletion.map(\.id))
    }

    /// The titles and the lines that contain the text searched for.
    private func matches(in sheets: [SheetRecord]) -> [SheetRecord] {
        guard !search.isEmpty else { return sheets }
        return sheets.filter {
            $0.displayTitle.localizedStandardContains(search) || $0.source.localizedStandardContains(search)
        }
    }

    // MARK: Selection

    /// The open sheet, or the chosen ones while selecting several.
    private var listSelection: Binding<Set<UUID>> {
        Binding {
            editMode.isEditing ? chosen : Set(selection.map { [$0] } ?? [])
        } set: { ids in
            if editMode.isEditing {
                chosen = ids
            } else if ids.count > 1 {
                // ⌘ or ⇧ held on a click chooses several sheets.
                chosen = ids
                withAnimation { editMode = .active }
            } else if let id = ids.first {
                if id != selection { open(id) }
            } else {
                selection = nil
            }
        }
    }

    private func endSelecting() {
        withAnimation { editMode = .inactive }
        chosen = []
    }

    // MARK: Rows

    private func rows(_ sheets: [SheetRecord]) -> some View {
        let selected = listSelection.wrappedValue
        return ForEach(sheets) { record in
            SheetRow(record: record, date: order == .created ? record.createdAt : record.modifiedAt,
                     isSelected: selected.contains(record.id))
                .contextMenu { actions(for: record) }
                .swipeActions(edge: .trailing) {
                    Button("Supprimer", systemImage: "trash", role: .destructive) { delete([record.id]) }
                        .tint(.red)
                }
        }
    }

    @ViewBuilder
    private func actions(for record: SheetRecord) -> some View {
        Button("Renommer", systemImage: "character.cursor.ibeam") { renaming = record }
        Button("Dupliquer", systemImage: "plus.square.on.square") {
            library.duplicateSheet(id: record.id)
        }
        Menu("Déplacer", systemImage: "folder") {
            folderChoices(for: [record.id], current: record.folder)
        }
        ShareLink(item: record.source) {
            Label("Partager", systemImage: "square.and.arrow.up")
        }
        Divider()
        Button("Supprimer", systemImage: "trash", role: .destructive) { delete([record.id]) }
            // The icons of a menu take the accent; this one goes with its title.
            .tint(.red)
    }

    /// Changes in memory only, because their write fails.
    private var unsavedSection: some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Modifications non enregistrées")
                        .font(.headline)
                    Text("Libérez de l’espace de stockage sur l’appareil : l’enregistrement est réessayé automatiquement.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
        }
    }

    private var unreadableSection: some View {
        Section {
            Button {
                showsUnreadableFiles = true
            } label: {
                // Localizable.xcstrings provides the singular form.
                Label("\(library.unreadableFiles.count) feuilles illisibles", systemImage: "exclamationmark.triangle")
            }
        }
    }

    // MARK: Folders

    private func folderHeader(_ folder: String) -> some View {
        Label(folder, systemImage: "folder")
            .contextMenu {
                Button("Renommer le dossier", systemImage: "pencil") {
                    folderNaming = FolderNaming(renamed: folder)
                }
                Button("Retirer le dossier", systemImage: "folder.badge.minus") {
                    withAnimation { library.renameFolder(folder, to: nil) }
                }
            }
    }

    private func isOpen(_ folder: String) -> Binding<Bool> {
        let closed = closedFolders.split(separator: "\n").map(String.init)
        return Binding {
            !closed.contains(folder)
        } set: { isOpen in
            let others = closed.filter { $0 != folder && library.folders.contains($0) }
            closedFolders = (isOpen ? others : others + [folder]).joined(separator: "\n")
        }
    }

    /// The folders where sheets can go. `current` is theirs when they share one.
    @ViewBuilder
    private func folderChoices(for ids: Set<UUID>, current: String?) -> some View {
        Section {
            ForEach(library.folders.filter { $0 != current }, id: \.self) { folder in
                Button(folder, systemImage: "folder") { move(ids, to: folder) }
            }
        }
        Section {
            Button("Nouveau dossier…", systemImage: "folder.badge.plus") { folderNaming = FolderNaming(sheets: ids) }
            if current != nil {
                Button("Retirer du dossier", systemImage: "folder.badge.minus") { move(ids, to: nil) }
            }
        }
    }

    private func move(_ ids: Set<UUID>, to folder: String?) {
        withAnimation { library.moveSheets(ids, toFolder: folder) }
        endSelecting()
    }

    // MARK: Deleting

    /// Deletes at once and offers to undo, instead of asking first: the sheets come back
    /// with the bar's button, with the system undo gesture, or from « Supprimées récemment ».
    private func delete(_ ids: Set<UUID>) {
        if let selection, ids.contains(selection) { self.selection = nil }
        let removed = library.deleteSheets(ids)
        guard !removed.isEmpty else { return }
        endSelecting()
        deletion = removed
        undoManager?.registerUndo(withTarget: library) { library in
            MainActor.assumeIsolated { library.restoreSheets(removed) }
        }
        undoManager?.setActionName(String(localized: "Supprimer la feuille"))
        VoiceOverAnnouncement.post(String(localized: "Feuille supprimée. Annuler est disponible."))
        undoTimeout?.cancel()
        undoTimeout = Task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { deletion = [] }
        }
    }

    private var deletionText: String {
        if deletion.count == 1, let title = deletion.first?.record.displayTitle {
            return String(localized: "« \(title) » supprimée")
        }
        // Localizable.xcstrings provides the singular form.
        return String(localized: "\(deletion.count) feuilles supprimées")
    }

    private func restoreDeletion() {
        undoTimeout?.cancel()
        undoManager?.removeAllActions(withTarget: library)
        library.restoreSheets(deletion)
        deletion = []
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private func toolbarContent(_ sheets: [SheetRecord]) -> some ToolbarContent {
        if editMode.isEditing {
            ToolbarItem(placement: .confirmationAction) {
                Button("Terminé", action: endSelecting)
                    .tint(.primary)
            }
            ToolbarItemGroup(placement: .bottomBar) {
                let selected = sheets.filter { chosen.contains($0.id) }
                Menu("Déplacer", systemImage: "folder") {
                    folderChoices(for: chosen, current: selected.first?.folder)
                }
                .tint(.primary)
                .disabled(selected.isEmpty)
                Spacer()
                SheetExportLink(title: "Exporter", sheets: selected)
                    .tint(.primary)
                    .disabled(selected.isEmpty)
                Spacer()
                Button("Supprimer", systemImage: "trash", role: .destructive) { delete(chosen) }
                    .tint(.primary)
                    .disabled(selected.isEmpty)
            }
        } else {
            ToolbarItem(placement: .topBarLeading) {
                listMenu(sheets)
                    .tint(.primary)
            }
            ToolbarItem(placement: .topBarLeading) {
                Button("Réglages", systemImage: "gear") { showsSettings = true }
                    .tint(.primary)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    ExampleMenuContent { example in
                        open(library.createSheet(from: example))
                    }
                } label: {
                    Label("Nouvelle à partir d’un exemple", systemImage: "text.book.closed")
                }
                .tint(.primary)
                // ⌘N is a command of the app, so it works while this list is hidden.
                Button("Nouvelle feuille", systemImage: "square.and.pencil") {
                    open(library.createSheet())
                }
                .tint(.primary)
            }
        }
    }

    private func listMenu(_ sheets: [SheetRecord]) -> some View {
        Menu("Options de la liste", systemImage: "ellipsis.circle") {
            Section {
                Button("Sélectionner des feuilles", systemImage: "checkmark.circle") {
                    chosen = []
                    withAnimation { editMode = .active }
                }
                .disabled(sheets.isEmpty)
                Picker("Trier par", systemImage: "arrow.up.arrow.down", selection: $order) {
                    ForEach(SheetOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
                .pickerStyle(.menu)
            }
            Section {
                Button("Importer des feuilles…", systemImage: "square.and.arrow.down") { showsImporter = true }
                SheetExportLink(title: "Exporter toutes les feuilles", sheets: sheets)
                    .disabled(sheets.isEmpty)
            }
            Section {
                Button("Supprimées récemment", systemImage: "trash") { showsDeletedSheets = true }
            }
        }
    }
}

extension SheetOrder {
    var title: LocalizedStringResource {
        switch self {
        case .modified: "Date de modification"
        case .created: "Date de création"
        case .title: "Titre"
        }
    }
}

private extension View {
    /// Beside a sheet, the iPadOS 26 sidebar shows its title inline between the
    /// toolbar buttons, where only one letter of it fits. The Calcul tab already
    /// names the list there; compact width keeps the large title.
    @ViewBuilder
    func sidebarTitle(isShown: Bool) -> some View {
        if #available(iOS 26, *) {
            toolbar(removing: isShown ? nil : .title)
        } else {
            self
        }
    }
}

/// Title, date and first displayed result, like a note in Notes.
private struct SheetRow: View {
    @Environment(SheetLibrary.self) private var library
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.significantDigits) private var significantDigits
    let record: SheetRecord
    let date: Date
    let isSelected: Bool
    @State private var evaluatedPreview: SheetRecord.ResultPreview?

    private var preview: SheetRecord.ResultPreview? {
        // An open sheet already has its results; others are evaluated in the background.
        if let session = library.openSession(for: record.id) {
            guard let text = session.resultPreview, let spoken = session.spokenResultPreview else { return nil }
            return SheetRecord.ResultPreview(text: text, spoken: spoken)
        }
        return evaluatedPreview
    }

    /// At accessibility sizes the date and the preview stack, and nothing is cut short.
    private var detailLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
    }

    /// The preview is written again when the sheet or the number of digits changes.
    private struct PreviewKey: Equatable {
        let modifiedAt: Date
        let significantDigits: Int
    }

    var body: some View {
        let lineLimit = dynamicTypeSize.isAccessibilitySize ? nil : 1
        VStack(alignment: .leading, spacing: 4) {
            Text(record.displayTitle)
                .font(.headline)
                .lineLimit(lineLimit)
                // An automatic title arrives a moment after the sheet is left.
                .contentTransition(.opacity)
                .animation(.smooth, value: record.displayTitle)
            detailLayout {
                Text(date, format: .relative(presentation: .named))
                    .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                if let preview {
                    Text(preview.text)
                        .lineLimit(lineLimit)
                        .accessibilityLabel(preview.spoken)
                }
            }
            .font(.subheadline)
            // The secondary style is hard to read on the accent color of a selected row,
            // whose `backgroundProminence` stays standard in a sidebar.
            .foregroundStyle(isSelected ? HierarchicalShapeStyle.primary : .secondary)
        }
        .accessibilityElement(children: .combine)
        .task(id: PreviewKey(modifiedAt: record.modifiedAt, significantDigits: significantDigits)) {
            guard library.openSession(for: record.id) == nil else { return }
            let record = record
            let preview = await Task.detached(priority: .utility) { record.resultPreviewWithSpeech() }.value
            if !Task.isCancelled { evaluatedPreview = preview }
        }
    }
}
