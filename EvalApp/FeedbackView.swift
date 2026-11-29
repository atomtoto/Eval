import AtomShared
import SwiftUI

enum AppFeedback {
    static let destination = FeedbackDestination(
        formspreeEndpoint: URL(string: "https://formspree.io/f/mrpqrgag"),
        supportEmail: "atom.dejonghe@ecomail.fr",
        githubRepository: "atomtoto/Eval",
        emailSubject: "Commentaires Eval",
        githubRepositoryIsPublic: true
    )
}

struct FeedbackView: View {
    var body: some View {
        AtomShared.FeedbackView(destination: AppFeedback.destination)
            .warmPage()
            .environment(\.locale, Locale(identifier: "fr"))
    }
}

struct AboutMeView: View {
    var body: some View {
        AtomShared.AboutMeView(app: .eval) {
            FeedbackView()
        }
            .warmPage()
            .environment(\.locale, Locale(identifier: "fr"))
    }
}
