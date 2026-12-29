import EvalCore
import Foundation
import Observation
import os

/// The sheets saved on this device and the editing sessions of open sheets.
/// Edits reach the library at once; files are written after a short pause
/// and when the app leaves the foreground.
@MainActor
@Observable
final class SheetLibrary {
    /// Most recently modified first.
    private(set) var sheets: [SheetRecord] = []
    /// Changes only when a sheet is created or deleted, so views that need
    /// membership are not refreshed by every edit.
    private(set) var sheetIDs: Set<UUID> = []
    /// The sheet a new window opens: the most recent one at launch, then the
    /// latest created. Edits do not change it, unlike the order of `sheets`.
    private(set) var mostRecentSheetID: UUID?
    /// The sheets deleted in the last 30 days, latest first, and what the cleared ones held.
    private(set) var deletedSheets: [DeletedSheet] = []
    /// The files that this version of Eval cannot open. They stay where they are.
    private(set) var unreadableFiles: [SheetRepository.UnreadableFile] = []

    /// Set when sheets cannot be saved on this device, to tell it once.
    private(set) var storageProblem: String?
    /// True as long as some changes are in memory only because their write failed.
    private(set) var hasUnsavedChanges = false

    @ObservationIgnored private var sessions: [UUID: NotebookStore] = [:]
    @ObservationIgnored private var pendingWrites = SheetWriteQueue()
    @ObservationIgnored private var writeTask: Task<Void, Never>?
    @ObservationIgnored private let storage: SheetStorage
    /// Sheets whose automatic title is being generated.
    @ObservationIgnored private var titleRequests: Set<UUID> = []
    /// The sheets removed for good on this device, which iCloud must not bring back.
    @ObservationIgnored private var removedIDs: Set<UUID> = []
    /// Called after every change, to send it to iCloud.
    @ObservationIgnored var didChange: (() -> Void)?

    /// With no repository, the library keeps its sheets in memory, does not
    /// touch the migration state, and reports the problem in `storageProblem`.
    init(repository: SheetRepository? = .standard, defaults: UserDefaults = .standard) {
        storage = SheetStorage(repository: repository)
        guard let repository else {
            SheetStorage.logger.error("Sheet storage is unavailable")
            // The earlier sheet is read, not moved: the next launch can still migrate it.
            replaceSheets(with: [LegacyNotebookMigration.legacyRecord(in: defaults) ?? Self.firstLaunchRecord()])
            storageProblem = Self.unavailableStorageMessage
            hasUnsavedChanges = true
            return
        }
        do {
            _ = try LegacyNotebookMigration.run(defaults: defaults, repository: repository) {
                Self.firstLaunchRecord()
            }
            load(from: repository)
        } catch {
            SheetStorage.logger.error("Sheet migration failed: \(error.localizedDescription, privacy: .public)")
            load(from: repository)
            if sheets.isEmpty {
                // Keep working in memory; the next write retries, and the next
                // launch completes the migration once a sheet file exists.
                let record = LegacyNotebookMigration.legacyRecord(in: defaults) ?? Self.firstLaunchRecord()
                replaceSheets(with: [record])
                scheduleWrite(record)
                storageProblem = Self.unavailableStorageMessage
            }
        }
    }

    private func load(from repository: SheetRepository) {
        let contents = repository.load()
        replaceSheets(with: contents.sheets)
        unreadableFiles = contents.unreadableFiles
        deletedSheets = repository.loadDeleted(besides: contents.sheets)
        removedIDs = repository.loadRemoved()
    }

    private static let unavailableStorageMessage = String(localized: "Eval ne peut pas enregistrer vos feuilles sur cet appareil. Elles seront perdues à la fermeture de l’app. Libérez de l’espace de stockage, puis relancez Eval.")
    private static let failedWriteMessage = String(localized: "Vos dernières modifications n’ont pas pu être enregistrées. Elles restent dans Eval tant que l’app est ouverte, et l’enregistrement est réessayé automatiquement. Libérez de l’espace de stockage sur l’appareil.")

    func dismissStorageProblem() {
        storageProblem = nil
    }

    func contains(_ id: UUID) -> Bool {
        sheetIDs.contains(id)
    }

    func record(for id: UUID) -> SheetRecord? {
        sheets.first { $0.id == id }
    }

    /// The session of a sheet already open in a window, without opening it.
    func openSession(for id: UUID) -> NotebookStore? {
        sessions[id]
    }

    /// Opens the sheet, or returns the session other windows already share.
    func session(for id: UUID) -> NotebookStore? {
        guard contains(id) else { return nil }
        if let session = sessions[id] { return session }
        guard let record = record(for: id) else { return nil }
        let session = NotebookStore(record: record) { [weak self] updated in
            self?.update(updated)
        }
        sessions[id] = session
        return session
    }

    // MARK: Library actions

    @discardableResult
    func createSheet(source: String = "", customTitle: String? = nil) -> UUID {
        add(SheetRecord(customTitle: customTitle, source: source))
    }

    @discardableResult
    func createSheet(from example: ExampleSheet) -> UUID {
        add(Self.record(from: example))
    }

    @discardableResult
    func duplicateSheet(id: UUID) -> UUID? {
        guard let record = record(for: id) else { return nil }
        return add(record.duplicate())
    }

    /// An empty title, or the sheet's own note title, restores the automatic title.
    func renameSheet(id: UUID, to title: String) {
        guard var record = record(for: id) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let automaticTitle = SheetRecord.noteTitle(in: record.source) ?? SheetRecord.untitledTitle
        let customTitle: String? = trimmed.isEmpty || (record.customTitle == nil && trimmed == automaticTitle)
            ? nil : trimmed
        if let session = sessions[id] {
            session.customTitle = customTitle
            return
        }
        guard customTitle != record.customTitle else { return }
        record.customTitle = customTitle
        record.automaticTitleAttempted = true
        record.modifiedAt = Date()
        update(record)
    }

    /// Asks Apple Intelligence, on the device, to name a sheet the user leaves
    /// for the first time while it is still « Nouvelle feuille ». The title
    /// arrives later, unless the sheet was named meanwhile; nothing happens
    /// when the setting is off or the model is unavailable.
    func suggestTitleIfNeeded(for id: UUID) {
        guard AutomaticTitleSetting.isEnabled, !titleRequests.contains(id),
              let record = sessions[id]?.record ?? record(for: id),
              AutomaticSheetTitle.isEligible(record),
              SheetTitleGenerator.isAvailable else { return }
        titleRequests.insert(id)
        let content = AutomaticSheetTitle.content(for: record.source)
        Task { [weak self] in
            let outcome = await Task.detached(priority: .utility) {
                await SheetTitleGenerator.title(for: content)
            }.value
            self?.finishTitleRequest(for: id, with: outcome)
        }
    }

    private func finishTitleRequest(for id: UUID, with outcome: SheetTitleGenerator.Outcome) {
        titleRequests.remove(id)
        let title: String?
        switch outcome {
        case .title(let proposal): title = proposal
        case .noTitle: title = nil
        case .retryLater: return
        }
        if let session = sessions[id] {
            session.applyAutomaticTitle(title)
        } else if var record = record(for: id), !record.automaticTitleAttempted {
            record.automaticTitleAttempted = true
            if let title, record.displayTitle == SheetRecord.untitledTitle {
                record.customTitle = title
            }
            update(record)
        }
    }

    // MARK: Folders

    /// The folders in use, by name: one exists as long as it holds a sheet.
    var folders: [String] {
        Set(sheets.compactMap(\.folder)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Puts sheets in a folder, or out of any (nil). Their modification date does not change.
    func moveSheets(_ ids: Set<UUID>, toFolder folder: String?) {
        let trimmed = folder?.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = trimmed?.isEmpty == false ? trimmed : nil
        for id in ids {
            if let session = sessions[id] {
                session.move(toFolder: folder)
            } else if var record = record(for: id), record.folder != folder {
                record.folder = folder
                update(record)
            }
        }
    }

    /// Renames a folder, or takes its sheets out of it (nil).
    func renameFolder(_ folder: String, to name: String?) {
        moveSheets(Set(sheets.filter { $0.folder == folder }.map(\.id)), toFolder: name)
    }

    // MARK: Deleted sheets

    /// Moves sheets to the recently deleted ones and returns them, so that
    /// `restoreSheets(_:)` can bring them back.
    @discardableResult
    func deleteSheets(_ ids: Set<UUID>) -> [DeletedSheet] {
        let now = Date()
        let removed = sheets.filter { ids.contains($0.id) }.map {
            DeletedSheet(record: sessions[$0.id]?.record ?? $0, deletedAt: now)
        }
        for sheet in removed {
            forget(sheet.id)
            keep(sheet)
        }
        deletedSheets = removed + deletedSheets.filter { !ids.contains($0.id) }
        return removed
    }

    /// Brings back deleted sheets, at the place their modification date gives them.
    /// The ones already restored, or removed for good, are left out.
    func restoreSheets(_ deleted: [DeletedSheet]) {
        for sheet in deleted where deletedSheets.contains(sheet) {
            deletedSheets.removeAll { $0 == sheet }
            pendingWrites.removeDeleted(id: sheet.id)
            // An import may have brought the same sheet back meanwhile: this one joins it.
            let record = contains(sheet.id) ? sheet.record.snapshot() : sheet.record
            insert(record)
            if mostRecentSheetID == nil { mostRecentSheetID = record.id }
            write(record, restoring: sheet.id)
        }
    }

    /// Removes sheets for good from the recently deleted ones.
    func removeDeletedSheets(_ ids: Set<UUID>) {
        deletedSheets.removeAll { ids.contains($0.id) }
        for id in ids {
            pendingWrites.removeDeleted(id: id)
            storage.removeDeleted(id: id)
            if !contains(id) {
                removedIDs.insert(id)
                storage.markRemoved(true, id: id)
            }
        }
        didChange?()
    }

    /// Keeps what a sheet holds among the recently deleted ones, before it is cleared.
    func keepCopy(of record: SheetRecord) {
        guard !record.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let copy = DeletedSheet(record: record.snapshot(), deletedAt: Date())
        deletedSheets.insert(copy, at: 0)
        keep(copy)
    }

    /// Writes the file of a deleted sheet. Without room for it, it waits for another attempt,
    /// as long as it can be restored.
    private func keep(_ sheet: DeletedSheet) {
        didChange?()
        storage.keep(sheet, isInLibrary: contains(sheet.id)) { [weak self] succeeded in
            guard let self else { return }
            if succeeded {
                pendingWrites.removeDeleted(id: sheet.id)
            } else if deletedSheets.contains(sheet) {
                pendingWrites.didFail(sheet)
                scheduleFlush(after: .seconds(pendingWrites.retryDelay))
            }
        }
    }

    /// A new sheet that is left as it was created goes away, as an empty note does.
    func discardIfUntouched(_ id: UUID) {
        guard let record = sessions[id]?.record ?? record(for: id), record.isUntouched else { return }
        forget(id)
        storage.delete(id: id)
    }

    /// Takes a sheet out of the library, without touching its file.
    private func forget(_ id: UUID) {
        sessions.removeValue(forKey: id)?.close()
        pendingWrites.remove(id: id)
        refreshUnsavedChanges()
        sheets.removeAll { $0.id == id }
        sheetIDs.remove(id)
        if mostRecentSheetID == id { mostRecentSheetID = sheets.first?.id }
    }

    // MARK: iCloud

    /// Every sheet as this device holds it.
    var syncedSheets: [UUID: SyncedSheet] {
        var states = Dictionary(uniqueKeysWithValues: removedIDs.map { ($0, SyncedSheet.removed) })
        for sheet in deletedSheets.reversed() { states[sheet.id] = .deleted(sheet) }
        for sheet in sheets { states[sheet.id] = .present(sessions[sheet.id]?.record ?? sheet) }
        return states
    }

    /// The sheets whose file this version cannot open.
    var unreadableSheetIDs: Set<UUID> {
        Set(unreadableFiles.compactMap { UUID(uuidString: $0.url.deletingPathExtension().lastPathComponent) })
    }

    /// Makes the changes that come from the other devices, and keeps the texts they set aside among the
    /// recently deleted sheets. Returns the sheets left as they are for now: those that are being edited,
    /// or that changed since `known`.
    func take(_ changes: [UUID: SyncedSheet], copies: [UUID: [DeletedSheet]], known: [UUID: SyncedSheet]) -> Set<UUID> {
        guard !changes.isEmpty || !copies.isEmpty else { return [] }
        let current = syncedSheets
        var postponed: Set<UUID> = []
        for id in Set(changes.keys).union(copies.keys) {
            guard current[id] == known[id], sessions[id]?.isBeingEdited != true else {
                postponed.insert(id)
                continue
            }
            if let state = changes[id] { take(state, id: id) }
            for copy in copies[id] ?? [] {
                deletedSheets.insert(copy, at: 0)
                keep(copy)
            }
        }
        return postponed
    }

    private func take(_ state: SyncedSheet, id: UUID) {
        let wasDeleted = deletedSheets.contains { $0.id == id }
        deletedSheets.removeAll { $0.id == id }
        pendingWrites.removeDeleted(id: id)
        switch state {
        case .present(let record):
            sessions[id]?.replace(with: record)
            sheets.removeAll { $0.id == id }
            insert(record)
            if mostRecentSheetID == nil { mostRecentSheetID = id }
            pendingWrites.remove(id: id)
            write(record, restoring: wasDeleted ? id : nil)
        case .deleted(let sheet):
            if contains(id) { forget(id) }
            if wasDeleted { storage.removeDeleted(id: id) }
            deletedSheets.insert(sheet, at: deletedSheets.firstIndex { $0.deletedAt <= sheet.deletedAt } ?? deletedSheets.endIndex)
            keep(sheet)
        case .removed:
            if contains(id) {
                forget(id)
                storage.delete(id: id)
            }
            if wasDeleted { storage.removeDeleted(id: id) }
        }
    }

    // MARK: Files

    /// Adds the sheets read in files. The ones already here are left out, and none is replaced.
    func importSheets(_ imported: [SheetRecord]) -> [UUID] {
        let added = SheetArchive.additions(from: imported, to: sheets)
        for record in added { _ = add(record) }
        return added.map(\.id)
    }

    // MARK: Writing

    /// Writes pending edits now. Waiting guarantees that they reach the disk
    /// before the app is suspended.
    func flush(waitUntilWritten: Bool = false) {
        writeTask?.cancel()
        writeTask = nil
        for sheet in pendingWrites.takeDeleted() { keep(sheet) }
        for record in pendingWrites.takeAll() { write(record) }
        if waitUntilWritten {
            storage.waitUntilFinished()
        }
    }

    private func write(_ record: SheetRecord, restoring deletedID: UUID? = nil) {
        didChange?()
        storage.save(record, restoring: deletedID) { [weak self] succeeded in
            self?.didWrite(record.id, succeeded: succeeded)
        }
    }

    /// A sheet that could not be written waits for another attempt, as it is by then,
    /// and the first failure is told.
    private func didWrite(_ id: UUID, succeeded: Bool) {
        if succeeded {
            pendingWrites.didWrite(id: id)
        } else if let record = record(for: id) {
            if pendingWrites.didFail(record) { storageProblem = Self.failedWriteMessage }
            scheduleFlush(after: .seconds(pendingWrites.retryDelay))
        }
        refreshUnsavedChanges()
    }

    /// Without storage, no change is ever saved.
    private func refreshUnsavedChanges() {
        let isUnsaved = pendingWrites.hasFailures || !storage.isAvailable
        if hasUnsavedChanges != isUnsaved { hasUnsavedChanges = isUnsaved }
    }

    // MARK: Private

    private static func record(from example: ExampleSheet) -> SheetRecord {
        SheetRecord(customTitle: example.title, source: example.source)
    }

    /// The first sheet of a new installation: the kinetic energy example. It has the same identity
    /// on every device, so that iCloud does not add one per device.
    private static func firstLaunchRecord() -> SheetRecord {
        let example = ExampleLibrary.example(id: "kinetic-energy") ?? ExampleLibrary.all[0]
        return SheetRecord(id: UUID(uuidString: "E7A10000-0000-4000-8000-000000000001") ?? UUID(),
                           customTitle: example.title, source: example.source)
    }

    private func replaceSheets(with records: [SheetRecord]) {
        sheets = records.sorted(by: SheetRepository.isOrderedBefore)
        sheetIDs = Set(records.map(\.id))
        mostRecentSheetID = sheets.first?.id
    }

    private func add(_ record: SheetRecord) -> UUID {
        insert(record)
        mostRecentSheetID = record.id
        write(record)
        return record.id
    }

    private func insert(_ record: SheetRecord) {
        var updated = sheets
        updated.insert(record, at: insertionIndex(for: record, in: updated))
        sheets = updated
        sheetIDs.insert(record.id)
        if removedIDs.remove(record.id) != nil { storage.markRemoved(false, id: record.id) }
    }

    private func update(_ record: SheetRecord) {
        guard let index = sheets.firstIndex(where: { $0.id == record.id }) else { return }
        var updated = sheets
        updated.remove(at: index)
        updated.insert(record, at: insertionIndex(for: record, in: updated))
        sheets = updated
        scheduleWrite(record)
    }

    private func insertionIndex(for record: SheetRecord, in records: [SheetRecord]) -> Int {
        records.firstIndex { SheetRepository.isOrderedBefore(record, $0) } ?? records.endIndex
    }

    private func scheduleWrite(_ record: SheetRecord) {
        pendingWrites.add(record)
        scheduleFlush(after: .milliseconds(500))
    }

    private func scheduleFlush(after delay: Duration) {
        writeTask?.cancel()
        writeTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            self?.flush()
        }
    }
}

/// Changes sheet files on a serial background queue, in the order requested,
/// so a deletion always follows the writes that preceded it.
final class SheetStorage: Sendable {
    static let logger = Logger(subsystem: "com.atom.Eval", category: "Sheets")
    private let repository: SheetRepository?
    private let queue = DispatchQueue(label: "com.atom.Eval.sheets", qos: .utility)

    init(repository: SheetRepository?) {
        self.repository = repository
    }

    var isAvailable: Bool { repository != nil }

    /// Writes a sheet. A restored one leaves the deleted ones once its file is written.
    func save(_ record: SheetRecord, restoring deletedID: UUID?, completion: @escaping Completion) {
        perform("write", completion: completion) {
            try $0.save(record)
            if let deletedID { try? $0.removeDeleted(id: deletedID) }
        }
    }

    /// Writes the file of a deleted sheet, in place of its own unless the library holds it again.
    func keep(_ sheet: DeletedSheet, isInLibrary: Bool, completion: @escaping Completion) {
        perform("deletion", completion: completion) {
            if isInLibrary { try $0.keepDeleted(sheet) } else { try $0.moveToDeleted(sheet) }
        }
    }

    func delete(id: UUID) {
        perform("deletion") { try $0.delete(id: id) }
    }

    func removeDeleted(id: UUID) {
        perform("removal") { try $0.removeDeleted(id: id) }
    }

    func markRemoved(_ isRemoved: Bool, id: UUID) {
        perform("removal") { try $0.markRemoved(isRemoved, id: id) }
    }

    /// Whether a change could be made.
    typealias Completion = @MainActor @Sendable (Bool) -> Void

    private func perform(_ name: String, completion: Completion? = nil,
                         _ change: @escaping @Sendable (SheetRepository) throws -> Void) {
        guard let repository else { return }
        queue.async {
            var succeeded = true
            do {
                try change(repository)
            } catch {
                Self.logger.error("Sheet \(name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                succeeded = false
            }
            if let completion { Task { @MainActor [succeeded] in completion(succeeded) } }
        }
    }

    func waitUntilFinished() {
        queue.sync {}
    }
}

extension SheetRepository {
    /// Application Support/Sheets; nil when that folder is unavailable. There is
    /// no fallback to a temporary folder, which the system may empty at any time.
    static var standard: SheetRepository? {
        (try? SheetRepository.defaultDirectory()).map { SheetRepository(directory: $0) }
    }
}
