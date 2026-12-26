// Life in Bible times: the customs behind a verse, in the words of James M.
// Freeman's Hand-Book of Bible Manners and Customs (1874), as
// web/src/ui/extras/customs.extra.tsx and customs/ have them.

import SwiftUI

struct CustomsNote: VerseNote {
    let id = "customs", title = "Life in Bible times"
    let depth = Depth.study, group = NoteGroup.writers, isCommentary = true

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= self.depth else { return nil }
        return await Task.detached(priority: .userInitiated) { try? Customs.line(v) }.value
    }

    func page(_ v: Int) -> AnyView { AnyView(CustomsPage(verse: v)) }
}

enum Customs {
    static let source = "James M. Freeman, Hand-Book of Bible Manners and Customs (New York: Nelson and Phillips, 1874), public domain. Text transcribed by Bible Truth Publishers, as kept in the UniqueBible.app module on GitHub (darrelwright/UniqueBible_Books)."

    /// Each verse's entries by title, in Freeman's order.
    static let titles = ReadOnce { () throws -> [Int: [String]] in
        guard let f = try? StudyPacks.list("customs.json"), f["format"] as? Int == 1, let entries = f["entries"] as? [[Any]] else { throw AtlasError("customs.json could not be read") }
        var out: [Int: [String]] = [:]
        for e in entries {
            guard e.count == 3, let title = e[1] as? String, let at = e[2] as? [[Int]] else { continue }
            for r in at where r.count == 2 && r[0] <= r[1] { for v in r[0]...r[1] { out[v, default: []].append(title) } }
        }
        return out
    }

    static func line(_ v: Int) throws -> String? {
        guard let t = try titles.get()[v] else { return nil }
        return StudyLine.naming("In Bible times", t) ?? "In Bible times: the customs behind this verse"
    }

    /// What is said before the commentary notice.
    static func closed(_ entries: Int, _ place: String) -> (line: String, button: String) {
        ("James M. Freeman, a minister writing in 1874, explains \(entries > 1 ? "customs" : "a custom") behind \(place).", "Show what he wrote")
    }

    static func lead(_ v: Int, _ atlas: Atlas) -> String {
        "The way of life behind \(atlas.label(v)), as its first hearers knew it, explained by James M. Freeman, a Methodist minister, in 1874. These are his words, not the Bible’s, and some of what was known in his day has since been learned more fully."
    }

    struct Entry: Identifiable, Sendable {
        /// Its number in the book.
        let id: Int
        let title: String
        /// "Genesis 24:2–3, as Freeman quotes it (KJV): ", and the words he prints.
        let on: String, quote: String
        /// As it opens, with a long entry folded, and in full.
        let folded: [[WriterRun]], whole: [[WriterRun]]
        let isLong: Bool
        var from: String { "James M. Freeman, Hand-Book of Bible Manners and Customs (1874), no. \(id)" }
    }

    static func entries(_ v: Int, in atlas: Atlas) throws -> [Entry] {
        let p = atlas.place(of: v)
        guard let f = try StudyPacks.customs.json("extras/customs/ch/\(atlas.books[p.book].osis).\(p.chapter).json") as? [String: Any], let all = f["entries"] as? [[String: Any]] else {
            throw AtlasError("The customs of this chapter could not be read")
        }
        return all.compactMap { e in
            guard let no = e["no"] as? Int, let title = e["title"] as? String, let at = e["at"] as? [[Int]], let quote = e["quote"] as? String, let text = e["text"] as? [[Any]],
                  at.contains(where: { $0[0] <= v && v <= $0[1] }) else { return nil }
            let whole = text.map { $0.compactMap(run) }
            // Counted as the site counts it, in customs/Panel.tsx.
            let isLong = whole.reduce(0) { $0 + $1.reduce(0) { $0 + $1.length } } > WriterNote.fold * 5 / 4
            let on = at.map { atlas.label($0[0], span: $0[1] - $0[0] + 1) }.joined(separator: " and ")
            return Entry(id: no, title: title, on: "\(on), as Freeman quotes it (KJV): ", quote: "“\(quote)”", folded: isLong ? WriterNote.clip(whole, WriterNote.fold) : whole, whole: whole, isLong: isLong)
        }
    }

    private static func run(_ r: Any) -> WriterRun? {
        if let s = r as? String { return .words(s) }
        guard let r = r as? [Any], r.count == 3, let from = r[0] as? Int, let to = r[1] as? Int, let s = r[2] as? String else { return nil }
        return .verses(from, to, s)
    }

    static let facts = [
        StudyFact("Writer", "James Midwinter Freeman (1827–1900), a Methodist Episcopal minister and assistant editor of his church’s Sunday-school publications"),
        StudyFact("The book", "Hand-Book of Bible Manners and Customs, New York: Nelson and Phillips, 1874. 891 short entries in Bible order, each headed by the verse it explains."),
        StudyFact("Where it was read", "Bible Truth Publishers’ transcription, which its own note says was not proofread, as kept in the UniqueBible.app module on GitHub (darrelwright/UniqueBible_Books, commit 4017a67), read on 1 November 2026. The title page and the first entry were checked against the source, the Library of Congress copy of the 1874 printing, on 1 November 2026. Letters in Greek and Hebrew words may be misread.",
                  link: ("Library of Congress copy of the 1874 printing", "https://archive.org/details/handbookofbiblem00free")),
        StudyFact("How entries are placed", "Each entry is shown under the verses Freeman heads it with, and only where those verses hold the King James words he prints under the heading."),
    ]
}

// MARK: The page

struct CustomsPage: View {
    @PageDepth private var depth
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var got: Result<[Customs.Entry], Error>?
    @State private var tries = 0
    /// The long entries that are open in full.
    @Stays("open") private var open: Set<Int> = []

    var body: some View {
        NotePage(verse: verse, title: "Life in Bible times", source: Customs.source) {
            StudyLoading(got: got) { tries += 1 } content: { list in
                let closed = Customs.closed(list.count, app.atlas.label(verse))
                AfterNotice(line: closed.line, button: closed.button) {
                    StudyLead(words: Customs.lead(verse, app.atlas))
                    ForEach(list) { e in
                        if e.id != list.first?.id { Color("Hairline").frame(height: 1).padding(.vertical, 4) }
                        entry(e)
                    }
                    if depth == .deep { StudyFacts(rows: Customs.facts) }
                }
            }
        }
        .opensVerses()
        .task(id: tries) {
            let v = verse, atlas = app.atlas
            got = await Task.detached(priority: .userInitiated) { Result { try Customs.entries(v, in: atlas) } }.value
        }
    }

    private func entry(_ e: Customs.Entry) -> some View {
        let isWhole = !e.isLong || open.contains(e.id), words = isWhole ? e.whole : e.folded
        return VStack(alignment: .leading, spacing: 12) {
            StudyHead(e.title)
            VStack(alignment: .leading, spacing: 4) {
                Text(e.on.trimmingCharacters(in: .whitespaces)).font(.footnote.weight(.semibold))
                Text(e.quote).scripture(scale: 0.85).italic()
            }
            .foregroundStyle(Color("Muted"))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 14)
            .overlay(alignment: .leading) { Color("Hairline").frame(width: 3) }
            .accessibilityElement(children: .combine)
            ForEach(words.indices, id: \.self) { k in
                StudyWords(words: WriterText.set(words[k], cut: !isWhole && k == words.count - 1))
            }
            if e.isLong {
                Button { if isWhole { open.remove(e.id) } else { open.insert(e.id) } } label: { Text(isWhole ? "Show less" : "Read all").frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey())
                    .accessibilityHint(e.title)
            }
            Text(e.from).font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
        }
    }
}
