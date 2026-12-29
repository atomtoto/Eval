import Foundation

/// Stores each sheet as one JSON file named after its identifier, and the sheets deleted
/// in the last 30 days in a subfolder. Writes are atomic. A file that cannot be read
/// never fails the library: it stays where it is, and `load()` reports it.
public struct SheetRepository: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// Application Support/Sheets in the user domain.
    public static func defaultDirectory() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
            .appendingPathComponent("Sheets", isDirectory: true)
    }

    public func fileURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    /// What the folder holds.
    public struct Contents: Sendable {
        /// Most recently modified first.
        public var sheets: [SheetRecord]
        public var unreadableFiles: [UnreadableFile]
    }

    /// The file of a sheet that this version of Eval cannot open. It is left untouched.
    public struct UnreadableFile: Identifiable, Hashable, Sendable {
        public let url: URL
        /// True when a later version of Eval wrote it, false when it is damaged.
        public let isNewer: Bool

        public var id: URL { url }
    }

    /// Every sheet of the folder, and the files that could not be read.
    public func load() -> Contents {
        var records: [UUID: SheetRecord] = [:]
        var unreadable: [UnreadableFile] = []
        for file in Self.files(in: directory) {
            guard let data = try? Data(contentsOf: file) else {
                unreadable.append(UnreadableFile(url: file, isNewer: false))
                continue
            }
            switch Self.reading(data) {
            case .success(let record):
                // A copied file may repeat an identifier; keep its latest version.
                if let existing = records[record.id], existing.modifiedAt >= record.modifiedAt { continue }
                records[record.id] = record
            case .failure(let failure):
                unreadable.append(UnreadableFile(url: file, isNewer: failure == .newerVersion))
            }
        }
        return Contents(sheets: records.values.sorted(by: Self.isOrderedBefore),
                        unreadableFiles: unreadable.sorted { $0.url.lastPathComponent < $1.url.lastPathComponent })
    }

    /// Every readable sheet, most recently modified first.
    public func loadAll() -> [SheetRecord] { load().sheets }

    enum ReadingFailure: Error, Equatable {
        case damaged, newerVersion
    }

    /// The sheet of a file, or why it cannot be read.
    static func reading(_ data: Data) -> Result<SheetRecord, ReadingFailure> {
        struct Version: Decodable { let schemaVersion: Int? }
        let decoder = JSONDecoder()
        if let version = try? decoder.decode(Version.self, from: data).schemaVersion,
           version > SheetRecord.currentSchemaVersion { return .failure(.newerVersion) }
        guard let record = try? decoder.decode(SheetRecord.self, from: data) else { return .failure(.damaged) }
        return .success(record)
    }

    private static func files(in directory: URL) -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        return (files ?? []).filter { $0.pathExtension == "json" }
    }

    public func save(_ record: SheetRecord) throws {
        try Self.write(record, to: fileURL(for: record.id), in: directory)
    }

    private static func write(_ record: SheetRecord, to file: URL, in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data(for: record).write(to: file, options: .atomic)
    }

    static func data(for record: SheetRecord) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(record)
    }

    /// Removing a sheet that has no file is not an error.
    public func delete(id: UUID) throws {
        try Self.remove(fileURL(for: id))
    }

    private static func remove(_ file: URL) throws {
        do {
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }

    /// Most recently modified first; creation order then identity break ties.
    public static func isOrderedBefore(_ lhs: SheetRecord, _ rhs: SheetRecord) -> Bool {
        if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt > rhs.modifiedAt }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

// MARK: - Deleted sheets

/// A sheet deleted in the last 30 days, or what a sheet held before it was cleared.
public struct DeletedSheet: Identifiable, Sendable, Equatable {
    public let record: SheetRecord
    public let deletedAt: Date

    public var id: UUID { record.id }

    public init(record: SheetRecord, deletedAt: Date) {
        self.record = record
        // The name of its file keeps whole seconds.
        self.deletedAt = Date(timeIntervalSince1970: deletedAt.timeIntervalSince1970.rounded(.down))
    }

    /// The days left before the sheet is removed for good, from 1 to 30.
    public func remainingDays(now: Date = Date()) -> Int {
        let days = (deletedAt.addingTimeInterval(SheetRepository.retention).timeIntervalSince(now) / 86_400).rounded(.up)
        return min(max(Int(days), 1), SheetRepository.retentionDays)
    }
}

extension SheetRepository {
    public static let retentionDays = 30
    static let retention = TimeInterval(retentionDays) * 86_400

    /// Earlier versions of Eval ignore this folder.
    private var deletedDirectory: URL { directory.appendingPathComponent("Deleted", isDirectory: true) }

    /// `1798272000 5F0C….json`: the date of the deletion, then the sheet.
    private func deletedFileURL(_ sheet: DeletedSheet) -> URL {
        deletedDirectory.appendingPathComponent("\(Int(sheet.deletedAt.timeIntervalSince1970)) \(sheet.id.uuidString).json")
    }

    /// Moves a sheet to the deleted ones, with the edits that its file may lack. Without room
    /// for them this throws, once its file has moved as it is: another attempt adds them.
    public func moveToDeleted(_ sheet: DeletedSheet) throws {
        do {
            try keepDeleted(sheet)
        } catch {
            try? FileManager.default.moveItem(at: fileURL(for: sheet.id), to: deletedFileURL(sheet))
            throw error
        }
        try delete(id: sheet.id)
    }

    /// Adds a sheet to the deleted ones without touching its file.
    public func keepDeleted(_ sheet: DeletedSheet) throws {
        try Self.write(sheet.record, to: deletedFileURL(sheet), in: deletedDirectory)
    }

    /// The sheets deleted in the last 30 days, latest first. Older ones are removed. One that
    /// the library holds again, as recent or more, was restored: it is left out.
    public func loadDeleted(besides library: [SheetRecord] = [], now: Date = Date()) -> [DeletedSheet] {
        let restored = Dictionary(library.map { ($0.id, $0.modifiedAt) }, uniquingKeysWith: max)
        var sheets: [UUID: DeletedSheet] = [:]
        for file in Self.files(in: deletedDirectory) {
            guard let seconds = file.lastPathComponent.split(separator: " ").first.flatMap({ TimeInterval($0) }) else { continue }
            let date = Date(timeIntervalSince1970: seconds)
            guard now.timeIntervalSince(date) < Self.retention else {
                try? Self.remove(file)
                continue
            }
            guard let data = try? Data(contentsOf: file), case .success(let record) = Self.reading(data) else { continue }
            if let restoredAt = restored[record.id], restoredAt >= record.modifiedAt { continue }
            if let existing = sheets[record.id], existing.deletedAt >= date { continue }
            sheets[record.id] = DeletedSheet(record: record, deletedAt: date)
        }
        return sheets.values.sorted { ($0.deletedAt, $0.id.uuidString) > ($1.deletedAt, $1.id.uuidString) }
    }

    /// Removes a sheet from the deleted ones, for good or because it was restored.
    public func removeDeleted(id: UUID) throws {
        for file in Self.files(in: deletedDirectory) where file.lastPathComponent.contains(id.uuidString) {
            try Self.remove(file)
        }
    }
}

// MARK: - Pending writes

/// The sheets waiting to be written. One whose write fails stays here, with its latest
/// edits, until another attempt succeeds. So does a deleted one that could not be kept.
public struct SheetWriteQueue: Sendable {
    private var pending: [UUID: SheetRecord] = [:]
    private var pendingDeleted: [UUID: DeletedSheet] = [:]
    private var failed: Set<UUID> = []
    private var failedAttempts = 0

    public init() {}

    public var isEmpty: Bool { pending.isEmpty && pendingDeleted.isEmpty }
    /// Whether the last write of a sheet of the library failed.
    public var hasFailures: Bool { !failed.isEmpty }

    /// The pause before another attempt, longer and longer: 2 s, 4 s, 8 s, up to a minute.
    /// 0 when none is needed.
    public var retryDelay: TimeInterval { failedAttempts == 0 ? 0 : min(60, pow(2, Double(min(failedAttempts, 10)))) }

    public mutating func add(_ record: SheetRecord) { pending[record.id] = record }

    /// Forgets a sheet that was deleted.
    public mutating func remove(id: UUID) {
        pending[id] = nil
        didWrite(id: id)
    }

    /// Forgets a deleted sheet that was restored, or removed for good.
    public mutating func removeDeleted(id: UUID) {
        pendingDeleted[id] = nil
        resetAttempts()
    }

    /// The sheets to write now. They leave the queue until a write fails or a sheet changes.
    public mutating func takeAll() -> [SheetRecord] {
        defer { pending.removeAll() }
        return pending.values.sorted { $0.modifiedAt < $1.modifiedAt }
    }

    /// The deleted sheets to keep now, before the others are written.
    public mutating func takeDeleted() -> [DeletedSheet] {
        defer { pendingDeleted.removeAll() }
        return pendingDeleted.values.sorted { $0.deletedAt < $1.deletedAt }
    }

    public mutating func didWrite(id: UUID) {
        failed.remove(id)
        resetAttempts()
    }

    private mutating func resetAttempts() {
        if failed.isEmpty && pendingDeleted.isEmpty { failedAttempts = 0 }
    }

    /// Keeps a sheet whose write failed, unless it changed since. Returns true for the
    /// first failure since every sheet was written, which is worth telling.
    @discardableResult
    public mutating func didFail(_ record: SheetRecord) -> Bool {
        let isFirst = failed.isEmpty
        if pending[record.id] == nil { pending[record.id] = record }
        failed.insert(record.id)
        failedAttempts += 1
        return isFirst
    }

    /// Keeps a deleted sheet whose file could not be written.
    public mutating func didFail(_ sheet: DeletedSheet) {
        pendingDeleted[sheet.id] = sheet
        failedAttempts += 1
    }
}
