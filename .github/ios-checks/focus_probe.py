"""Adds to the sources of this checkout a probe that opens and closes lines at many paces, and counts those left without
the keyboard."""

def patch(path, pairs):
    text = open(path, encoding='utf-8').read()
    for old, new in pairs:
        assert text.count(old) == 1, (path, text.count(old), old)
        text = text.replace(old, new)
    open(path, 'w', encoding='utf-8').write(text)

patch('EvalApp/FormulaInput.swift', [
    ('if wrappedValue != lineID { wrappedValue = lineID }\n            try? await',
     'if wrappedValue != lineID { wrappedValue = lineID; FocusProbe.asks += 1 }\n            try? await'),
])
patch('EvalApp/NotebookView.swift', [
    ('                proxy.scrollTo(session.lineID)\n', '                proxy.scrollTo(session.lineID)\n                FocusProbe.log("  asked again by the list")\n'),
    ('import SwiftUI\n', 'import SwiftUI\nimport UIKit\n'),
    ('        .onDisappear { finishEditing() }\n', '        .onDisappear { finishEditing() }\n        .task { await probeFocus() }\n'),
    ('    /// The keyboard bar of the edited line.\n', '''    private func probeFocus() async {
        guard ProcessInfo.processInfo.arguments.contains("-probeFocus") else { return }
        let start = Date()
        func wait(_ milliseconds: Int) async { if milliseconds > 0 { try? await Task.sleep(for: .milliseconds(milliseconds)) } }
        func hasResponder() -> Bool {
            func find(_ view: UIView) -> Bool { view.isFirstResponder || view.subviews.contains { find($0) } }
            return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\\.windows).contains { find($0) }
        }
        func state() -> String {
            guard let editing else { return "closed at once" }
            let value = focusedLineID == nil ? "nil" : focusedLineID == editing.lineID ? "kept" : "other"
            if hasResponder() { return value == "kept" ? "ok" : "keyboard, but the value is \\(value)" }
            return "NO KEYBOARD, value \\(value)"
        }
        await wait(3_000)
        for mode in [FormulaInputMode.text, .math] {
            inputMode = mode
            do {
                let name = mode == .text ? "text" : "math"
                var counts: [String: Int] = [:]
                func note(_ scenario: String, _ pause: Int) {
                    let result = state()
                    counts["\\(scenario): \\(result)\\(FocusProbe.asks > 1 ? " after \\(FocusProbe.asks) requests" : "")", default: 0] += 1
                    if result != "ok" { FocusProbe.log("  \\(name), \\(scenario), \\(pause) ms: \\(result)") }
                    FocusProbe.asks = 0
                }
                let pauses = [0, 10, 30, 60, 100, 150, 200, 250, 300, 350, 400, 500, 700]
                for pause in pauses + pauses {
                    newLine()
                    await wait(1_050)
                    note("empty sheet", pause)
                    focusedLineID = nil
                    await wait(pause)
                    if editing != nil { finishEditing() }
                }
                await wait(500)
                notebook.appendLines(["x = 1", "y = 2", "z = x + y ="], undoManager: undoManager)
                await wait(500)
                for (index, pause) in pauses.enumerated() {
                    // From a line straight to another one, then after « Terminé ».
                    startEditing(notebook.formulaLines[index % 3].id)
                    await wait(1_050)
                    note("after Terminé", pause)
                    startEditing(notebook.formulaLines[(index + 1) % 3].id)
                    await wait(1_050)
                    note("line to line", pause)
                    focusedLineID = nil
                    await wait(pause)
                    if editing != nil { finishEditing() }
                }
                await wait(500)
                for pause in pauses {
                    if editing == nil { newLine(); await wait(1_050) }
                    if let editing { breakLine("a = 1\\n", lineID: editing.lineID) }
                    await wait(1_050)
                    note("Return", pause)
                    // Two Returns, a short line apart.
                    if editing == nil { newLine(); await wait(1_050) }
                    if let editing { breakLine("b = 1\\n", lineID: editing.lineID) }
                    await wait(150 + pause)
                    guard let quick = editing?.lineID else { note("quick Returns", pause); continue }
                    breakLine("c = 1\\n", lineID: quick)
                    await wait(1_050)
                    note("quick Returns", pause)
                }
                closeEditedLine()
                notebook.clear(undoManager: undoManager)
                await wait(500)
                for (what, count) in counts.sorted(by: { $0.key < $1.key }) { FocusProbe.log("\\(name) | \\(what) | \\(count)") }
            }
        }
        FocusProbe.log("PROBE end after \\(Int(Date().timeIntervalSince(start))) s")
    }

    /// The keyboard bar of the edited line.
'''),
])
with open('EvalApp/FormulaInput.swift', 'a', encoding='utf-8') as file:
    file.write('''
@MainActor
enum FocusProbe {
    static var asks = 0
    static func log(_ line: String) {
        let url = URL.libraryDirectory.appending(path: "focus.log")
        let text = ((try? String(contentsOf: url, encoding: .utf8)) ?? "") + line + "\\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
''')
