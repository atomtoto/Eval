import EvalCore
import Foundation
import Observation
import os
import UIKit

/// Keeps the sheets the same on all the devices of a person, through the folder of Eval in their own
/// iCloud. The app always works with the files of the device: without iCloud, or offline, nothing changes.
@MainActor
@Observable
final class SheetCloud {
    /// Whether iCloud is on for Eval in the settings of the device; nil until it is known.
    private(set) var isOn: Bool?

    @ObservationIgnored private let library: SheetLibrary
    @ObservationIgnored private let folder: CloudFolder?
    /// The files of the folder, as iCloud lists them.
    @ObservationIgnored private var query: NSMetadataQuery?
    @ObservationIgnored private var hasListing = false
    @ObservationIgnored private var connections = 0
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var isSyncing = false
    /// Asked for during a pass: another one follows.
    @ObservationIgnored private var syncsAgain = false
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init(library: SheetLibrary, repository: SheetRepository? = .standard) {
        self.library = library
        folder = repository.map { CloudFolder(device: $0.directory) }
        library.didChange = { [weak self] in self?.sync(after: .seconds(2)) }
        observe(.NSUbiquityIdentityDidChange) { $0.connect() }
        observe(.NSMetadataQueryDidFinishGathering) {
            $0.hasListing = true
            $0.sync(after: .zero)
        }
        observe(.NSMetadataQueryDidUpdate) { $0.sync(after: .milliseconds(200)) }
        connect()
    }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor @Sendable (SheetCloud) -> Void) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        }
    }

    /// Finds the folder of the current account, then follows its files.
    private func connect() {
        connections += 1
        let connection = connections
        query?.stop()
        query = nil
        hasListing = false
        Task {
            let isAvailable = await folder?.connect() ?? false
            guard connection == connections else { return }
            isOn = isAvailable
            guard isAvailable else { return }
            let query = NSMetadataQuery()
            query.searchScopes = [NSMetadataQueryUbiquitousDataScope]
            query.predicate = NSPredicate(format: "%K LIKE %@", NSMetadataItemFSNameKey, "*")
            query.start()
            self.query = query
        }
    }

    private func listing() -> [CloudFolder.Item]? {
        guard hasListing, let query else { return nil }
        query.disableUpdates()
        defer { query.enableUpdates() }
        return (0..<query.resultCount).compactMap { index in
            guard let item = query.result(at: index) as? NSMetadataItem,
                  let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL else { return nil }
            let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            let conflicts = item.value(forAttribute: NSMetadataUbiquitousItemHasUnresolvedConflictsKey) as? Bool
            return CloudFolder.Item(url: url, isCurrent: status == NSMetadataUbiquitousItemDownloadingStatusCurrent,
                                    hasConflicts: conflicts == true)
        }
    }

    /// Brings both sides together after a pause, which gathers the changes that come close to each other.
    func sync(after delay: Duration) {
        waiting?.cancel()
        waiting = Task {
            do { try await Task.sleep(for: delay) } catch { return }
            await syncNow()
        }
    }

    private func syncNow() async {
        guard !isSyncing else {
            syncsAgain = true
            return
        }
        guard let folder, let items = listing() else { return }
        isSyncing = true
        let known = library.syncedSheets
        let pass = await folder.plan(with: items, device: known, unreadable: library.unreadableSheetIDs)
        let postponed = library.take(pass.plan.toDevice, copies: pass.copies, known: known)
        await folder.finish(pass, postponed: postponed)
        isSyncing = false
        if syncsAgain {
            syncsAgain = false
            sync(after: .zero)
        } else if !postponed.isEmpty {
            // A sheet being edited takes the changes of another device once its line is validated.
            sync(after: .seconds(5))
        }
    }

    /// Sends the last edits before the app is suspended.
    func syncBeforeSuspension() {
        guard isOn == true, backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endBackgroundTask() }
        waiting?.cancel()
        Task {
            await syncNow()
            endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

/// The folder of Eval in iCloud, with the same files as the one of the device. Its files are read and
/// written away from the main thread, one pass at a time.
actor CloudFolder {
    /// A file of the folder, as iCloud lists it.
    struct Item: Sendable {
        let url: URL
        /// False as long as its latest version is still to download.
        let isCurrent: Bool
        let hasConflicts: Bool

        /// Nil for a folder, or for a file that is not one of Eval's.
        var file: SheetRepository.SyncedFile? {
            let parts = url.standardizedFileURL.pathComponents
            guard let root = parts.lastIndex(of: CloudFolder.name) else { return nil }
            return SheetRepository.SyncedFile(path: parts[(root + 1)...].joined(separator: "/"))
        }
    }

    /// What a pass has to do.
    struct Pass: Sendable {
        var plan = SheetSync.Plan()
        /// The texts set aside, to keep among the recently deleted sheets, by the sheet they come from.
        var copies: [UUID: [DeletedSheet]] = [:]
        fileprivate var cloud: [UUID: SyncedSheet] = [:]
        fileprivate var items: [UUID: [Item]] = [:]
        /// Left alone: a file still to download, or that this version cannot read.
        fileprivate var unknown: Set<UUID> = []
    }

    /// What both sides held after the last pass, for one iCloud account.
    private struct Memory: Codable {
        var account: Data?
        var agreed: [UUID: String] = [:]
    }

    private struct Reading {
        let date: Date?
        let size: Int?
        let state: SyncedSheet?
    }

    static let name = "Sheets"
    private static let logger = Logger(subsystem: "com.atom.Eval", category: "iCloud")

    private let queue = DispatchSerialQueue(label: "com.atom.Eval.cloud", qos: .utility)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let memoryFile: URL
    private var memory = Memory()
    private var folder: URL?
    /// The files already read, as long as they do not change.
    private var readings: [URL: Reading] = [:]

    init(device: URL) {
        memoryFile = device.appendingPathComponent("Cloud", isDirectory: true).appendingPathComponent("agreed.json")
    }

    /// False when iCloud is off for Eval. Looking for the folder may take a while the first time.
    func connect() -> Bool {
        folder = nil
        readings = [:]
        guard let token = FileManager.default.ubiquityIdentityToken,
              let container = FileManager.default.url(forUbiquityContainerIdentifier: nil) else { return false }
        folder = container.appendingPathComponent(Self.name, isDirectory: true)
        let account = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false)
        memory = (try? JSONDecoder().decode(Memory.self, from: Data(contentsOf: memoryFile))) ?? Memory()
        // For another account both sides are put together, and nothing counts as deleted.
        if memory.account != account { memory = Memory(account: account) }
        return true
    }

    // MARK: A pass

    /// Compares the files of iCloud with the sheets of the device.
    func plan(with items: [Item], device: [UUID: SyncedSheet], unreadable: Set<UUID>) -> Pass {
        var pass = Pass(), unknown = unreadable
        guard folder != nil else { return pass }
        for item in items {
            if let id = item.file?.id { pass.items[id, default: []].append(item) }
        }
        let now = Date()
        for (id, items) in pass.items {
            var states: [SyncedSheet] = []
            for item in items {
                switch read(item) {
                case .state(let state): states.append(state)
                case .missing: continue
                case .unknown: unknown.insert(id)
                }
                guard item.hasConflicts else { continue }
                // Two devices wrote the file at the same time: iCloud keeps both versions.
                for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: item.url) ?? [] {
                    guard let state = (try? Data(contentsOf: version.url)).flatMap({ item.file?.state(from: $0) }) else { continue }
                    let merged = SheetSync.merged(states.last ?? state, state)
                    if states.isEmpty { states.append(merged.state) } else { states[states.count - 1] = merged.state }
                    if let lost = merged.lost {
                        pass.copies[id, default: []].append(DeletedSheet(record: lost.snapshot(), deletedAt: now))
                    }
                }
            }
            pass.cloud[id] = states.dropFirst().reduce(states.first) { result, state in
                result.map { SheetSync.merged($0, state).state }
            }
        }
        pass.plan = SheetSync.plan(device: device, cloud: pass.cloud, unknown: unknown, agreed: memory.agreed, now: now)
        for (id, copy) in pass.plan.copies { pass.copies[id, default: []].append(copy) }
        for id in unknown { pass.copies[id] = nil }
        pass.unknown = unknown
        return pass
    }

    /// Writes the changes of the device to iCloud, except for the sheets it could not change yet.
    func finish(_ pass: Pass, postponed: Set<UUID>) {
        guard let folder else { return }
        var agreed = pass.plan.agreed
        for id in postponed { agreed[id] = memory.agreed[id] }
        let inConflict = pass.items.filter { $0.value.contains(where: \.hasConflicts) }.keys
        for id in Set(pass.plan.toCloud.keys).union(inConflict).subtracting(postponed).subtracting(pass.unknown) {
            guard let state = pass.plan.toCloud[id] ?? pass.cloud[id] else { continue }
            do {
                try write(state, id: id, besides: pass.items[id] ?? [], in: folder)
            } catch {
                Self.logger.error("A sheet was not sent: \(error.localizedDescription, privacy: .public)")
                agreed[id] = memory.agreed[id]
            }
        }
        guard agreed != memory.agreed else { return }
        memory.agreed = agreed
        do {
            try FileManager.default.createDirectory(at: memoryFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(memory).write(to: memoryFile, options: .atomic)
        } catch {
            // The next launch compares both sides again, without losing a sheet.
            Self.logger.error("The state of iCloud was not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Files

    private enum Content {
        case state(SyncedSheet), missing, unknown
    }

    private func read(_ item: Item) -> Content {
        guard let file = item.file else { return .missing }
        if file.kind == .removed { return .state(.removed) }
        guard item.isCurrent else {
            try? FileManager.default.startDownloadingUbiquitousItem(at: item.url)
            return .unknown
        }
        // The properties of a URL are cached: another one reads them again.
        let values = try? URL(fileURLWithPath: item.url.path).resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        if let known = readings[item.url], known.date != nil, known.date == values?.contentModificationDate,
           known.size == values?.fileSize {
            return known.state.map(Content.state) ?? .unknown
        }
        do {
            let state = file.state(from: try coordinatedData(of: item.url))
            readings[item.url] = Reading(date: values?.contentModificationDate, size: values?.fileSize, state: state)
            return state.map(Content.state) ?? .unknown
        } catch CocoaError.fileReadNoSuchFile {
            return .missing
        } catch {
            return .unknown
        }
    }

    private func write(_ state: SyncedSheet, id: UUID, besides items: [Item], in folder: URL) throws {
        let target = folder.appendingPathComponent(SheetRepository.SyncedFile(id: id, state: state).path)
        let data = try SheetRepository.data(for: state)
        try coordinate(target, .forReplacing) { url in
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
        for item in items {
            readings[item.url] = nil
            if item.hasConflicts {
                NSFileVersion.unresolvedConflictVersionsOfItem(at: item.url)?.forEach { $0.isResolved = true }
                try? NSFileVersion.removeOtherVersionsOfItem(at: item.url)
            }
            guard item.url.lastPathComponent != target.lastPathComponent
                    || item.file?.kind != SheetRepository.SyncedFile(id: id, state: state).kind else { continue }
            try coordinate(item.url, .forDeleting) { url in
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            }
        }
    }

    private func coordinatedData(of url: URL) throws -> Data {
        var refusal: NSError?
        var result = Result<Data, any Error>.failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &refusal) { url in
            result = Result { try Data(contentsOf: url) }
        }
        if let refusal { throw refusal }
        return try result.get()
    }

    private func coordinate(_ url: URL, _ options: NSFileCoordinator.WritingOptions, _ change: (URL) throws -> Void) throws {
        var refusal: NSError?
        var result = Result<Void, any Error>.failure(CocoaError(.fileWriteUnknown))
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &refusal) { url in
            result = Result { try change(url) }
        }
        if let refusal { throw refusal }
        try result.get()
    }
}
