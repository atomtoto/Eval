//
//  OpenAppControl.swift
//  EvalExtension
//

import AppIntents
import SwiftUI
import WidgetKit

/// A Control Center, Lock Screen and Action button control that opens Eval.
struct OpenAppControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "OpenEval") {
            ControlWidgetButton(action: OpenEvalIntent()) {
                Label("Eval", image: "EvalSymbol")
            }
        }
        .displayName("Ouvrir Eval")
        .description("Ouvre Eval.")
    }
}
