// A theme: what it is about, the verses that show it best, and all of them.

import SwiftUI

struct ThemePage: View {
    let theme: Int
    @Environment(AppModel.self) private var app
    @State private var verses: [Int] = []

    /// A key verse is in both lists. Under one name it would be drawn in the first only.
    private enum Row: Hashable {
        case key(Int), all(Int)
        var verse: Int { switch self { case .key(let v), .all(let v): v } }
    }

    var body: some View {
        let t = app.atlas.themes[theme]
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(t.name).font(.title.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                    .accessibilityAddTraits(.isHeader)
                Text(t.blurb).font(.body).foregroundStyle(Color("Muted"))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                    .padding(.bottom, 20)
                if let key = t.keyVerses, !key.isEmpty {
                    Heading("Key verses")
                    ForEach(key.map(Row.key), id: \.self) { PassageRow(verse: $0.verse) }
                }
                if !verses.isEmpty {
                    Heading("All \(verses.count.formatted()) verses, in Bible order").padding(.top, 14)
                    ForEach(verses.map(Row.all), id: \.self) { PassageRow(verse: $0.verse) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Color("Surface"))
        .safeAreaInset(edge: .bottom, spacing: 0) { SiteBar(name: "More on this theme", address: app.atlas.address(theme: theme)) }
        .navigationTitle("Theme")
        .navigationBarTitleDisplayMode(.inline)
        .task { verses = await ThemeIndex.of(app.atlas).verses[theme] }
    }
}
