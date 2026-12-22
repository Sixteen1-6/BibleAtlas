// What the pages of the study notes, the customs and the old dictionaries share:
// links to verses, folds, and the facts at Deep.

import SwiftUI

/// Words that took a blink to read, or could not be read.
struct StudyLoading<T, Content: View>: View {
    let got: Result<T, Error>?
    let again: () -> Void
    @ViewBuilder let content: (T) -> Content

    var body: some View {
        switch got {
        case .success(let x): content(x)
        case .failure:
            VStack(alignment: .leading, spacing: 14) {
                Text("This could not be opened.").foregroundStyle(Color("Ink"))
                Button(action: again) { Text("Try again").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
            }
        case nil: Color.clear.frame(height: 160).accessibilityLabel("Loading")
        }
    }
}

struct StudyLead: View {
    let words: String
    var body: some View {
        Text(words).font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
    }
}

struct StudyHead: View {
    let words: String
    init(_ words: String) { self.words = words }
    var body: some View {
        Text(words).font(.system(.title3, design: .serif, weight: .semibold)).foregroundStyle(Color("Ink"))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A writer's words, in the reading font.
struct StudyWords: View {
    let words: AttributedString
    var body: some View {
        Text(words).scripture(scale: 0.9).foregroundStyle(Color("Ink")).tint(Color("LinkBlue"))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Something that opens in its place, with a row wide enough for a thumb.
struct StudyFold<Content: View>: View {
    let name: String
    @Binding var isOpen: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(alignment: .leading, spacing: 10) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
                .padding(.bottom, 12)
        } label: {
            Text(name).font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
    }
}

/// What a page is made from, at Deep: a label, and what it says.
struct StudyFact: Sendable {
    let name: String, words: String
    /// Part of the words that is a page elsewhere.
    var link: (words: String, url: String)?

    init(_ name: String, _ words: String, link: (words: String, url: String)? = nil) {
        self.name = name
        self.words = words
        self.link = link
    }

    var set: AttributedString {
        var s = AttributedString(words)
        if let link, let r = s.range(of: link.words) {
            s[r].link = URL(string: link.url)
            s[r].underlineStyle = .single
        }
        return s
    }
}

struct StudyFacts: View {
    let rows: [StudyFact]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(rows, id: \.name) { r in
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
                    Text(r.set).font(.subheadline).foregroundStyle(Color("Ink")).tint(Color("LinkBlue"))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.top, 8)
    }
}

private struct OpensVerses: ViewModifier {
    @Environment(AppModel.self) private var app
    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            guard let v = WriterText.verse(url) else { return .systemAction }
            app.open(verse: v)
            return .handled
        })
    }
}

extension View {
    /// A verse named in these words opens on the page; anything else is a page elsewhere.
    func opensVerses() -> some View { modifier(OpensVerses()) }
}
