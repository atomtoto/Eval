import SwiftUI

/// What just happened, with one thing to do about it, at the bottom of a list for a few
/// seconds: undoing a deletion, or opening the sheet that received a constant.
struct NoticeBar: View {
    let text: String
    let actionTitle: String
    let action: () -> Void

    init(_ text: String, actionTitle: String, action: @escaping () -> Void) {
        self.text = text
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        HStack {
            Text(text)
                .lineLimit(2)
            Spacer()
            Button(actionTitle, action: action)
                .fontWeight(.semibold)
        }
        .padding()
        .noticeMaterial()
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

private extension View {
    /// Liquid Glass from iOS 26, which stands out from any page; a system material before.
    @ViewBuilder
    func noticeMaterial() -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular, in: .rect(cornerRadius: 20))
        } else {
            background(.regularMaterial, in: .rect(cornerRadius: 20))
        }
    }
}
