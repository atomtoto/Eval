import EvalCore
import SwiftUI

/// « Supprimées récemment »: the sheets deleted in the last 30 days, to read, to restore
/// or to remove for good, as in Notes and Photos.
struct DeletedSheetsView: View {
    @Environment(SheetLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var removal: Set<UUID>?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(library.deletedSheets) { sheet in
                        NavigationLink(value: sheet.id) {
                            DeletedSheetRow(sheet: sheet)
                        }
                        .swipeActions(edge: .leading) {
                            Button("Restaurer", systemImage: "arrow.uturn.backward") { restore(sheet) }
                                .tint(.green)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Supprimer", systemImage: "trash", role: .destructive) { removal = [sheet.id] }
                                .tint(.red)
                        }
                        .contextMenu {
                            Button("Restaurer", systemImage: "arrow.uturn.backward") { restore(sheet) }
                            Button("Supprimer définitivement", systemImage: "trash", role: .destructive) { removal = [sheet.id] }
                                .tint(.red)
                        }
                    }
                } footer: {
                    if !library.deletedSheets.isEmpty {
                        Text("Les feuilles supprimées sont conservées 30 jours. Le contenu d’une feuille effacée est gardé ici aussi.")
                    }
                }
            }
            .warmPage()
            .overlay {
                if library.deletedSheets.isEmpty {
                    ContentUnavailableView {
                        Label("Aucune feuille supprimée", systemImage: "trash")
                    } description: {
                        Text("Les feuilles supprimées sont conservées ici pendant 30 jours.")
                    }
                }
            }
            .navigationTitle("Supprimées récemment")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                if let sheet = library.deletedSheets.first(where: { $0.id == id }) {
                    DeletedSheetView(sheet: sheet, restore: { restore(sheet) })
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .tint(.primary)
                }
                // At the bottom, which leaves the title its room.
                if !library.deletedSheets.isEmpty {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Tout supprimer", role: .destructive) { removal = Set(library.deletedSheets.map(\.id)) }
                            .tint(.red)
                    }
                }
            }
            .alert("Supprimer définitivement ?", isPresented: Binding { removal != nil } set: { if !$0 { removal = nil } },
                   presenting: removal) { ids in
                Button("Annuler", role: .cancel) {}
                Button("Supprimer", role: .destructive) { withAnimation { library.removeDeletedSheets(ids) } }
            } message: { ids in
                // Localizable.xcstrings provides the singular form.
                Text("\(ids.count) feuilles seront effacées de cet appareil. Cette action est irréversible.")
            }
        }
    }

    private func restore(_ sheet: DeletedSheet) {
        withAnimation { library.restoreSheets([sheet]) }
        VoiceOverAnnouncement.post(String(localized: "Feuille restaurée."))
    }
}

private struct DeletedSheetRow: View {
    let sheet: DeletedSheet

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(sheet.record.displayTitle)
                .font(.headline)
            // Localizable.xcstrings provides the singular form.
            Text("Encore \(sheet.remainingDays()) jours")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What a deleted sheet holds, before restoring it.
private struct DeletedSheetView: View {
    let sheet: DeletedSheet
    let restore: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                Text(verbatim: sheet.record.source)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
            }
        }
        .warmPage()
        .navigationTitle(sheet.record.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Restaurer") {
                    dismiss()
                    restore()
                }
                .tint(.primary)
            }
        }
    }
}
