import Foundation

/// What a device, or iCloud, holds of a sheet.
public enum SyncedSheet: Sendable, Equatable {
    case present(SheetRecord)
    /// Among the recently deleted ones.
    case deleted(DeletedSheet)
    /// Removed for good. It is written down, so that a device that was away does not bring the sheet back.
    case removed

    var record: SheetRecord? {
        switch self {
        case .present(let record): record
        case .deleted(let sheet): sheet.record
        case .removed: nil
        }
    }

    /// Short text that changes with the state, the same on every device.
    public var fingerprint: String {
        switch self {
        case .present(let record): "present " + Self.hash(record)
        case .deleted(let sheet): "deleted \(Int(sheet.deletedAt.timeIntervalSince1970)) " + Self.hash(sheet.record)
        case .removed: "removed"
        }
    }

    /// FNV-1a: `Hasher` gives other values at each launch.
    private static func hash(_ record: SheetRecord) -> String {
        guard let data = try? SheetRepository.data(for: record) else { return "?" }
        let value = data.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        return String(value, radix: 16)
    }
}

/// Brings the sheets of a device and those of iCloud together. Each side is compared with what both
/// held after the last pass: the side that changed wins. A sheet that is merely missing on one side is
/// never deleted from the other one: a deletion is always written down.
public enum SheetSync {
    public struct Plan: Sendable, Equatable {
        public var toDevice: [UUID: SyncedSheet] = [:]
        public var toCloud: [UUID: SyncedSheet] = [:]
        /// What a sheet changed on both sides held on the side set aside, kept among the recently deleted ones.
        public var copies: [UUID: DeletedSheet] = [:]
        /// The fingerprints both sides share once the plan is carried out.
        public var agreed: [UUID: String] = [:]

        public init() {}
    }

    /// - Parameters:
    ///   - unknown: Sheets left alone for now: a file still to download, or that this version cannot read.
    ///   - agreed: The `agreed` of the last plan carried out, empty for another iCloud account.
    public static func plan(device: [UUID: SyncedSheet], cloud: [UUID: SyncedSheet], unknown: Set<UUID> = [],
                            agreed: [UUID: String], now: Date = Date()) -> Plan {
        var plan = Plan()
        for id in Set(device.keys).union(cloud.keys) {
            guard !unknown.contains(id) else {
                plan.agreed[id] = agreed[id]
                continue
            }
            let last = agreed[id]
            var kept: SyncedSheet
            switch (device[id], cloud[id]) {
            case (nil, nil): continue
            case (let mine?, nil):
                // A new sheet left blank goes away by itself, and nobody knows a sheet that was never sent.
                if case .present(let record) = mine, record.isUntouched { continue }
                if mine == .removed, last == nil { continue }
                kept = mine
            case (nil, let theirs?):
                kept = theirs
            case (let mine?, let theirs?):
                let (mark, theirMark) = (mine.fingerprint, theirs.fingerprint)
                if mark == theirMark || last == mark {
                    kept = theirs
                } else if last == theirMark {
                    kept = mine
                } else {
                    let (winner, other) = resolve(mine, theirs, isFirstMeeting: last == nil)
                    kept = winner
                    if let other { plan.copies[id] = DeletedSheet(record: other.snapshot(), deletedAt: now) }
                }
            }
            if case .deleted(let sheet) = kept, now.timeIntervalSince(sheet.deletedAt) >= SheetRepository.retention {
                kept = .removed
            }
            let mark = kept.fingerprint
            plan.agreed[id] = mark
            if cloud[id]?.fingerprint != mark { plan.toCloud[id] = kept }
            if device[id]?.fingerprint != mark, device[id] != nil || kept != .removed { plan.toDevice[id] = kept }
        }
        return plan
    }

    /// Two states of one sheet, written by devices that acted at the same time: the one kept, and
    /// what the other held, when its text would be lost.
    public static func merged(_ one: SyncedSheet, _ other: SyncedSheet) -> (state: SyncedSheet, lost: SheetRecord?) {
        let (winner, lost) = resolve(one, other, isFirstMeeting: false)
        return (winner, lost)
    }

    /// The state kept of a sheet changed on both sides, and the text that would be lost with the other one.
    /// The result is the same whichever side asks.
    private static func resolve(_ mine: SyncedSheet, _ theirs: SyncedSheet, isFirstMeeting: Bool)
        -> (winner: SyncedSheet, other: SheetRecord?) {
        switch (mine, theirs) {
        case (.present(let mine), .present(let theirs)):
            // The example of a first launch gives way to the same one, already edited elsewhere.
            if isFirstMeeting, mine.isAsCreated || theirs.isAsCreated {
                return (.present(mine.isAsCreated ? theirs : mine), nil)
            }
            let (winner, other) = isLater(mine, theirs) ? (mine, theirs) : (theirs, mine)
            return (.present(winner), lost(other, besides: winner))
        case (.present(let record), .deleted(let sheet)), (.deleted(let sheet), .present(let record)):
            if isFirstMeeting && record.isAsCreated { return (.deleted(sheet), nil) }
            if record.modifiedAt > sheet.deletedAt { return (.present(record), lost(sheet.record, besides: record)) }
            let (latest, other) = isLater(record, sheet.record) ? (record, sheet.record) : (sheet.record, record)
            return (.deleted(DeletedSheet(record: latest, deletedAt: sheet.deletedAt)), lost(other, besides: latest))
        case (.present(let record), .removed), (.removed, .present(let record)):
            return (isFirstMeeting && record.isAsCreated ? .removed : .present(record), nil)
        case (.deleted(let mine), .deleted(let theirs)):
            let isMine = isLater(mine.record, theirs.record)
            let (latest, other) = isMine ? (mine.record, theirs.record) : (theirs.record, mine.record)
            return (.deleted(DeletedSheet(record: latest, deletedAt: max(mine.deletedAt, theirs.deletedAt))),
                    lost(other, besides: latest))
        case (.removed, _), (_, .removed):
            return (.removed, nil)
        }
    }

    /// The sheet set aside, when it holds a text that the one kept does not.
    private static func lost(_ other: SheetRecord, besides kept: SheetRecord) -> SheetRecord? {
        kept.source != other.source && other.source.contains { !$0.isWhitespace } ? other : nil
    }

    private static func isLater(_ lhs: SheetRecord, _ rhs: SheetRecord) -> Bool {
        if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt > rhs.modifiedAt }
        return SyncedSheet.present(lhs).fingerprint > SyncedSheet.present(rhs).fingerprint
    }
}

private extension SheetRecord {
    /// True for a sheet that nobody has edited yet, such as the example of the first launch.
    var isAsCreated: Bool { modifiedAt == createdAt }
}

// MARK: - Files

extension SheetRepository {
    /// Where the state of a sheet is written, on the device as in iCloud: `ID.json`,
    /// `Deleted/DATE ID.json` or `Removed/ID`.
    public struct SyncedFile: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case present, deleted(Date), removed
        }

        public let id: UUID
        public let kind: Kind

        public init(id: UUID, state: SyncedSheet) {
            self.id = id
            kind = switch state {
            case .present: .present
            case .deleted(let sheet): .deleted(sheet.deletedAt)
            case .removed: .removed
            }
        }

        /// Nil for a path that Eval did not write.
        public init?(path: String) {
            let parts = path.split(separator: "/").map(String.init)
            guard let name = parts.last else { return nil }
            switch (parts.count, parts.first) {
            case (1, _):
                guard name.hasSuffix(".json"), let id = UUID(uuidString: String(name.dropLast(5))) else { return nil }
                self.id = id
                kind = .present
            case (2, "Deleted"):
                let words = name.split(separator: " ")
                guard words.count == 2, let seconds = TimeInterval(words[0]), seconds.isFinite, words[1].hasSuffix(".json"),
                      let id = UUID(uuidString: String(words[1].dropLast(5))) else { return nil }
                self.id = id
                kind = .deleted(Date(timeIntervalSince1970: seconds))
            case (2, "Removed"):
                guard let id = UUID(uuidString: name) else { return nil }
                self.id = id
                kind = .removed
            default:
                return nil
            }
        }

        public var path: String {
            switch kind {
            case .present: "\(id.uuidString).json"
            case .deleted(let date): "Deleted/\(Int(date.timeIntervalSince1970)) \(id.uuidString).json"
            case .removed: "Removed/\(id.uuidString)"
            }
        }

        /// The state that the file describes, or why it cannot be read.
        public func state(from data: Data) -> SyncedSheet? {
            if kind == .removed { return .removed }
            guard case .success(let record) = SheetRepository.reading(data), record.id == id else { return nil }
            if case .deleted(let date) = kind { return .deleted(DeletedSheet(record: record, deletedAt: date)) }
            return .present(record)
        }
    }

    /// The content of the file of a state.
    public static func data(for state: SyncedSheet) throws -> Data {
        try state.record.map(data(for:)) ?? Data("removed\n".utf8)
    }

    /// The sheets removed for good on this device, to tell iCloud.
    public func loadRemoved() -> Set<UUID> {
        let names = try? FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("Removed").path)
        return Set((names ?? []).compactMap(UUID.init(uuidString:)))
    }

    /// Writes down that a sheet was removed for good, or no longer is.
    public func markRemoved(_ isRemoved: Bool, id: UUID) throws {
        let file = directory.appendingPathComponent(SyncedFile(id: id, state: .removed).path)
        if isRemoved {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.data(for: .removed).write(to: file, options: .atomic)
        } else if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }
}
