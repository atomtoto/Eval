import Foundation

/// A file that holds sheets, to keep a copy of them or to take them to another device.
public struct SheetArchive: Codable, Sendable, Equatable {
    static let currentVersion = 1

    let version: Int
    public let sheets: [SheetRecord]

    public init(sheets: [SheetRecord]) {
        version = Self.currentVersion
        self.sheets = sheets
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// The name offered for the file: « Eval 2026-12-26 ».
    public static func fileName(on date: Date = Date(), calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "Eval %04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    public enum ReadingError: Error, Equatable {
        /// Neither sheets of Eval nor a text.
        case unreadable
        /// Written by a later version of Eval.
        case newerVersion
    }

    /// The sheets of a file: an archive, the file of one sheet, or a text, whose lines make
    /// a sheet named after the file.
    public static func sheets(in data: Data, fileName: String) throws -> [SheetRecord] {
        struct Header: Decodable { let version: Int? }
        let decoder = JSONDecoder()
        if let version = try? decoder.decode(Header.self, from: data).version {
            guard version <= currentVersion else { throw ReadingError.newerVersion }
            guard let archive = try? decoder.decode(SheetArchive.self, from: data) else { throw ReadingError.unreadable }
            return archive.sheets
        }
        switch SheetRepository.reading(data) {
        case .success(let record): return [record]
        case .failure(.newerVersion): throw ReadingError.newerVersion
        case .failure(.damaged): break
        }
        guard data.count <= 1_000_000, let text = String(data: data, encoding: .utf8), !text.contains("\0"),
              text.first(where: { !$0.isWhitespace }) != "{" else { throw ReadingError.unreadable }
        // Some editors start a text with an invisible mark.
        let source = text.drop { $0 == "\u{FEFF}" }.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { throw ReadingError.unreadable }
        let name = (fileName as NSString).deletingPathExtension.trimmingCharacters(in: .whitespaces)
        return [SheetRecord(customTitle: SheetRecord.noteTitle(in: source) == nil && !name.isEmpty ? name : nil, source: source)]
    }

    /// The imported sheets to add to `existing`. One already there is left out; one that
    /// differs from the sheet of the same identity comes as a copy, so nothing is replaced.
    public static func additions(from imported: [SheetRecord], to existing: [SheetRecord]) -> [SheetRecord] {
        var known = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var added: [SheetRecord] = []
        for sheet in imported {
            guard let same = known[sheet.id] else {
                known[sheet.id] = sheet
                added.append(sheet)
                continue
            }
            let isPresent = same.source == sheet.source && same.displayTitle == sheet.displayTitle
            if !isPresent { added.append(sheet.duplicate()) }
        }
        return added
    }
}

/// The order of the sheet list.
public enum SheetOrder: String, CaseIterable, Identifiable, Sendable {
    case modified, created, title

    public var id: String { rawValue }

    public func sorted(_ sheets: [SheetRecord]) -> [SheetRecord] {
        switch self {
        case .modified: sheets.sorted(by: SheetRepository.isOrderedBefore)
        case .created: sheets.sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
        case .title:
            sheets.map { (title: $0.displayTitle, sheet: $0) }.sorted { lhs, rhs in
                switch lhs.title.localizedStandardCompare(rhs.title) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: SheetRepository.isOrderedBefore(lhs.sheet, rhs.sheet)
                }
            }.map(\.sheet)
        }
    }
}
