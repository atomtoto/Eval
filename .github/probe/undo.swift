import Foundation

// How Apple's undo manager puts two changes of one event in two steps. Run: undo <variant>
final class Sheet { var value = 0 }
let sheet = Sheet(), manager = UndoManager()
let variant = CommandLine.arguments[1]
var closed = 0
let observer = NotificationCenter.default.addObserver(forName: .NSUndoManagerDidCloseUndoGroup, object: manager, queue: nil) { _ in closed += 1 }

func change(to new: Int, _ name: String) {
    let before = sheet.value
    sheet.value = new
    register(before, name)
}

func register(_ before: Int, _ name: String) {
    let isAnswering = manager.isUndoing || manager.isRedoing
    var isOwn = false
    if variant == "end", manager.groupsByEvent, manager.groupingLevel == 1, !isAnswering { manager.endUndoGrouping() }
    if variant == "own", manager.groupsByEvent, manager.groupingLevel == 0, !isAnswering {
        isOwn = true
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
    }
    manager.registerUndo(withTarget: sheet) { sheet in
        let current = sheet.value
        sheet.value = before
        register(current, name)
    }
    manager.setActionName(name)
    if isOwn {
        manager.endUndoGrouping()
        manager.groupsByEvent = true
    }
}

func event(_ body: @escaping () -> Void) {
    RunLoop.main.perform(body)
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    print(variant, "value", sheet.value, "level", manager.groupingLevel, "undo", manager.canUndo ? manager.undoActionName : "-",
          "redo", manager.canRedo ? manager.redoActionName : "-", "closed", closed)
}

event { change(to: 1, "edit"); change(to: 2, "delete") }
event { manager.undo() }
event { manager.undo() }
event { manager.redo() }
event { manager.redo() }
event { manager.undo() }
event { change(to: 5, "other"); change(to: 6, "last"); change(to: 7, "third") }
for _ in 0..<4 { event { if manager.canUndo { manager.undo() } } }
for _ in 0..<4 { event { if manager.canRedo { manager.redo() } } }
