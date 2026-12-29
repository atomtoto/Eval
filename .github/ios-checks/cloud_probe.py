"""Makes the app of this checkout run two libraries that share a plain folder in place of iCloud, and tell what they hold."""

def patch(path, pairs):
    text = open(path, encoding='utf-8').read()
    for old, new in pairs:
        assert text.count(old) == 1, (path, text.count(old), old)
        text = text.replace(old, new)
    open(path, 'w', encoding='utf-8').write(text)

patch('EvalApp/SheetCloud.swift', [
    ('        guard hasListing, let query else { return nil }\n', '''        if let shared = CloudProbe.container {
            let names = FileManager.default.enumerator(atPath: shared.path)?.compactMap { $0 as? String } ?? []
            return names.filter { !$0.contains(".sb-") }.map { CloudFolder.Item(url: shared.appendingPathComponent($0), isCurrent: true, hasConflicts: false) }
        }
        guard hasListing, let query else { return nil }
'''),
    ('    private func syncNow() async {', '    func syncNow() async {'),
    ('        guard let token = FileManager.default.ubiquityIdentityToken,\n', '''        if let shared = CloudProbe.container {
            folder = shared.appendingPathComponent(Self.name, isDirectory: true)
            memory = (try? JSONDecoder().decode(Memory.self, from: Data(contentsOf: memoryFile))) ?? Memory()
            return true
        }
        guard let token = FileManager.default.ubiquityIdentityToken,
'''),
])
patch('EvalApp/EvalApp.swift', [
    ('SheetCloud(library: library)', 'SheetCloud(library: library, repository: CloudProbe.isRunning ? nil : .standard)'),
    ('                .environment(cloud)\n', '                .environment(cloud)\n                .task { await CloudProbe.run() }\n'),
])
open('EvalApp/CloudProbe.swift', 'w', encoding='utf-8').write('''import EvalCore
import Foundation

enum CloudProbe {
    static let isRunning = ProcessInfo.processInfo.arguments.contains("-probeCloud")
    static let root = FileManager.default.temporaryDirectory.appendingPathComponent("cloud-probe")
    static var container: URL? { isRunning ? root.appendingPathComponent("Container") : nil }

    @MainActor
    final class Device {
        let name: String
        let repository: SheetRepository
        let defaults: UserDefaults
        var library: SheetLibrary
        var cloud: SheetCloud

        init(_ name: String) {
            self.name = name
            repository = SheetRepository(directory: CloudProbe.root.appendingPathComponent(name))
            defaults = UserDefaults(suiteName: "probe.\\\\(name)")!
            defaults.removePersistentDomain(forName: "probe.\\\\(name)")
            library = SheetLibrary(repository: repository, defaults: defaults)
            cloud = SheetCloud(library: library, repository: repository)
        }

        func relaunch() {
            library.flush(waitUntilWritten: true)
            library = SheetLibrary(repository: repository, defaults: defaults)
            cloud = SheetCloud(library: library, repository: repository)
        }

        var texts: [String] { library.sheets.map(\\\\.source).sorted() }
        var deleted: [String] { library.deletedSheets.map(\\\\.record.source).sorted() }
    }

    @MainActor
    static func run() async {
        guard isRunning else { return }
        try? FileManager.default.removeItem(at: root)
        var log = ""
        let file = URL.libraryDirectory.appendingPathComponent("cloud.log")
        func check(_ isRight: Bool, _ what: String, _ detail: String = "") {
            log += "PROBE \\\\(isRight ? "ok" : "FAIL") \\\\(what) \\\\(isRight ? "" : detail)\\\\n"
            try? log.write(to: file, atomically: true, encoding: .utf8)
        }
        let phone = Device("phone"), pad = Device("pad")
        try? await Task.sleep(for: .milliseconds(500))
        func settle(_ rounds: Int = 3) async {
            for _ in 0..<rounds {
                for device in [phone, pad] {
                    device.library.flush(waitUntilWritten: true)
                    await device.cloud.syncNow()
                    device.library.flush(waitUntilWritten: true)
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
        }
        func same(_ what: String) {
            check(phone.texts == pad.texts && phone.deleted == pad.deleted, "same sheets: \\\\(what)",
                  "\\\\(phone.texts) \\\\(phone.deleted) / \\\\(pad.texts) \\\\(pad.deleted)")
        }
        await settle()
        same("first launch")
        check(phone.library.sheets.count == 1, "one example", "\\\\(phone.texts)")
        let example = phone.library.sheets[0].id

        // An edit reaches the sheet open on the other device, with its result.
        let onPhone = phone.library.session(for: example)!, onPad = pad.library.session(for: example)!
        onPhone.source = "a = 2\\\\nb = a * 3 ="
        await settle()
        same("edit")
        check(onPad.source == onPhone.source, "the open sheet follows", onPad.source)
        try? await Task.sleep(for: .seconds(1))
        check(onPad.formulaLines.last.flatMap { onPad.result(for: $0.id)?.formattedValue } == "6", "its result follows")
        check(onPad.formulaLines.map(\\\\.id) == onPhone.formulaLines.map(\\\\.id), "the lines keep their identity")

        // While a line is edited, the change of the other device waits.
        let line = onPad.formulaLines[0].id
        let editing = onPad.beginEditing(lineID: line)!
        onPhone.source = "a = 5\\\\nb = a * 3 ="
        await settle(2)
        check(onPad.source == "a = 2\\\\nb = a * 3 =", "a line being edited is not replaced", onPad.source)
        onPad.endEditing(editing, undoManager: nil)
        await settle()
        same("after the line")
        check(onPad.source == "a = 5\\\\nb = a * 3 =", "the change comes once the line is validated", onPad.source)

        // Both sides edit the same sheet: the latest stays, the other one can be restored.
        onPhone.source = "a = 6"
        try? await Task.sleep(for: .milliseconds(20))
        onPad.source = "a = 7"
        await settle()
        same("both edited")
        check(phone.texts == ["a = 7"] && phone.deleted == ["a = 6"], "nothing is lost", "\\\\(phone.texts) \\\\(phone.deleted)")

        let second = phone.library.createSheet(source: "c = 1")
        _ = phone.library.createSheet()
        await settle()
        check(pad.library.contains(second), "a new sheet arrives")
        check(pad.library.sheets.count == 2, "a blank new sheet does not", "\\\\(pad.texts)")
        phone.library.moveSheets([second], toFolder: "Physique")
        await settle()
        check(pad.library.record(for: second)?.folder == "Physique", "a folder arrives")

        pad.library.deleteSheets([second])
        await settle()
        check(!phone.library.contains(second) && phone.deleted == ["a = 6", "c = 1"], "a deletion arrives", "\\\\(phone.deleted)")
        phone.library.restoreSheets(phone.library.deletedSheets.filter { $0.id == second })
        await settle()
        check(pad.library.contains(second) && pad.deleted == ["a = 6"], "a restored sheet arrives", "\\\\(pad.deleted)")
        pad.library.deleteSheets([second])
        pad.library.removeDeletedSheets(Set(pad.library.deletedSheets.map(\\\\.id)))
        await settle()
        check(!phone.library.contains(second) && phone.deleted.isEmpty, "a sheet removed for good goes away", "\\\\(phone.deleted)")

        // Relaunched, both sides find what they left.
        phone.library.deleteSheets(Set(phone.library.sheets.filter(\\\\.isUntouched).map(\\\\.id)))
        await settle()
        let before = phone.texts
        phone.relaunch(); pad.relaunch()
        try? await Task.sleep(for: .milliseconds(500))
        await settle()
        same("relaunch")
        check(phone.texts == before, "the same after a relaunch", "\\\\(phone.texts)")

        // The files of iCloud vanish: the sheets stay, and are sent again.
        try? FileManager.default.removeItem(at: container!)
        await settle()
        same("emptied")
        check(phone.texts == before && pad.texts == before, "an empty iCloud deletes nothing", "\\\\(phone.texts)")
        // A file of a later version is left as it is.
        let later = container!.appendingPathComponent("Sheets/\\\\(phone.library.sheets[0].id.uuidString).json")
        try? Data(#"{"schemaVersion":99}"#.utf8).write(to: later)
        phone.library.session(for: phone.library.sheets[0].id)?.source = "z = 1"
        await settle()
        check((try? String(contentsOf: later, encoding: .utf8)) == #"{"schemaVersion":99}"#, "a later version is not replaced")
        check(pad.texts == before, "nor read", "\\\\(pad.texts)")
        log += "PROBE end\\\\n"
        try? log.write(to: file, atomically: true, encoding: .utf8)
    }
}
'''.replace('\\\\', '\\'))
