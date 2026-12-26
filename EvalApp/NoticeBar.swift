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
        .background(.regularMaterial, in: .rect(cornerRadius: 20))
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}
