import Foundation
import XCTest
@testable import EvalCore

final class SheetStorageTests: XCTestCase {
    private var directory: URL!
    private var repository: SheetRepository!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SheetStorageTests-\(UUID().uuidString)", isDirectory: true)
        repository = SheetRepository(directory: directory)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: Deleted sheets

    func testADeletedSheetLeavesTheLibraryAndCanBeRestored() throws {
        let sheet = SheetRecord(customTitle: "Optique", source: "f = 5 cm")
        try repository.save(sheet)
        // The last edits may not be written yet.
        var edited = sheet
        edited.source = "f = 6 cm"
        edited.normalize()
        try repository.moveToDeleted(DeletedSheet(record: edited, deletedAt: now))

        XCTAssertTrue(repository.loadAll().isEmpty)
        let deleted = repository.loadDeleted(now: now)
        XCTAssertEqual(deleted.map(\.record.source), ["f = 6 cm"])
        XCTAssertEqual(deleted.first?.deletedAt, now)

        try repository.save(deleted[0].record)
        try repository.removeDeleted(id: sheet.id)
        XCTAssertEqual(repository.loadAll().map(\.id), [sheet.id])
        XCTAssertTrue(repository.loadDeleted(now: now).isEmpty)
    }

    func testADeletedSheetWithoutRoomForItsEditsMovesAsItIsUntilAnotherAttempt() throws {
        let sheet = SheetRecord(source: "f = 5 cm")
        try repository.save(sheet)
        try repository.keepDeleted(DeletedSheet(record: SheetRecord(source: "a = 1"), deletedAt: now))
        var edited = sheet
        edited.source = "f = 6 cm"
        edited.normalize()
        // Nothing can be written over a folder.
        let deleted = DeletedSheet(record: edited, deletedAt: now)
        let place = directory.appendingPathComponent("Deleted/\(Int(now.timeIntervalSince1970)) \(sheet.id.uuidString).json")
        try FileManager.default.createDirectory(at: place.appendingPathComponent("full"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try repository.moveToDeleted(deleted))
        XCTAssertEqual(repository.loadAll().map(\.source), ["f = 5 cm"], "nothing is lost")

        try FileManager.default.removeItem(at: place)
        try repository.moveToDeleted(deleted)
        XCTAssertTrue(repository.loadAll().isEmpty)
        XCTAssertEqual(Set(repository.loadDeleted(now: now).map(\.record.source)), ["f = 6 cm", "a = 1"])
    }

    func testADeletedSheetComesWithTheLibraryUnlessItWasRestored() throws {
        let sheet = SheetRecord(source: "a = 2", createdAt: now, modifiedAt: now)
        try repository.keepDeleted(DeletedSheet(record: sheet, deletedAt: now))
        func deleted(besides library: SheetRecord) -> [String] {
            repository.loadDeleted(besides: [library], now: now).map(\.record.source)
        }
        var other = sheet
        XCTAssertEqual(deleted(besides: other), [], "restored")
        other.modifiedAt = now.addingTimeInterval(60)
        XCTAssertEqual(deleted(besides: other), [], "restored, then edited")
        // An import brought an earlier version back.
        other.modifiedAt = now.addingTimeInterval(-60)
        XCTAssertEqual(deleted(besides: other), ["a = 2"])
        XCTAssertEqual(deleted(besides: SheetRecord(source: "b = 1")), ["a = 2"])
    }

    func testDeletedSheetsAreRemovedAfterThirtyDays() throws {
        let old = SheetRecord(source: "a = 1"), recent = SheetRecord(source: "b = 2")
        try repository.keepDeleted(DeletedSheet(record: old, deletedAt: now.addingTimeInterval(-30 * 86_400)))
        try repository.keepDeleted(DeletedSheet(record: recent, deletedAt: now.addingTimeInterval(-29 * 86_400)))
        XCTAssertEqual(repository.loadDeleted(now: now).map(\.record.source), ["b = 2"])
        // The expired one is gone, even for an earlier date.
        XCTAssertEqual(repository.loadDeleted(now: now.addingTimeInterval(-86_400)).map(\.record.source), ["b = 2"])
    }

    func testTheDaysLeftGoFromThirtyToOne() {
        let sheet = DeletedSheet(record: SheetRecord(source: ""), deletedAt: now)
        XCTAssertEqual(sheet.remainingDays(now: now), 30)
        XCTAssertEqual(sheet.remainingDays(now: now.addingTimeInterval(60)), 30)
        XCTAssertEqual(sheet.remainingDays(now: now.addingTimeInterval(86_400)), 29)
        XCTAssertEqual(sheet.remainingDays(now: now.addingTimeInterval(29.5 * 86_400)), 1)
        XCTAssertEqual(sheet.remainingDays(now: now.addingTimeInterval(40 * 86_400)), 1)
        // A clock set back does not promise more than 30 days.
        XCTAssertEqual(sheet.remainingDays(now: now.addingTimeInterval(-5 * 86_400)), 30)
    }

    func testDeletedSheetsComeLatestFirstAndOncePerSheet() throws {
        let sheet = SheetRecord(source: "a = 1"), other = SheetRecord(source: "b = 2")
        try repository.keepDeleted(DeletedSheet(record: sheet, deletedAt: now.addingTimeInterval(-100)))
        try repository.keepDeleted(DeletedSheet(record: other, deletedAt: now.addingTimeInterval(-50)))
        var later = sheet
        later.source = "a = 3"
        later.normalize()
        try repository.keepDeleted(DeletedSheet(record: later, deletedAt: now))
        XCTAssertEqual(repository.loadDeleted(now: now).map(\.record.source), ["a = 3", "b = 2"])
        try repository.removeDeleted(id: sheet.id)
        XCTAssertEqual(repository.loadDeleted(now: now).map(\.record.source), ["b = 2"])
    }

    func testDeletedSheetsAreNeitherSheetsNorUnreadableFiles() throws {
        try repository.keepDeleted(DeletedSheet(record: SheetRecord(source: "a = 1"), deletedAt: now))
        let contents = repository.load()
        XCTAssertTrue(contents.sheets.isEmpty)
        XCTAssertTrue(contents.unreadableFiles.isEmpty)
    }

    // MARK: Unreadable files

    func testUnreadableFilesAreReportedAndLeftUntouched() throws {
        let kept = SheetRecord(source: "x = 2")
        try repository.save(kept)
        let damaged = directory.appendingPathComponent("damaged.json")
        try Data("{".utf8).write(to: damaged)
        var future = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SheetRecord(source: "y = 1"))) as? [String: Any])
        future["schemaVersion"] = SheetRecord.currentSchemaVersion + 1
        future["source"] = ["not", "a", "text", "any more"]
        let newer = directory.appendingPathComponent("newer.json")
        try JSONSerialization.data(withJSONObject: future).write(to: newer)

        let contents = repository.load()
        XCTAssertEqual(contents.sheets.map(\.id), [kept.id])
        XCTAssertEqual(contents.unreadableFiles.map(\.url.lastPathComponent), ["damaged.json", "newer.json"])
        XCTAssertEqual(contents.unreadableFiles.map(\.isNewer), [false, true])
        XCTAssertTrue(FileManager.default.fileExists(atPath: damaged.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: newer.path))
    }

    func testAnAbsurdDateBecomesOneThatCanBeShown() throws {
        let sheet = SheetRecord(source: "x = 1", createdAt: now)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(sheet)) as? [String: Any])
        json["createdAt"] = 1e300
        json["modifiedAt"] = -1e300
        let read = try JSONDecoder().decode(SheetRecord.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(read.source, "x = 1")
        for date in [read.createdAt, read.modifiedAt] {
            XCTAssertLessThanOrEqual(abs(date.timeIntervalSince1970), 100_000_000_000)
        }
        XCTAssertEqual(try JSONDecoder().decode(SheetRecord.self, from: JSONEncoder().encode(sheet)), sheet)
    }

    // MARK: Writes that fail

    func testASheetWhoseWriteFailsWaitsForAnotherAttempt() {
        var queue = SheetWriteQueue()
        var sheet = SheetRecord(source: "x = 1")
        queue.add(sheet)
        XCTAssertEqual(queue.takeAll().map(\.id), [sheet.id])
        XCTAssertTrue(queue.isEmpty)

        XCTAssertTrue(queue.didFail(sheet), "the first failure is told")
        XCTAssertTrue(queue.hasFailures)
        XCTAssertEqual(queue.takeAll().map(\.source), ["x = 1"])
        XCTAssertFalse(queue.didFail(sheet), "the next ones are not")

        // An edit made meanwhile is not replaced by the older text.
        let older = sheet
        sheet.source = "x = 2"
        queue.add(sheet)
        queue.didFail(older)
        XCTAssertEqual(queue.takeAll().map(\.source), ["x = 2"])

        queue.didWrite(id: sheet.id)
        XCTAssertFalse(queue.hasFailures)
        XCTAssertTrue(queue.didFail(sheet), "a new problem is told again")
    }

    func testAttemptsAreMoreAndMoreSpaced() {
        var queue = SheetWriteQueue()
        let sheet = SheetRecord(source: "x = 1")
        var delays: [TimeInterval] = []
        for _ in 0..<8 {
            queue.didFail(sheet)
            delays.append(queue.retryDelay)
        }
        XCTAssertEqual(delays, [2, 4, 8, 16, 32, 60, 60, 60])
        queue.didWrite(id: sheet.id)
        queue.didFail(sheet)
        XCTAssertEqual(queue.retryDelay, 2)
    }

    func testADeletedSheetIsNotWrittenAgain() {
        var queue = SheetWriteQueue()
        let sheet = SheetRecord(source: "x = 1")
        queue.didFail(sheet)
        queue.remove(id: sheet.id)
        XCTAssertTrue(queue.isEmpty)
        XCTAssertFalse(queue.hasFailures)
    }

    func testADeletedSheetThatCannotBeKeptWaitsToo() {
        var queue = SheetWriteQueue()
        XCTAssertEqual(queue.retryDelay, 0, "nothing to try again")
        let sheet = DeletedSheet(record: SheetRecord(source: "x = 1"), deletedAt: now)
        queue.didFail(sheet)
        XCTAssertFalse(queue.isEmpty)
        XCTAssertFalse(queue.hasFailures, "every sheet of the library is written")
        XCTAssertEqual(queue.retryDelay, 2)
        XCTAssertEqual(queue.takeDeleted(), [sheet])
        XCTAssertTrue(queue.isEmpty)
        queue.didFail(sheet)
        XCTAssertEqual(queue.retryDelay, 4)

        // Restored, or removed for good.
        queue.removeDeleted(id: sheet.id)
        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual(queue.retryDelay, 0)
    }

    // MARK: Files to share

    func testAnArchiveRoundTripKeepsTheSheets() throws {
        let sheets = [SheetRecord(customTitle: "Optique", folder: "Terminale", source: "f = 5 cm\n1 / f ="),
                      SheetRecord(source: "# Chute\ng = 9,81 m/s²")]
        let data = try SheetArchive(sheets: sheets).data()
        XCTAssertEqual(try SheetArchive.sheets(in: data, fileName: "Eval.json"), sheets)
    }

    func testTheFileOfOneSheetCanBeImported() throws {
        let sheet = SheetRecord(source: "x = 2")
        try repository.save(sheet)
        let data = try Data(contentsOf: repository.fileURL(for: sheet.id))
        XCTAssertEqual(try SheetArchive.sheets(in: data, fileName: "sheet.json"), [sheet])
    }

    func testATextBecomesASheetNamedAfterItsFile() throws {
        let sheets = try SheetArchive.sheets(in: Data("v = 12 m/s\r\nt = 3 s\r\nv * t =\r\n".utf8), fileName: "Vitesse moyenne.txt")
        XCTAssertEqual(sheets.map(\.source), ["v = 12 m/s\nt = 3 s\nv * t ="])
        XCTAssertEqual(sheets.map(\.displayTitle), ["Vitesse moyenne"])
        // Its own title comes first.
        XCTAssertEqual(try SheetArchive.sheets(in: Data("# Énergie\nx = 1".utf8), fileName: "a.txt").map(\.displayTitle), ["Énergie"])
        // Some editors start a text with an invisible mark.
        XCTAssertEqual(try SheetArchive.sheets(in: Data("\u{FEFF}# Énergie\nx = 1".utf8), fileName: "a.txt").map(\.source), ["# Énergie\nx = 1"])
    }

    func testOtherFilesAreRefused() throws {
        for data in [Data(), Data("  \n ".utf8), Data([0xFF, 0xD8, 0xFF, 0xE0]), Data("{\"a\": 1}".utf8), Data("a\0b".utf8)] {
            XCTAssertThrowsError(try SheetArchive.sheets(in: data, fileName: "x")) {
                XCTAssertEqual($0 as? SheetArchive.ReadingError, .unreadable)
            }
        }
        XCTAssertThrowsError(try SheetArchive.sheets(in: Data("{\"version\": 99, \"sheets\": []}".utf8), fileName: "x")) {
            XCTAssertEqual($0 as? SheetArchive.ReadingError, .newerVersion)
        }
    }

    func testAnImportNeverReplacesASheet() throws {
        let same = SheetRecord(source: "x = 1"), changed = SheetRecord(customTitle: "Essai", source: "y = 1")
        var older = changed
        older.source = "y = 0"
        older.normalize()
        let new = SheetRecord(source: "z = 1")
        let added = SheetArchive.additions(from: [same, older, new, new], to: [same, changed])
        XCTAssertEqual(added.map(\.source), ["y = 0", "z = 1"])
        XCTAssertNotEqual(added[0].id, changed.id)
        XCTAssertEqual(added[0].displayTitle, "Essai – copie")
        XCTAssertEqual(added[1].id, new.id)
    }

    func testTheFileNameCarriesTheDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(SheetArchive.fileName(on: Date(timeIntervalSince1970: 1_798_272_000), calendar: calendar), "Eval 2026-12-26")
    }

    // MARK: Folders and order

    func testAFolderIsKeptByTheFileTheCopyAndTheSession() throws {
        let sheet = SheetRecord(customTitle: "Optique", folder: "Terminale", source: "f = 5 cm")
        try repository.save(sheet)
        XCTAssertEqual(repository.loadAll().first?.folder, "Terminale")
        XCTAssertEqual(sheet.duplicate().folder, "Terminale")
        XCTAssertEqual(sheet.snapshot().folder, "Terminale")
        // A sheet without a folder has the same file as before.
        let encoded = try JSONEncoder().encode(SheetRecord(source: "x = 1"))
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("folder"))
    }

    func testASnapshotKeepsTheTitleTheSheetHad() {
        let sheet = SheetRecord(source: "# Énergie\nx = 1", modifiedAt: now)
        let kept = sheet.snapshot()
        XCTAssertNotEqual(kept.id, sheet.id)
        XCTAssertEqual(kept.displayTitle, "Énergie")
        XCTAssertEqual(kept.source, sheet.source)
        XCTAssertEqual(kept.modifiedAt, now)
        // Restored, it still takes its title from its note.
        XCTAssertNil(kept.customTitle)
        XCTAssertEqual(SheetRecord(customTitle: "Optique", source: "").snapshot().displayTitle, "Optique")
    }

    func testOnlyANewSheetLeftEmptyIsUntouched() {
        XCTAssertTrue(SheetRecord(source: "", createdAt: now).isUntouched)
        XCTAssertFalse(SheetRecord(source: "x = 1", createdAt: now).isUntouched)
        XCTAssertFalse(SheetRecord(customTitle: "Optique", source: "", createdAt: now).isUntouched)
        // A sheet that was cleared keeps its place.
        XCTAssertFalse(SheetRecord(source: "", createdAt: now, modifiedAt: now.addingTimeInterval(60)).isUntouched)
    }

    func testSheetsAreSortedByDateOrByTitle() {
        let a = SheetRecord(customTitle: "Exercice 10", source: "", createdAt: now, modifiedAt: now.addingTimeInterval(30))
        let b = SheetRecord(customTitle: "exercice 2", source: "", createdAt: now.addingTimeInterval(10), modifiedAt: now.addingTimeInterval(20))
        let c = SheetRecord(customTitle: "Énergie", source: "", createdAt: now.addingTimeInterval(5), modifiedAt: now.addingTimeInterval(40))
        func titles(_ order: SheetOrder) -> [String] { order.sorted([a, b, c]).map(\.displayTitle) }
        XCTAssertEqual(titles(.modified), ["Énergie", "Exercice 10", "exercice 2"])
        XCTAssertEqual(titles(.created), ["exercice 2", "Énergie", "Exercice 10"])
        XCTAssertEqual(titles(.title), ["Énergie", "exercice 2", "Exercice 10"])
    }
}
