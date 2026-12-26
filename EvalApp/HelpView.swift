import EvalCore
import SwiftUI

/// The help: an index of its topics, to browse or to search, and a page for each.
struct HelpView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        let results = search.isEmpty ? [] : HelpSearch.results(for: search)
        NavigationStack {
            List {
                if search.isEmpty {
                    ForEach(HelpSection.all) { section in
                        Section {
                            ForEach(section.topics) { topic in
                                NavigationLink(value: topic.id) {
                                    Label { Text(topic.title) } icon: { Image(systemName: topic.symbol) }
                                }
                            }
                        } header: {
                            Text(section.title)
                        }
                    }
                } else {
                    ForEach(results) { result in
                        NavigationLink(value: result.topic.id) {
                            Label {
                                // A list fades the second text of a label by itself: with a style
                                // of its own, the passage would be too pale to read.
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(result.topic.title)
                                    if let passage = result.passage {
                                        Text(passage)
                                            .font(.callout)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(3)
                                    }
                                }
                            } icon: {
                                Image(systemName: result.topic.symbol)
                            }
                        }
                    }
                }
            }
            .warmPage()
            .overlay {
                if !search.isEmpty && results.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Rechercher dans l’aide")
            .navigationTitle("Utiliser Eval")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: HelpTopic.ID.self) { id in
                if let topic = HelpSection.all.flatMap(\.topics).first(where: { $0.id == id }) {
                    HelpTopicView(topic: topic)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .tint(.primary)
                }
            }
        }
    }
}

private struct HelpTopicView: View {
    let topic: HelpTopic

    var body: some View {
        List {
            ForEach(Array(topic.items.enumerated()), id: \.offset) { _, item in
                switch item {
                case .text(let text):
                    Text(text)
                case .notation(let title, let signs):
                    LabeledContent { Text(verbatim: signs) } label: { Text(title) }
                case .example(let source, let explanation):
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: EvalLanguage.withRegionalDecimals(source))
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                        Text(explanation)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .warmPage()
        .navigationTitle(Text(topic.title))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Finds the topics whose title or text holds what is searched for, titles first.
private enum HelpSearch {
    struct Result: Identifiable {
        let topic: HelpTopic
        /// The sentence that matches; nil when the title does.
        let passage: String?
        var id: String { topic.id }
    }

    static func results(for query: String) -> [Result] {
        let matches = HelpSection.all.flatMap(\.topics).compactMap { topic -> Result? in
            if String(localized: topic.title).localizedStandardContains(query) { return Result(topic: topic, passage: nil) }
            return passage(in: topic, matching: query).map { Result(topic: topic, passage: $0) }
        }
        return matches.filter { $0.passage == nil } + matches.filter { $0.passage != nil }
    }

    private static func passage(in topic: HelpTopic, matching query: String) -> String? {
        for item in topic.items {
            let text = switch item {
            case .text(let text): String(localized: text)
            case .notation(let title, let signs): "\(String(localized: title)) : \(signs)"
            case .example(let source, let explanation):
                "\(EvalLanguage.withRegionalDecimals(source).replacingOccurrences(of: "\n", with: " ; ")). \(String(localized: explanation))"
            }
            guard text.localizedStandardContains(query) else { continue }
            var sentence = text
            text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { found, _, _, stop in
                guard let found, found.localizedStandardContains(query) else { return }
                sentence = found.trimmingCharacters(in: .whitespacesAndNewlines)
                stop = true
            }
            return sentence
        }
        return nil
    }
}
