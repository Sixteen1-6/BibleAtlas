// An entry of an old Bible dictionary on a page of its own, and the dictionary
// it is in: web/src/ui/Dictionary.tsx for a phone.

import SwiftUI

/// The frame of a dictionary's pages, in the shape of NotePage: these are about a word, not a verse.
private struct DictionaryFrame<Content: View>: View {
    let title: String
    let under: String
    var source: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
                    Text(under).font(.subheadline).foregroundStyle(Color("Muted"))
                }
                .fixedSize(horizontal: false, vertical: true)
                content()
                if let source {
                    Text(source).font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .keepsPlace()
        .background(Color("Page"))
        .noteFoot()
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct DictionaryEntryPage: View {
    @PageDepth private var depth
    let book: DictionaryBook
    let slug: String, name: String
    @Environment(AppModel.self) private var app
    @State private var got: Result<OldDictionary.Entry, Error>?
    @State private var tries = 0
    @Stays("refs") private var allRefs = false

    var body: some View {
        DictionaryFrame(title: (try? got?.get().name) ?? name, under: "\(book.title), \(book.year)", source: OldDictionary.credit) {
            AfterNotice(line: book.from, button: "Show the entry") {
                StudyLoading(got: got) { tries += 1 } content: { e in
                    ForEach(e.text.indices, id: \.self) { k in
                        let (words, spans) = OldDictionary.keyed(e.text[k])
                        StudyWords(words: WriterText.set(words, cut: false))
                        if !spans.isEmpty { PassageKeys(spans: spans, in: "\(k)") }
                    }
                    if depth == .deep, !e.refs.isEmpty {
                        StudyFold(name: e.refsName, isOpen: $allRefs) {
                            StudyWords(words: refs(e))
                        }
                    }
                }
            }
            if case .success(let e) = got, let t = e.twin {
                NavigationLink(value: VerseStep.entry(t.book, slug: t.row.slug, name: t.row.name)) {
                    step("Also in \(t.book.title)", t.row.name)
                }
                .buttonStyle(.plain)
            }
            NavigationLink(value: VerseStep.dictionary(book)) { step("Read on in", book.title) }
                .buttonStyle(.plain)
        }
        .opensVerses()
        .task(id: tries) {
            let b = book, s = slug, atlas = app.atlas
            got = await Task.detached(priority: .userInitiated) { Result { try OldDictionary.entry(s, in: b, atlas) } }.value
        }
    }

    private func refs(_ e: OldDictionary.Entry) -> AttributedString {
        WriterText.set(e.refs.enumerated().flatMap { k, r -> [WriterRun] in
            let name = WriterRun.verses(r.from, r.to, app.atlas.label(r.from, span: r.to - r.from + 1))
            return k == 0 ? [name] : [.words(", "), name]
        }, cut: false)
    }

    private func step(_ small: String, _ large: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(small).font(.footnote).foregroundStyle(Color("Muted"))
                Text(large).font(.body.weight(.semibold)).foregroundStyle(Color("LinkBlue"))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 56)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

/// A whole dictionary: search its names, or pick a letter.
struct DictionaryBookPage: View {
    let book: DictionaryBook
    @State private var rows: Result<[OldDictionary.Row], Error>?
    @State private var tries = 0
    @Stays("query") private var query = ""
    @Stays("letter") private var letter: String? = nil

    var body: some View {
        let asked = query.trimmingCharacters(in: .whitespacesAndNewlines)
        DictionaryFrame(title: book.title, under: (try? rows?.get()).map { OldDictionary.sub(book, entries: $0.count) } ?? book.sub, source: OldDictionary.credit) {
            StudyLoading(got: rows) { tries += 1 } content: { rows in
                search
                letters(Array(Set(rows.map(\.letter))).sorted(), picked: asked.isEmpty ? letter : nil)
                if !asked.isEmpty || letter != nil {
                    let list = asked.isEmpty ? rows.filter { $0.letter == letter } : OldDictionary.search(rows, asked)
                    Text(OldDictionary.count(list.count, query: asked, letter: letter)).font(.footnote).foregroundStyle(Color("Muted"))
                    LazyVStack(alignment: .leading, spacing: 0) { ForEach(list) { link($0) } }
                } else {
                    Text("Search for a word or pick a letter. Try").font(.subheadline).foregroundStyle(Color("Muted"))
                    Flow {
                        ForEach(OldDictionary.tries.compactMap { t in rows.first { $0.slug == t } }) { r in
                            NavigationLink(value: VerseStep.entry(book, slug: r.slug, name: r.name)) { Text(r.name) }.buttonStyle(BigKey())
                        }
                    }
                }
            }
        }
        .task(id: tries) {
            let b = book
            rows = await Task.detached(priority: .userInitiated) { Result { try OldDictionary.names(of: b) } }.value
        }
    }

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color("Muted")).accessibilityHidden(true)
            TextField("", text: $query, prompt: Text("Find a word, such as Manna").foregroundStyle(Color("Muted")))
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityLabel("Search \(book.title)")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color("Muted")).frame(width: 44, height: 44) }
                    .accessibilityLabel("Clear")
            }
        }
        .foregroundStyle(Color("Ink"))
        .padding(.leading, 16)
        .padding(.trailing, query.isEmpty ? 16 : 4)
        .frame(minHeight: 50)
        .background(Capsule().fill(Color("SurfaceRaised")))
    }

    private func letters(_ all: [String], picked: String?) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], spacing: 4) {
            ForEach(all, id: \.self) { l in
                Button {
                    query = ""
                    letter = l
                } label: {
                    Text(l.uppercased()).font(.body.weight(.semibold)).foregroundStyle(l == picked ? Color.accentColor : Color("Muted"))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if l == picked { RoundedRectangle(cornerRadius: 12).fill(Color("AccentSoft")) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(l == picked ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Entries by letter")
    }

    private func link(_ r: OldDictionary.Row) -> some View {
        NavigationLink(value: VerseStep.entry(book, slug: r.slug, name: r.name)) {
            Text(r.name).font(.system(.body, design: .serif)).foregroundStyle(Color("LinkBlue")).multilineTextAlignment(.leading).padding(.vertical, 6)
        }
        .buttonStyle(RowStyle())
    }
}
