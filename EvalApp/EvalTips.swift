import SwiftUI
import TipKit

/// The two gestures of a sheet that nothing on screen shows. Each is told once, under the
/// lines, until it is used or closed.
enum EvalTips {
    /// Call it at launch.
    static func configure() {
        try? Tips.configure([.displayFrequency(.daily)])
    }

    /// An action of the menu of a line was chosen: the menu is known.
    static func lineMenuWasUsed() {
        LineMenuTip().invalidate(reason: .actionPerformed)
    }
}

/// A press on a tinted value opens its ruler.
struct RulerTip: Tip {
    var title: Text { Text("Réglez une valeur du doigt") }
    var message: Text? {
        Text("Maintenez une valeur teintée, puis glissez sur la réglette : tous les résultats suivent.")
    }
    var image: Image? { Image(systemName: "ruler") }
}

/// A press on a line opens its menu.
struct LineMenuTip: Tip {
    var title: Text { Text("Une ligne peut faire plus") }
    var message: Text? {
        Text("Maintenez une ligne pour changer son unité, la tracer, la simplifier ou la copier.")
    }
    var image: Image? { Image(systemName: "hand.tap") }
}

/// The tip to show under the lines of a sheet, one at a time. Nothing takes its place once it is told.
struct SheetTipView: View {
    /// Whether the sheet has a value that a ruler adjusts.
    let hasRuler: Bool
    private let ruler = RulerTip()
    private let lineMenu = LineMenuTip()

    var body: some View {
        if hasRuler, ruler.shouldDisplay {
            TipView(ruler)
        } else {
            TipView(lineMenu)
        }
    }
}
