import AtomShared
import SwiftUI

enum AppFeedback {
    static let destination = FeedbackDestination(
        formspreeEndpoint: URL(string: "https://formspree.io/f/mrpqrgag"),
        supportEmail: "atom.dejonghe@ecomail.fr",
        githubRepository: "atomtoto/Eval",
        emailSubject: String(localized: "Commentaires Eval"),
        githubRepositoryIsPublic: true
    )
}

struct FeedbackView: View {
    var body: some View {
        AtomShared.FeedbackView(destination: AppFeedback.destination)
            .warmPage()
    }
}

struct AboutMeView: View {
    var body: some View {
        AtomShared.AboutMeView(app: .eval) {
            FeedbackView()
        }
            .warmPage()
    }
}
