// A writer's words as they are set, and the pages one tap behind a card: all
// of them, what the book is, and where these come from.

import SwiftUI

enum WriterText {
    /// The link a verse named in a note carries.
    static func url(_ v: Int) -> URL { URL(string: "atlasverse:\(v)")! }
    static func verse(_ url: URL) -> Int? { url.scheme == "atlasverse" ? Int(url.absoluteString.dropFirst("atlasverse:".count)) : nil }

    static func set(_ runs: [WriterRun], cut: Bool) -> AttributedString {
        var out = AttributedString()
        for r in runs {
            switch r {
            case .words(let s):
                for (k, part) in s.components(separatedBy: WriterNote.leftOut).enumerated() {
                    if k > 0 {
                        var gap = AttributedString(WriterNote.leftOut)
                        gap.font = .footnote
                        gap.foregroundColor = Color("Muted")
                        out += gap
                    }
                    out += AttributedString(part)
                }
            case .verses(let from, _, let s):
                var name = AttributedString(s)
                name.link = url(from)
                name.underlineStyle = .single
                out += name
            }
        }
        return cut ? out + AttributedString("…") : out
    }
}

/// Who wrote it, in what book and when.
struct WriterHead: View {
    let card: WriterCard
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.name).font(.title3.weight(.bold)).foregroundStyle(Color("Ink")).accessibilityAddTraits(.isHeader)
            if let book = card.book { Text("\(book).").font(.footnote).foregroundStyle(Color("Muted")) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 14)
    }
}

/// A writer's lines in order. `all` opens them in full, where some are folded.
struct WriterLines: View {
    let lines: [WriterLine]
    var all: () -> Void = {}

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { row(lines[$0], first: $0 == 0) }
        }
        .tint(Color("LinkBlue"))
    }

    @ViewBuilder private func row(_ l: WriterLine, first: Bool) -> some View {
        switch l {
        case .on(let s):
            Text(s).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityAddTraits(.isHeader)
                .padding(.top, first ? 0 : 12).padding(.bottom, 6)
        case .who(let name, let note, let cite):
            (Text(name).fontWeight(.semibold).foregroundStyle(Color("Ink"))
                + Text("\(note.map { ", \($0)" } ?? "")\(cite.isEmpty ? "" : " \(cite)")").foregroundStyle(Color("Muted")))
                .font(.subheadline).accessibilityAddTraits(.isHeader)
                .padding(.top, first ? 0 : 6).padding(.bottom, 4)
        case .words(let runs, let cut):
            Text(WriterText.set(runs, cut: cut)).scripture(scale: 0.9).foregroundStyle(Color("Ink"))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
        case .quiet(let s, let source, let url):
            VStack(alignment: .leading, spacing: 0) {
                Text(s).font(.footnote).foregroundStyle(Color("Muted"))
                if let source, let url = url.flatMap(URL.init) {
                    SwiftUI.Link(destination: url) { Text("Source: \(source)").font(.footnote).multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle()) }
                }
            }
            .padding(.bottom, 10)
        // The dots at the end of the words say it, and the card's one "Read all" opens every one.
        case .readAll: EmptyView()
        case .more(let n): QuietKey("Show \(n) more of the Fathers", act: all).padding(.bottom, 6)
        }
    }
}

/// A quiet step: words alone, with room for a thumb.
struct QuietKey: View {
    let name: String
    let act: () -> Void
    init(_ name: String, act: @escaping () -> Void) { self.name = name; self.act = act }
    var body: some View {
        Button(action: act) {
            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Color("LinkBlue"))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The end of every card.
struct WriterFoot: View {
    let hasBook: Bool
    let book: () -> Void
    let about: () -> Void
    let notice: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color("Hairline").frame(height: 1).padding(.top, 4).padding(.bottom, 10)
            Text("Commentary, not God’s Word").font(.footnote).foregroundStyle(Color("Muted"))
            QuietKey("See the notice again", act: notice)
            if hasBook { QuietKey("About this book", act: book) }
            QuietKey("Sources, and how these are chosen", act: about)
        }
        .padding(.bottom, 18)
    }
}

/// A page over the card, put away by the thumb.
private struct WriterPageFrame<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .frame(maxWidth: 640, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
            }
            .background(Color("Surface"))
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey())
                    .frame(maxWidth: 640)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background { Color("Surface").ignoresSafeArea() }
                    .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Surface"))
    }
}

/// Everything a writer wrote on the verse.
struct WriterPage: View {
    let card: WriterCard
    let place: String
    var body: some View {
        WriterPageFrame(title: place) {
            WriterHead(card: card)
            WriterLines(lines: card.whole)
            Text("Commentary, not God’s Word").font(.footnote).foregroundStyle(Color("Muted")).padding(.top, 8)
        }
    }
}

/// What a book is, who made it and where it can be read: its card on the site's Sources shelf.
struct WriterBookPage: View {
    let shelf: String
    var title = "About this book"
    @State private var book: WriterSource?
    @State private var failed = false

    var body: some View {
        WriterPageFrame(title: title) {
            if let b = book {
                VStack(alignment: .leading, spacing: 14) {
                    Text(b.title).font(.system(.title2, design: .serif, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Text(b.what)
                    fact("By", b.by)
                    if let when = b.when { fact("When", when) }
                    fact("License", b.licenseWords)
                    if let p = b.read, let u = p.url.flatMap(URL.init) { page("Read it", "free at \(p.label ?? "its site")", u) }
                    if let p = b.find, let u = p.url.flatMap(URL.init) { page("Find it", p.label ?? "", u) }
                    fact("Full citation", b.citation)
                    if let note = b.licenseNote { Text(note).font(.footnote).foregroundStyle(Color("Muted")) }
                }
                .foregroundStyle(Color("Ink"))
            } else if failed {
                Text("This could not be opened.").foregroundStyle(Color("Muted"))
            }
        }
        .task {
            let id = shelf
            book = await Task.detached(priority: .userInitiated) { try? WriterShelf.shared.source(id) }.value
            failed = book == nil
        }
    }

    private func fact(_ name: String, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
            Text(words).font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }

    private func page(_ name: String, _ label: String, _ url: URL) -> some View {
        SwiftUI.Link(destination: url) {
            Text("\(name) \(Text(label).font(.footnote))").font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                .foregroundStyle(Color("LinkBlue")).frame(minHeight: 44).contentShape(Rectangle())
        }
    }
}

/// Where these come from, how they are chosen, where to read more, and the notice.
struct WritersAbout: View {
    let verse: Int
    /// True to see the notice, false to close commentary again.
    let notice: (Bool) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        WriterPageFrame(title: "Christian writers") {
            Text(WriterWork.lead(app.atlas.label(verse))).font(.body).foregroundStyle(Color("Ink"))
            head("Commentary")
            if Commentary.shared.isOpen {
                Text("Commentary is open on this device.").font(.subheadline).foregroundStyle(Color("Muted"))
                QuietKey("See the notice again") { notice(true) }
                QuietKey("Close commentary again") { notice(false) }
            } else {
                QuietKey("See the notice") { notice(true) }
            }
            head("How these are chosen")
            ForEach(WriterWork.chosen, id: \.of) { x in
                VStack(alignment: .leading, spacing: 2) {
                    Text(x.of).font(.subheadline.weight(.semibold)).foregroundStyle(Color("Ink"))
                    Text(x.how).font(.subheadline).foregroundStyle(Color("Muted"))
                }
                .padding(.bottom, 12)
                .accessibilityElement(children: .combine)
            }
            // These lead to commentary too, so they wait for the notice.
            if Commentary.shared.isOpen { elsewhere }
            head("Sources")
            Text(WriterWork.source).font(.footnote).foregroundStyle(Color("Muted"))
        }
    }

    @ViewBuilder private var elsewhere: some View {
        head("Read more on other websites")
        ForEach(WriterLink.on(verse, in: app.atlas)) { l in
            if let url = URL(string: l.url) {
                SwiftUI.Link(destination: url) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l.label).font(.subheadline.weight(.medium)).foregroundStyle(Color("LinkBlue"))
                        Text(l.site).font(.footnote).foregroundStyle(Color("Muted"))
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                    .contentShape(Rectangle())
                }
            }
        }
        Text(WriterLink.about).font(.footnote).foregroundStyle(Color("Muted")).padding(.top, 4)
    }

    private func head(_ s: String) -> some View {
        Text(s).font(.system(.title3, design: .serif, weight: .semibold)).foregroundStyle(Color("Ink"))
            .accessibilityAddTraits(.isHeader).padding(.top, 24).padding(.bottom, 8)
    }
}
