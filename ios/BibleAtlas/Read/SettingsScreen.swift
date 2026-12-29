import SwiftUI

struct SettingsScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @AppStorage(TextSize.key) private var step = TextSize.normal
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("The LORD is my shepherd; I shall not want.")
                        .scripture().foregroundStyle(Color("Ink"))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 14) {
                        Text("A").font(.system(size: 15, design: .serif)).accessibilityHidden(true)
                        Slider(value: Binding(get: { Double(step) }, set: { step = Int($0.rounded()) }), in: 0...Double(TextSize.steps.count - 1), step: 1)
                            .accessibilityLabel("Text size")
                            .accessibilityValue("\(step + 1) of \(TextSize.steps.count)")
                        Text("A").font(.system(size: 26, design: .serif)).accessibilityHidden(true)
                    }
                    .foregroundStyle(Color("Muted"))
                    .frame(minHeight: 44)
                } header: { head("Text size") }
                .listRowBackground(Color("Surface"))
                Section {
                    if isLargeType {
                        // The side by side kind stays small whatever the phone's text size.
                        looks.pickerStyle(.inline).labelsHidden()
                    } else {
                        looks.pickerStyle(.segmented).controlSize(.large).frame(minHeight: 44)
                    }
                } header: { head("Appearance") }
                .listRowBackground(Color("Surface"))
                Section {
                    DepthSwitch()
                } header: { head("How deep to go") }
                .listRowBackground(Color("Surface"))
                Section {
                    NavigationLink { InsightsPage() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Insights").foregroundStyle(Color("Ink"))
                            Text("Your time here, and what is opened most").font(.footnote).foregroundStyle(Color("Muted"))
                        }
                        .frame(minHeight: 44)
                    }
                }
                .listRowBackground(Color("Surface"))
                Section {
                    line("hand.tap", "Tap a verse, and the bar below is about that verse: its links, its places and more. Tap it again to let it go.")
                    line("highlighter", "This key beside a tapped verse highlights it, takes your own note, or helps you learn it by heart. The “...” menu lists them.")
                    line("arrow.left.and.right", "Swipe left or right to turn the chapter. Tap the chapter’s name to go anywhere.")
                    line("magnifyingglass", "Type a word, a reference or a question into search. A question is answered in the Bible’s own words.")
                    line("list.number", "Links are ranked by the votes of readers at OpenBible.info, and the strongest are lit first.")
                    line("wifi.slash", "All of this works with no connection. Only the website’s pages, and everyone’s totals in Insights, need one.")
                } header: { head("How it works") }
                .listRowBackground(Color("Surface"))
                Section {
                    Button("Show me around") { app.openGuide() }.frame(minHeight: 32)
                    NavigationLink("Sources") { SourcesPage() }.frame(minHeight: 32)
                }
                .listRowBackground(Color("Surface"))
            }
            .scrollContentBackground(.hidden)
            .background(Color("Page"))
            .background { SwipesBack() }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey())
                    .frame(maxWidth: 640)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background { Color("Page").ignoresSafeArea() }
            }
        }
        .presentationDetents([.medium, .large])
        // A drag moves the page; the handle makes it taller.
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }

    private var looks: some View {
        Picker("Appearance", selection: $appearance) {
            ForEach(Appearance.allCases, id: \.self) { Text($0.name) }
        }
    }

    /// The system's own gray is made for a white page, and too pale on this one.
    private func head(_ s: String) -> some View { Text(s).foregroundStyle(Color("Muted")) }

    private func line(_ icon: String, _ text: String) -> some View {
        Label { Text(text).font(.subheadline).foregroundStyle(Color("Ink")) } icon: { Image(systemName: icon).foregroundStyle(Color.accentColor) }
            .padding(.vertical, 2)
    }
}

/// The works in this app (scripts/copy-data.sh), and what each is here for.
/// The credits themselves are the build's own, from meta.json.
enum UsedSources {
    static let all: [(id: String, use: String)] = [
        ("bsb", "The English text you read."),
        ("bsb-usfm", "How the poetry is set in lines."),
        ("openbible-xref", "The links between passages, and the votes that rank them."),
        ("tahot", "The Hebrew and Aramaic words of the Old Testament."),
        ("tagnt", "The Greek words of the New Testament."),
        ("tbesh", "The meanings and definitions of Hebrew and Aramaic words."),
        ("tbesg", "The meanings and definitions of Greek words, and which Hebrew words the Septuagint translates with them."),
        ("strongs", "Which words come from which, in a word’s family."),
        ("tflsj", "How Greek words were used outside the Bible."),
        ("ubs-ffr", "The animals, plants and things that words of the Bible name."),
        ("clear-align", "Which English words translate which original words."),
        ("kjv", "Lets search find a verse by its King James wording."),
        ("asv", "Lets search find a verse by its American Standard wording."),
        ("naves", "An index to the verses on a subject or a question. Only its headings are shown."),
        ("potion-base-8m", "Helps Ask the Bible tell which prepared question someone means. It never chooses or writes the verses."),
        ("openbible-geo", "Where the places of a verse are, and the stops of the journeys. Which stops make up a journey is this app’s own choice, each checked against its verse."),
        ("openbible-shapes", "The outlines of its regions."),
        ("natural-earth", "The land and water of the places map."),
        ("catena-aurea", "The Church Fathers on the Gospels, among the Christian writers at Deep."),
        ("luther-galatians", "Martin Luther on Galatians."),
        ("luther-genesis", "Martin Luther on Genesis 1 to 4."),
        ("luther-genesis-2", "Martin Luther on Genesis 4 to 9."),
        ("calvin-commentaries", "John Calvin on the New Testament."),
        ("henry-complete", "Matthew Henry, and the ministers who finished his commentary."),
        ("henry-concise", "Matthew Henry, shortened."),
        ("wesley-notes", "John Wesley’s notes."),
        ("barnes-nt", "Albert Barnes on the New Testament."),
        ("kd-commentary", "C. F. Keil and Franz Delitzsch on the Old Testament."),
        ("jfb-commentary", "Robert Jamieson, A. R. Fausset and David Brown on the whole Bible."),
        ("macula-hebrew", "Which Greek words of a quotation stand for which Hebrew words, from the Septuagint."),
        ("theographic", "The people a verse names, and their families."),
        ("step-morph", "What each grammar tag means, under Word choice at Deep."),
        ("dsc-peshitta", "The New Testament in Syriac, at Deep."),
        ("tyndale-tbd", "When each chapter happened and when each book was written."),
        ("aquifer-osn", "The study notes on a verse and the passage around it."),
        ("freeman-customs", "James M. Freeman on the customs of Bible times."),
        ("easton", "One of the two old Bible dictionaries."),
        ("smith", "The other old Bible dictionary."),
    ]

    static func licensePage(_ license: String) -> URL? {
        if license.contains("CC BY-SA 4.0") { return URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") }
        return license.contains("CC BY 4.0") ? URL(string: "https://creativecommons.org/licenses/by/4.0/") : nil
    }
}

struct SourcesPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            Section {
                ForEach(UsedSources.all, id: \.id) { used in
                    if let s = app.atlas.meta.sources.first(where: { $0.id == used.id }) { credit(s, used.use) }
                }
            } footer: {
                Text("Bible Atlas puts these works in a form of its own and joins them verse by verse. Some parts are left out. A book that one note alone draws on is named under that note.").foregroundStyle(Color("Muted"))
            }
            .listRowBackground(Color("Surface"))
        }
        .scrollContentBackground(.hidden)
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) { BackBar() }
        .navigationTitle("Sources")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
    }

    private func page(_ name: String, _ url: URL) -> some View {
        SwiftUI.Link(destination: url) { Text(name).frame(minHeight: 44).contentShape(Rectangle()) }
    }

    private func credit(_ s: SourceCredit, _ use: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(s.title).font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
            Text(use).font(.subheadline).foregroundStyle(Color("Ink"))
            Text(s.attribution).font(.footnote).foregroundStyle(Color("Muted"))
            Text("License: \(s.license)").font(.footnote).foregroundStyle(Color("Muted"))
            HStack(spacing: 20) {
                if let url = URL(string: s.homepage) { page("Visit the source", url) }
                if let url = UsedSources.licensePage(s.license) { page("Read the license", url) }
            }
            .font(.subheadline)
            .foregroundStyle(Color("LinkBlue"))
            // Two links in one row would both open at a tap anywhere on it.
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}
