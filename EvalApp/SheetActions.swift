import EvalCore
import SwiftUI

extension View {
    /// Presents a rename alert while `record` is set.
    func sheetRenameAlert(_ record: Binding<SheetRecord?>) -> some View {
        modifier(SheetRenameAlert(record: record))
    }

    /// Asks for the name of a folder while `naming` is set.
    func folderNamingAlert(_ naming: Binding<FolderNaming?>) -> some View {
        modifier(FolderNamingAlert(naming: naming))
    }
}

/// A name asked for: that of a new folder for some sheets, or a new one for a folder.
struct FolderNaming: Identifiable {
    let id = UUID()
    var sheets: Set<UUID> = []
    var renamed: String?
}

private struct FolderNamingAlert: ViewModifier {
    @Environment(SheetLibrary.self) private var library
    @Binding var naming: FolderNaming?
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(naming?.renamed == nil ? "Nouveau dossier" : "Renommer le dossier",
                   isPresented: Binding { naming != nil } set: { if !$0 { naming = nil } }, presenting: naming) { naming in
                TextField("Nom du dossier", text: $name)
                Button("Annuler", role: .cancel) {}
                Button("Enregistrer") { save(naming) }
            }
            .onChange(of: naming?.id) {
                name = naming?.renamed ?? ""
            }
    }

    /// A blank name changes nothing: a folder without a name could not be told apart.
    private func save(_ naming: FolderNaming) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        withAnimation {
            if let folder = naming.renamed {
                library.renameFolder(folder, to: name)
            } else {
                library.moveSheets(naming.sheets, toFolder: name)
            }
        }
    }
}

private struct SheetRenameAlert: ViewModifier {
    @Environment(SheetLibrary.self) private var library
    @Binding var record: SheetRecord?
    @State private var title = ""

    func body(content: Content) -> some View {
        content
            .alert("Renommer la feuille", isPresented: isPresented, presenting: record) { record in
                TextField("Titre", text: $title)
                Button("Annuler", role: .cancel) {}
                Button("Renommer") { library.renameSheet(id: record.id, to: title) }
            } message: { _ in
                Text("Laissez le titre vide pour nommer la feuille d’après sa première note.")
            }
            .onChange(of: record?.id) {
                title = record?.displayTitle ?? ""
            }
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { record != nil }, set: { if !$0 { record = nil } })
    }
}
