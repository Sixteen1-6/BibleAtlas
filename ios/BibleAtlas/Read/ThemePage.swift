// A theme: what it is about, the verses that show it best, and all of them.

import SwiftUI

struct ThemePage: View {
    let theme: Int
    @Environment(AppModel.self) private var app
    @State private var verses: [Int] = []

    var body: some View {
        let t = app.atlas.themes[theme]
        PassageList(title: "Theme", more: "More on this theme", address: app.atlas.address(theme: theme), ready: !verses.isEmpty) {
            Text(t.name).font(.title.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                .accessibilityAddTraits(.isHeader)
            Text(t.blurb).font(.body).foregroundStyle(Color("Muted"))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .padding(.bottom, 20)
            if let key = t.keyVerses, !key.isEmpty {
                Heading("Key verses")
                // A key verse is in both lists. Under one name it would be drawn in the first only.
                ForEach(key.map { ~$0 }, id: \.self) { PassageRow(verse: ~$0, step: .theme(theme), row: $0) }
            }
            if !verses.isEmpty {
                Heading("All \(verses.count.formatted()) verses, in Bible order").padding(.top, 14)
                ForEach(verses, id: \.self) { PassageRow(verse: $0, step: .theme(theme)) }
            }
        }
        .task { verses = await ThemeIndex.of(app.atlas).verses[theme] }
    }
}
