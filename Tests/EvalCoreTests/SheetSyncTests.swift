import XCTest
@testable import EvalCore

final class SheetSyncTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_000_000)

    private func sheet(_ source: String, id: UUID = UUID(), created: TimeInterval = 0, modified: TimeInterval = 10) -> SheetRecord {
        SheetRecord(id: id, source: source, createdAt: start.addingTimeInterval(created),
                    modifiedAt: start.addingTimeInterval(modified))
    }

    /// A device, or iCloud, with the changes of a person.
    private struct Side {
        var sheets: [UUID: SyncedSheet] = [:]
        var agreed: [UUID: String] = [:]

        mutating func sync(with cloud: inout [UUID: SyncedSheet], unknown: Set<UUID> = [], now: Date) {
            let plan = SheetSync.plan(device: sheets, cloud: cloud, unknown: unknown, agreed: agreed, now: now)
            sheets.merge(plan.toDevice) { $1 }
            for copy in plan.copies.values { sheets[copy.id] = .deleted(copy) }
            cloud.merge(plan.toCloud) { $1 }
            agreed = plan.agreed
        }

        var texts: Set<String> { Set(sheets.values.compactMap { $0.record?.source }) }
    }

    func testSheetReachesTheOtherDeviceWithItsEditsAndDeletion() {
        let id = UUID()
        var cloud: [UUID: SyncedSheet] = [:], phone = Side(), pad = Side()
        phone.sheets[id] = .present(sheet("m = 1 kg", id: id))
        phone.sync(with: &cloud, now: start)
        pad.sync(with: &cloud, now: start)
        XCTAssertEqual(pad.sheets, phone.sheets)

        pad.sheets[id] = .present(sheet("m = 2 kg", id: id, modified: 20))
        pad.sync(with: &cloud, now: start)
        phone.sync(with: &cloud, now: start)
        XCTAssertEqual(phone.texts, ["m = 2 kg"])

        phone.sheets[id] = .deleted(DeletedSheet(record: sheet("m = 2 kg", id: id, modified: 20), deletedAt: start.addingTimeInterval(30)))
        phone.sync(with: &cloud, now: start)
        pad.sync(with: &cloud, now: start)
        XCTAssertEqual(pad.sheets, phone.sheets)

        // Restored, a sheet keeps its date: it still comes back everywhere.
        let restored = sheet("m = 2 kg", id: id, modified: 20)
        pad.sheets[id] = .present(restored)
        pad.sync(with: &cloud, now: start)
        phone.sync(with: &cloud, now: start)
        XCTAssertEqual(phone.sheets[id], .present(restored))
    }

    func testMissingSheetIsNeverDeleted() {
        let record = sheet("a = 1")
        var phone = Side(sheets: [record.id: .present(record)])
        var cloud: [UUID: SyncedSheet] = [:]
        phone.sync(with: &cloud, now: start)
        // iCloud was emptied, or has not listed its files yet.
        cloud = [:]
        phone.sync(with: &cloud, now: start)
        XCTAssertEqual(phone.sheets, [record.id: .present(record)])
        XCTAssertEqual(cloud, phone.sheets)
        // The app was reinstalled.
        phone = Side()
        phone.sync(with: &cloud, now: start)
        XCTAssertEqual(phone.sheets, cloud)
    }

    func testUnknownSheetIsLeftAlone() {
        let record = sheet("a = 1")
        var cloud: [UUID: SyncedSheet] = [:], phone = Side(sheets: [record.id: .present(record)])
        phone.sync(with: &cloud, now: start)
        let agreed = phone.agreed
        cloud = [:]
        phone.sync(with: &cloud, unknown: [record.id], now: start)
        XCTAssertEqual(cloud, [:])
        XCTAssertEqual(phone.agreed, agreed)
    }

    func testBothSidesEditedKeepsTheOtherTextAmongDeletedSheets() throws {
        let id = UUID()
        var cloud: [UUID: SyncedSheet] = [id: .present(sheet("a = 1", id: id))], phone = Side(), pad = Side()
        phone.sync(with: &cloud, now: start)
        pad.sync(with: &cloud, now: start)
        phone.sheets[id] = .present(sheet("a = 2", id: id, modified: 20))
        let latest = sheet("a = 3", id: id, modified: 30)
        pad.sheets[id] = .present(latest)
        pad.sync(with: &cloud, now: start)
        phone.sync(with: &cloud, now: start)
        XCTAssertEqual(phone.sheets[id], .present(latest))
        XCTAssertEqual(phone.texts, ["a = 2", "a = 3"])
        phone.sync(with: &cloud, now: start)
        pad.sync(with: &cloud, now: start)
        XCTAssertEqual(pad.sheets, phone.sheets)
        XCTAssertEqual(pad.sheets.count, 2, "one copy, not one per device")
    }

    func testSheetEditedAfterItsDeletionElsewhereStays() {
        let id = UUID()
        var cloud: [UUID: SyncedSheet] = [id: .present(sheet("a = 1", id: id))], phone = Side(), pad = Side()
        phone.sync(with: &cloud, now: start)
        pad.sync(with: &cloud, now: start)
        phone.sheets[id] = .removed
        phone.sync(with: &cloud, now: start)
        let edited = sheet("a = 2", id: id, modified: 50)
        pad.sheets[id] = .present(edited)
        pad.sync(with: &cloud, now: start)
        phone.sync(with: &cloud, now: start)
        XCTAssertEqual(phone.sheets[id], .present(edited))
    }

    func testSheetRemovedForGoodDoesNotComeBackFromADeviceThatWasAway() {
        let id = UUID()
        var cloud: [UUID: SyncedSheet] = [id: .present(sheet("a = 1", id: id))], phone = Side(), pad = Side()
        phone.sync(with: &cloud, now: start)
        pad.sync(with: &cloud, now: start)
        phone.sheets[id] = .deleted(DeletedSheet(record: sheet("a = 1", id: id), deletedAt: start))
        phone.sync(with: &cloud, now: start)
        // The 30 days are over, on a device that has already dropped the file.
        phone.sheets[id] = nil
        phone.sync(with: &cloud, now: start.addingTimeInterval(31 * 86_400))
        XCTAssertNil(phone.sheets[id])
        XCTAssertEqual(cloud[id], .removed)
        pad.sync(with: &cloud, now: start.addingTimeInterval(60 * 86_400))
        XCTAssertEqual(pad.sheets[id], .removed)
    }

    func testFirstLaunchExampleGivesWayToTheEditedOne() {
        let id = UUID()
        let example = sheet("E = 1", id: id, created: 100, modified: 100)
        for other in [SyncedSheet.present(sheet("E = 2", id: id, modified: 20)), .removed,
                      .deleted(DeletedSheet(record: sheet("E = 1", id: id), deletedAt: start))] {
            var cloud = [id: other], pad = Side(sheets: [id: .present(example)])
            pad.sync(with: &cloud, now: start)
            XCTAssertEqual(pad.sheets, [id: other])
            XCTAssertEqual(cloud, [id: other])
        }
    }

    func testBlankNewSheetIsNotSent() {
        let blank = SheetRecord(source: "", createdAt: start)
        XCTAssertEqual(SheetSync.plan(device: [blank.id: .present(blank)], cloud: [:], agreed: [:]), SheetSync.Plan())
        XCTAssertEqual(SheetSync.plan(device: [blank.id: .removed], cloud: [:], agreed: [:]), SheetSync.Plan())
    }

    /// Three devices edit, delete, restore and remove at random, often offline: they always end with the
    /// same sheets, and no text that a device showed is lost unless it was removed for good.
    func testRandomDevicesAgreeWithoutLosingAText() {
        for seed in 0..<400 {
            var random = Generator(state: UInt64(seed) &* 7919 + 1)
            var clock: TimeInterval = 0, cloud: [UUID: SyncedSheet] = [:], removed: Set<UUID> = []
            var devices = [Side(), Side(), Side()]
            for step in 0..<60 {
                clock += 1
                let now = start.addingTimeInterval(clock), device = Int.random(in: 0..<3, using: &random)
                let ids = devices[device].sheets.keys.sorted { $0.uuidString < $1.uuidString }
                let id = ids.randomElement(using: &random)
                switch (Int.random(in: 0..<10, using: &random), id.flatMap { devices[device].sheets[$0] }) {
                case (0, _):
                    let record = sheet("n = \(step)", created: clock, modified: clock + 0.5)
                    devices[device].sheets[record.id] = .present(record)
                case (1...4, .present(var record)?):
                    record = SheetRecord(id: record.id, source: "e = \(step)", createdAt: record.createdAt, modifiedAt: now)
                    devices[device].sheets[record.id] = .present(record)
                case (5, .present(let record)?):
                    devices[device].sheets[record.id] = .deleted(DeletedSheet(record: record, deletedAt: now))
                case (5, .deleted(let deleted)?):
                    devices[device].sheets[deleted.id] = .present(deleted.record)
                case (6, .deleted(let deleted)?):
                    devices[device].sheets[deleted.id] = .removed
                    removed.insert(deleted.id)
                default:
                    devices[device].sync(with: &cloud, now: now)
                }
            }
            let now = start.addingTimeInterval(clock)
            let shown = Set(devices.flatMap { $0.sheets.filter { !removed.contains($0.key) }.values.compactMap { $0.record?.source } })
            // What a device shows may be a version that another one has since edited: those are no loss.
            let synced = Set(devices.flatMap { side in side.sheets.filter { side.agreed[$0.key] == $0.value.fingerprint }
                .values.compactMap { $0.record?.source } })
            for _ in 0..<3 { for index in devices.indices { devices[index].sync(with: &cloud, now: now) } }
            for device in devices {
                XCTAssertEqual(device.sheets.filter { $0.value != .removed }, cloud.filter { $0.value != .removed }, "seed \(seed)")
            }
            XCTAssertTrue(shown.subtracting(synced).isSubset(of: devices[0].texts), "seed \(seed)")
        }
    }

    private struct Generator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 29)
        }
    }

    // MARK: Files

    func testFilesDescribeTheirState() throws {
        let record = sheet("a = 1")
        let states: [SyncedSheet] = [.present(record), .deleted(DeletedSheet(record: record, deletedAt: start)), .removed]
        for state in states {
            let file = SheetRepository.SyncedFile(id: record.id, state: state)
            XCTAssertEqual(SheetRepository.SyncedFile(path: file.path), file)
            XCTAssertEqual(file.state(from: try SheetRepository.data(for: state)), state)
        }
        for path in ["", "notes.txt", "Deleted/x.json", "Deleted/nan \(UUID()).json", "Removed/x", "Other/\(UUID()).json", "a/b/c"] {
            XCTAssertNil(SheetRepository.SyncedFile(path: path), path)
        }
        XCTAssertNil(SheetRepository.SyncedFile(id: UUID(), state: .present(record)).state(from: try SheetRepository.data(for: record)))
        XCTAssertNil(SheetRepository.SyncedFile(id: record.id, state: .present(record)).state(from: Data("{".utf8)))
    }

    /// The files of the device are those that iCloud receives.
    func testDeviceUsesTheSameFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = SheetRepository(directory: folder), record = sheet("a = 1")
        try repository.save(record)
        let deleted = DeletedSheet(record: sheet("b = 1"), deletedAt: start)
        try repository.keepDeleted(deleted)
        for (id, state) in [(record.id, SyncedSheet.present(record)), (deleted.id, .deleted(deleted))] {
            let file = SheetRepository.SyncedFile(id: id, state: state)
            XCTAssertEqual(file.state(from: try Data(contentsOf: folder.appendingPathComponent(file.path))), state)
        }
        XCTAssertEqual(repository.loadRemoved(), [])
        try repository.markRemoved(true, id: record.id)
        try repository.markRemoved(true, id: record.id)
        XCTAssertEqual(repository.loadRemoved(), [record.id])
        try repository.markRemoved(false, id: record.id)
        try repository.markRemoved(false, id: record.id)
        XCTAssertEqual(repository.loadRemoved(), [])
    }
}
