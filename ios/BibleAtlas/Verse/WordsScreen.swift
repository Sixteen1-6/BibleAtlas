// The Hebrew, Aramaic or Greek of a tapped verse, and each word of it everywhere.

import SwiftUI

struct WordsScreen: View {
    let verse: Int
    @Environment(AppModel.self) private var app

    var body: some View {
        VerseSteps(verse: verse, tab: .words) {
            OriginalWordsPage(verse: verse)
                .safeAreaInset(edge: .top, spacing: 0) { WordsTitle(verse: verse) }
        }
    }
}

/// The same over its words, which scroll under it.
struct WordsTitle: View {
    let verse: Int
    var body: some View {
        VerseTitle(verse: verse)
            .padding(.bottom, 10)
            .background { Color("Surface").ignoresSafeArea() }
    }
}

/// The verse's name over its screens, set as the chapter's is over the page.
struct VerseTitle: View {
    let verse: Int
    @Environment(AppModel.self) private var app

    var body: some View {
        Text(app.atlas.label(verse))
            .font(.title.weight(.bold)).fontDesign(.serif)
            .foregroundStyle(Color("Ink"))
            .lineLimit(2).minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 8)
    }
}
