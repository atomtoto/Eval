"""Adds to the sources of this checkout a probe that opens and closes the first line of an empty sheet, in several
variants, counts the openings left without the keyboard, and describes the first of them."""

def patch(path, pairs):
    text = open(path, encoding='utf-8').read()
    for old, new in pairs:
        assert text.count(old) == 1, (path, text.count(old), old)
        text = text.replace(old, new)
    open(path, 'w', encoding='utf-8').write(text)

patch('EvalApp/FormulaInput.swift', [
    ('''            if Task.isCancelled || wrappedValue == lineID { return }
        }
''', '''            if Task.isCancelled { return }
            if wrappedValue == lineID { break }
        }
        guard FocusProbe.variant == "toggle" else { return }
        for _ in 0..<3 where !FocusProbe.hasResponder {
            FocusProbe.toggles += 1
            FocusProbe.isToggling = true
            wrappedValue = nil
            try? await Task.sleep(for: .milliseconds(50))
            wrappedValue = lineID
            try? await Task.sleep(for: .milliseconds(50))
            FocusProbe.isToggling = false
            try? await Task.sleep(for: .milliseconds(100))
        }
'''),
])
patch('EvalApp/NotebookView.swift', [
    ('''                }
            }
            .warmPage()
''', '''                }
            }
            .id(FocusProbe.variant == "fresh" ? emptiness : 0)
            .onChange(of: isEmpty) { if isEmpty { emptiness += 1 } }
            .warmPage()
'''),
    ('    @State private var canRedo = false\n', '    @State private var canRedo = false\n    @State private var emptiness = 0\n'),
    ('                withAnimation { proxy.scrollTo(lineID, anchor: UnitPoint(x: 0.5, y: 0.6)) }\n',
     '                if FocusProbe.variant != "noscroll" { withAnimation { proxy.scrollTo(lineID, anchor: UnitPoint(x: 0.5, y: 0.6)) } }\n'),
    ('    private func focusDidChange(from old: UUID?, to new: UUID?) {\n',
     '    private func focusDidChange(from old: UUID?, to new: UUID?) {\n        if FocusProbe.isToggling { return }\n'),
    ('        .onDisappear { finishEditing() }\n', '        .onDisappear { finishEditing() }\n        .task { await probeFocus() }\n'),
    ('    /// The keyboard bar of the edited line.\n', '''    private func probeFocus() async {
        guard ProcessInfo.processInfo.arguments.contains("-probeFocus") else { return }
        let start = Date()
        func wait(_ milliseconds: Int) async { if milliseconds > 0 { try? await Task.sleep(for: .milliseconds(milliseconds)) } }
        func stilly(_ action: () -> Void) {
            guard FocusProbe.variant == "still" else { return action() }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction, action)
        }
        await wait(3_000)
        for (mode, variant) in [(FormulaInputMode.text, "old"), (.text, "new"), (.text, "fresh"), (.text, "still"), (.text, "noscroll"),
                                (.text, "toggle"), (.math, "new"), (.math, "fresh"), (.math, "toggle")] {
            inputMode = mode
            FocusProbe.variant = variant
            let name = "\\(mode == .text ? "text" : "math") \\(variant)"
            var results = "", described = false
            for index in 0..<16 {
                stilly { newLine() }
                await wait(1_100)
                let value = focusedLineID == nil ? "nil" : focusedLineID == editing?.lineID ? "kept" : "other"
                if editing == nil { results += "c" } else if FocusProbe.hasResponder { results += value == "kept" ? "." : "v" } else {
                    results += value == "nil" ? "N" : "K"
                    if !described {
                        described = true
                        FocusProbe.log("  \\(name), opening \\(index), no keyboard, value \\(value)")
                        FocusProbe.describe()
                        FocusProbe.log("SHOT \\(name)")
                        await wait(3_000)
                        FocusProbe.log("  the field asked directly: \\(FocusProbe.askDirectly())")
                        await wait(500)
                        FocusProbe.describe()
                    }
                }
                focusedLineID = nil
                await wait([100, 300, 600, 900][index % 4])
                stilly { if editing != nil { finishEditing() } }
            }
            FocusProbe.log("\\(name) | \\(results) | \\(FocusProbe.toggles) toggles")
            FocusProbe.toggles = 0
            await wait(500)
            notebook.appendLines(["x = 1", "y = 2", "z = x + y ="], undoManager: undoManager)
            await wait(800)
            notebook.clear(undoManager: undoManager)
            await wait(800)
        }
        FocusProbe.log("PROBE end after \\(Int(Date().timeIntervalSince(start))) s")
    }

    /// The keyboard bar of the edited line.
'''),
])
with open('EvalApp/FormulaInput.swift', 'a', encoding='utf-8') as file:
    file.write('''
import UIKit

@MainActor
enum FocusProbe {
    static var variant = "new"
    static var isToggling = false
    static var toggles = 0
    static var windows: [UIWindow] { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\\.windows) }
    static func views(where test: (UIView) -> Bool) -> [UIView] {
        var found: [UIView] = [], pending: [UIView] = windows
        while let view = pending.popLast() {
            if test(view) { found.append(view) }
            pending += view.subviews
        }
        return found
    }
    static var hasResponder: Bool { !views { $0.isFirstResponder }.isEmpty }
    static var fields: [UIView] { views { $0 is UITextField || $0 is UITextView } }
    static func describe() {
        for window in windows { log("    window \\(type(of: window)) key \\(window.isKeyWindow) hidden \\(window.isHidden) \\(window.bounds)") }
        for case let list as UICollectionView in views(where: { $0 is UICollectionView }) {
            log("    list offset \\(list.contentOffset) insets \\(list.adjustedContentInset) size \\(list.contentSize) bounds \\(list.bounds) visible \\(list.visibleCells.count) updates \\(list.hasUncommittedUpdates)")
            for cell in list.subviews where cell is UICollectionViewCell {
                log("      cell \\(cell.frame) hidden \\(cell.isHidden) alpha \\(cell.alpha) fields \\(fields.filter { $0.isDescendant(of: cell) }.count)")
            }
        }
        for field in fields {
            log("    field \\(type(of: field)) \\(field.convert(field.bounds, to: nil)) can \\(field.canBecomeFirstResponder) is \\(field.isFirstResponder) interaction \\(field.isUserInteractionEnabled) enabled \\((field as? UITextField)?.isEnabled ?? (field as? UITextView)?.isEditable ?? false)")
        }
    }
    static func askDirectly() -> String { fields.map { "\\($0.becomeFirstResponder())" }.joined(separator: " ") }
    static func log(_ line: String) {
        let url = URL.libraryDirectory.appending(path: "focus.log")
        let text = ((try? String(contentsOf: url, encoding: .utf8)) ?? "") + line + "\\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
''')
