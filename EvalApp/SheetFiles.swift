import CoreTransferable
import EvalCore
import SwiftUI
import UniformTypeIdentifiers

/// Sheets as one file, for the share sheet: Files, AirDrop, Mail…
struct SheetExport: Transferable {
    let sheets: [SheetRecord]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { export in
            try SheetArchive(sheets: export.sheets).data()
        }
        .suggestedFileName { _ in SheetArchive.fileName() + ".json" }
    }
}

/// « Exporter… »: shares sheets as one file that Eval reads back.
struct SheetExportLink: View {
    let title: LocalizedStringKey
    let sheets: [SheetRecord]

    var body: some View {
        ShareLink(item: SheetExport(sheets: sheets),
                  preview: SharePreview("Feuilles Eval", image: Image(systemName: "function"))) {
            Label(title, systemImage: "square.and.arrow.up")
        }
    }
}

extension View {
    /// Asks for files, reads their sheets and adds them to the library, then tells what
    /// happened. `open` shows the sheet of a file that holds only one.
    func sheetImporter(isPresented: Binding<Bool>, open: @escaping (UUID) -> Void) -> some View {
        modifier(SheetImporter(isPresented: isPresented, open: open))
    }
}

private struct SheetImporter: ViewModifier {
    @Environment(SheetLibrary.self) private var library
    @Binding var isPresented: Bool
    let open: (UUID) -> Void
    @State private var outcome: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.json, .plainText],
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): Task { await read(urls) }
                case .failure(let error): outcome = error.localizedDescription
                }
            }
            .alert("Importer des feuilles", isPresented: Binding { outcome != nil } set: { if !$0 { outcome = nil } }) {
                Button("OK") {}
            } message: {
                Text(outcome ?? "")
            }
    }

    private func read(_ urls: [URL]) async {
        let reading = await Task.detached(priority: .userInitiated) { SheetFileReading(urls) }.value
        let added = library.importSheets(reading.sheets)
        if reading.problems.isEmpty, let id = added.first, added.count == 1 {
            open(id)
            return
        }
        var lines = reading.problems
        // Localizable.xcstrings provides the singular form.
        if !added.isEmpty {
            lines.insert(String(localized: "\(added.count) feuilles ajoutées."), at: 0)
        } else if !reading.sheets.isEmpty {
            lines.insert(String(localized: "Ces feuilles sont déjà dans Eval."), at: 0)
        }
        outcome = lines.joined(separator: "\n\n")
    }
}

/// The sheets of the chosen files, and why some could not be read.
private struct SheetFileReading: Sendable {
    var sheets: [SheetRecord] = []
    var problems: [String] = []

    init(_ urls: [URL]) {
        for url in urls {
            let name = url.lastPathComponent
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            do {
                sheets += try SheetArchive.sheets(in: Data(contentsOf: url), fileName: name)
            } catch SheetArchive.ReadingError.newerVersion {
                problems.append(String(localized: "« \(name) » vient d’une version plus récente d’Eval. Mettez l’app à jour pour l’ouvrir."))
            } catch SheetArchive.ReadingError.unreadable {
                problems.append(String(localized: "« \(name) » ne contient pas de feuille Eval."))
            } catch {
                problems.append(String(localized: "« \(name) » n’a pas pu être lu : \(error.localizedDescription)"))
            }
        }
    }
}

/// The files of the library that this version of Eval cannot open, to save them elsewhere.
struct UnreadableFilesView: View {
    let files: [SheetRepository.UnreadableFile]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(files) { file in
                        LabeledContent {
                            ShareLink(item: file.url) {
                                Label("Partager le fichier", systemImage: "square.and.arrow.up")
                            }
                            .labelStyle(.iconOnly)
                        } label: {
                            Text(file.isNewer ? "Version plus récente d’Eval" : "Fichier endommagé")
                            Text(verbatim: file.url.lastPathComponent)
                                .font(.caption)
                        }
                    }
                } footer: {
                    Text("Ces feuilles n’ont pas pu être ouvertes. Leurs fichiers sont conservés tels quels. Une feuille écrite par une version plus récente s’ouvrira après la mise à jour de l’app ; partagez un fichier endommagé pour en garder une copie.")
                }
            }
            .warmPage()
            .navigationTitle("Feuilles illisibles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .tint(.primary)
                }
            }
        }
    }
}
