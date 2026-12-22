// The Hebrew, Aramaic or Greek under a verse, and one word of it everywhere.

import SwiftUI

enum OriginalWords {
    /// A verse's words in the main text. Words only in other Greek editions are
    /// left to the site, which says which editions have them.
    static func of(_ v: Int, in atlas: Atlas) async -> [OriginalWord] {
        let p = atlas.place(of: v)
        guard let book = try? await TextStore.shared.book(atlas.books[p.book].osis) else { return [] }
        return book.chapters[p.chapter - 1][atlas.number(of: v) - 1].words.filter { !$0.otherEditionsOnly && !$0.text.isEmpty }
    }

    static func language(_ words: [OriginalWord], _ atlas: Atlas, _ v: Int) -> String {
        guard atlas.books[atlas.place(of: v).book].isOldTestament else { return "Greek" }
        let aramaic = words.filter(\.isAramaic).count
        return aramaic == 0 ? "Hebrew" : aramaic == words.count ? "Aramaic" : "Hebrew and Aramaic"
    }

    /// The source marks words it had to supply, as in "[is] shepherd my" and
    /// "<the>". The words stay, the marks go, and so do its notes to itself: a
    /// verse number of another edition ("{8.1} And") and the start of a question.
    static func plain(_ english: String) -> String {
        let words = english
            .replacing(/\{[^}]*\}/, with: "")
            // Its sign for the little Hebrew word that comes before the one acted on.
            .replacing(/[<\[]obj\.[>\]]/.ignoresCase(), with: "")
            .filter { !"[]<>`¿".contains($0) }
            .split(separator: " ").joined(separator: " ")
        return words.contains(where: \.isLetter) ? words : ""
    }

    /// The English under a word. Some have none: they only point to the next word.
    static func english(_ w: OriginalWord) -> String {
        let words = plain(w.english)
        return words.isEmpty ? "(no English word)" : words
    }

    /// A word's short meaning.
    static func meaning(_ r: Int, _ atlas: Atlas) -> String {
        let gloss = atlas.lemmas.gloss[r]
        if gloss == "[Obj.]" { return "Shows who or what is acted on. English has no word for it." }
        let words = plain(gloss)
        return words.isEmpty ? "Its meaning is not certain." : words
    }

    /// Double brackets around a passage some manuscripts leave out (John 7:53) are not part of the word.
    static func script(_ text: String) -> String { text.filter { !"[]".contains($0) } }

    /// "miz.Mor" shows its syllables with dots, which look like ends of sentences.
    static func aloud(_ translit: String) -> String { translit.replacingOccurrences(of: ".", with: "-") }
}

extension Atlas {
    /// A word's language in plain words, as langName in web/src/data/atlas.ts.
    func language(ofRoot r: Int) -> String {
        let letters = lemmas.lang.utf8
        let own = switch letters[letters.index(letters.startIndex, offsetBy: r)] {
        case UInt8(ascii: "G"): "Greek"
        case UInt8(ascii: "A"): "Aramaic"
        default: "Hebrew"
        }
        guard let o = lemmas.origin?["\(r)"], let from = ["A": "Aramaic", "H": "Hebrew", "AH": "Aramaic or Hebrew"][o.hasPrefix("G") ? String(o.dropFirst()) : o] else { return own }
        if o.hasPrefix("G") { return "Greek, from \(from)" }
        return own == "Greek" ? "\(from), written in Greek letters" : from
    }

    /// How many times a word is in the main text.
    func times(ofRoot r: Int) -> Int { Int(lOff[r + 1]) - Int(lOff[r]) }
}

struct OriginalWordsPage: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var words: [OriginalWord] = []

    var body: some View {
        let hebrew = app.atlas.books[app.atlas.place(of: verse).book].isOldTestament
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !words.isEmpty {
                    Text("\(OriginalWords.language(words, app.atlas, verse))\(hebrew ? ", read from right to left" : ""). Tap a word to see every verse that has it.")
                        .font(.subheadline).foregroundStyle(Color("Muted"))
                        .fixedSize(horizontal: false, vertical: true)
                    Flow(spacing: 8) {
                        ForEach(words) { w in
                            // VoiceOver goes through them in the order they are read.
                            cell(w).accessibilitySortPriority(Double(-w.id))
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .environment(\.layoutDirection, hebrew ? .rightToLeft : .leftToRight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Color("Surface"))
        .navigationTitle("Original words")
        .navigationBarTitleDisplayMode(.inline)
        .task { words = await OriginalWords.of(verse, in: app.atlas) }
    }

    @ViewBuilder private func cell(_ w: OriginalWord) -> some View {
        let face = VStack(spacing: 3) {
            Text(OriginalWords.script(w.text)).font(app.atlas.books[app.atlas.place(of: verse).book].isOldTestament ? .title : .title2).fontDesign(.serif).foregroundStyle(Color("Ink"))
            Text(OriginalWords.aloud(w.translit)).font(.footnote).foregroundStyle(Color("Muted"))
            Text(OriginalWords.english(w)).font(.subheadline).foregroundStyle(Color("Ink"))
        }
        .multilineTextAlignment(.center)
        // The words run from the right; the English under each still reads from the left.
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minWidth: 52, minHeight: 44)
        if let r = w.root {
            NavigationLink(value: VerseStep.word(r)) {
                face
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color("SurfaceRaised")))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color("Hairline")))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        } else {
            face.accessibilityElement(children: .combine)
        }
    }
}

struct WordPage: View {
    let root: Int
    @Environment(AppModel.self) private var app
    @State private var verses: [Int] = []

    var body: some View {
        let l = app.atlas.lemmas
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(l.word[root]).font(.largeTitle).fontDesign(.serif).foregroundStyle(Color("Ink"))
                    .accessibilityAddTraits(.isHeader)
                Text([OriginalWords.aloud(l.translit[root]), app.atlas.language(ofRoot: root)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(Color("Muted"))
                    .padding(.top, 2)
                Text(OriginalWords.meaning(root, app.atlas)).font(.title3).foregroundStyle(Color("Ink"))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                if !verses.isEmpty {
                    Heading(tally).padding(.top, 20)
                    ForEach(verses, id: \.self) { PassageRow(verse: $0) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Color("Surface"))
        .navigationTitle("Word")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let atlas = app.atlas, root = root
            verses = await Task.detached(priority: .userInitiated) { atlas.verses(withRoot: root) }.value
        }
    }

    private var tally: String {
        let times = app.atlas.times(ofRoot: root)
        if times == 1 { return "Once in the Bible" }
        return "\(times.formatted()) times, in \(verses.count.formatted()) \(verses.count == 1 ? "verse" : "verses")"
    }
}
