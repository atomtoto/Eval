//
//  OpenEvalIntent.swift
//  Eval
//

import AppIntents

/// Brings Eval to the foreground.
///
/// This file is compiled into both the app and its widget extension: a control
/// can only open the app when the app itself also knows the intent it runs.
struct OpenEvalIntent: AppIntent {
    static let title: LocalizedStringResource = "Ouvrir Eval"
    static let description = IntentDescription("Ouvre Eval.")

    /// Before iOS 26, opening the app is what runs the intent in the foreground.
    static var openAppWhenRun: Bool { true }
    /// From iOS 26 on, the run modes are read from here instead.
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }

    func perform() async throws -> some IntentResult {
        .result()
    }
}
