// What the notes that are people's words share: the notice before them, the
// passages they name, their credits, and the packs their data comes in.

import SwiftUI

/// A verse or a passage, its last verse included.
struct NoteSpan: Hashable, Sendable {
    let from: Int, to: Int
    var count: Int { to - from + 1 }
    func contains(_ v: Int) -> Bool { from <= v && v <= to }
}

extension Atlas {
    func label(_ s: NoteSpan) -> String { label(s.from, span: s.count) }
}

/// Part of a line of credits.
enum CreditRun: Sendable, Equatable {
    case words(String)
    /// Words that open a work's card on the Sources shelf.
    case about(String, shelf: String)
    /// Words that open a page elsewhere.
    case page(String, url: String)
}

enum NoteText {
    private static let quoted = try! NSRegularExpression(pattern: "\"([^\"]*)\"")
    private static let apostrophe = try! NSRegularExpression(pattern: "([A-Za-z0-9_])'([A-Za-z0-9_])")

    /// Curly quotes and apostrophes, as the site sets the plain ones of its notes.
    static func smart(_ s: String) -> String {
        var t = s
        for (r, with) in [(quoted, "“$1”"), (apostrophe, "$1’$2")] {
            t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: with)
        }
        return t
    }

    /// The evidence as a sentence that `lead` begins.
    static func behind(_ lead: String, _ evidence: String) -> String {
        "\(lead): \(smart(evidence.replacing(/\.\s*$/, with: "")))."
    }

    /// The site's page for telling it that a note is wrong.
    static func correction(title: String, body: String) -> String {
        "https://github.com/Sixteen1-6/BibleAtlas/issues/new?title=\(encoded(title))&body=\(encoded(body))"
    }

    /// As the browser's encodeURIComponent.
    private static func encoded(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")) ?? ""
    }

    static func set(_ runs: [CreditRun]) -> AttributedString {
        runs.reduce(into: AttributedString()) { out, r in
            switch r {
            case .words(let s): out += AttributedString(s)
            case .about(let s, let shelf):
                var name = AttributedString(s)
                name.link = URL(string: "atlasshelf:\(shelf)")
                name.underlineStyle = Text.LineStyle(pattern: .dot)
                out += name
            case .page(let s, let url):
                var name = AttributedString(s)
                name.link = URL(string: url)
                out += name
            }
        }
    }
}

/// Something read once, away from the main thread, and kept. A failure is tried again.
final class ReadOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: T?
    private let read: @Sendable () throws -> T
    init(_ read: @escaping @Sendable () throws -> T) { self.read = read }

    func get() throws -> T {
        lock.lock()
        defer { lock.unlock() }
        if let kept { return kept }
        let t = try read()
        kept = t
        return t
    }
}

/// The site's small files, joined into packs by scripts/pack.sh.
final class NotePacks: @unchecked Sendable {
    private let folder: URL
    private let places: ReadOnce<[String: (pack: Int, at: Int, size: Int)]>
    /// Packs last opened, about half a megabyte each.
    private let packs = NSCache<NSNumber, NSData>()

    init(_ name: String) {
        let folder = Atlas.folder.appendingPathComponent(name)
        self.folder = folder
        packs.countLimit = 4
        places = ReadOnce {
            try String(contentsOf: folder.appendingPathComponent("index.txt"), encoding: .utf8).split(separator: "\n").reduce(into: [:]) { out, row in
                let p = row.split(separator: " ")
                if p.count == 4, let pack = Int(p[1]), let at = Int(p[2]), let size = Int(p[3]) { out[String(p[0])] = (pack, at, size) }
            }
        }
    }

    static func opened(_ url: URL) throws -> Data { try NSData(contentsOf: url).decompressed(using: .lzma) as Data }

    func file(_ name: String) throws -> Data {
        guard let p = try places.get()[name] else { throw AtlasError("The notes have no \(name)") }
        let pack: NSData
        if let had = packs.object(forKey: p.pack as NSNumber) { pack = had } else {
            pack = try Self.opened(folder.appendingPathComponent("\(p.pack)")) as NSData
            packs.setObject(pack, forKey: p.pack as NSNumber)
        }
        guard p.at + p.size <= pack.length else { throw AtlasError("\(name) is cut short") }
        return pack.subdata(with: NSRange(location: p.at, length: p.size))
    }

    func has(_ name: String) throws -> Bool { try places.get()[name] != nil }
    func json(_ name: String) throws -> Any { try JSONSerialization.jsonObject(with: file(name)) }
}

/// The key to the commentary notice a page shows at its foot, by the thumb.
struct ClosedKey: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) { value = value ?? nextValue() }
}

/// People's words about the Bible: until the reader has finished the notice, the
/// site's closed line in their place, with its button at the foot of the page
/// (`noteFoot`); then the words, and the reminder.
struct AfterNotice<Content: View>: View {
    let line: String
    let button: String
    @ViewBuilder let content: () -> Content
    @State private var asking = false
    @AccessibilityFocusState private var atStart: Bool

    static var reminder: String { "Commentary, not God’s Word" }
    static var again: String { "See the notice again" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if Commentary.shared.isOpen {
                VStack(alignment: .leading, spacing: 14) { content() }
                    .accessibilityElement(children: .contain)
                    .accessibilityFocused($atStart)
                VStack(alignment: .leading, spacing: 0) {
                    Color("Hairline").frame(height: 1).padding(.bottom, 10)
                    Text(Self.reminder).font(.footnote).foregroundStyle(Color("Muted"))
                    QuietKey(Self.again) { asking = true }
                }
                .padding(.top, 4)
            } else {
                Text(line).scripture(scale: 0.9).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
                    .preference(key: ClosedKey.self, value: button)
            }
        }
        .commentaryNotice(isPresented: $asking)
        .onChange(of: Commentary.shared.isOpen) { _, isOpen in
            guard isOpen else { return }
            // Once the notice is off the screen.
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                atStart = true
            }
        }
    }
}

/// A passage a note names, and what is said of it there.
struct PassageKey: Hashable, Sendable {
    let span: NoteSpan
    /// "Quotes Psalm 8:2", where the link is a quotation.
    var quote: String?
    /// The links map does not have this one.
    var isDashed = false

    /// Said of it on the site when a mouse rests there.
    var about: String? { quote.map { "\($0), as the BSB's own footnotes show." } }
    static let dashed = "The cross-reference map has no arc for this link, so it is drawn dashed."
}

/// The passages a note names, as keys. A tap shows the words of one here, so the
/// reader keeps the place; a tap on the words opens it on the page.
struct PassageKeys<Extra: View>: View {
    let keys: [PassageKey]
    @ViewBuilder let extra: () -> Extra
    @Stays private var open: Int?
    /// The name of what opens, for the page to bring it into view.
    @State private var name = UUID().uuidString
    @Environment(\.reveal) private var reveal
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still

    /// `part` is the part of the page they are in: two parts can name the same passages.
    init(keys: [PassageKey], in part: String, @ViewBuilder extra: @escaping () -> Extra) {
        self.keys = keys
        self.extra = extra
        _open = Stays(wrappedValue: nil, "passage of \(part)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Flow(spacing: 8) {
                ForEach(keys.indices, id: \.self) { key($0) }
                extra()
            }
            if let i = open, keys.indices.contains(i) {
                let k = keys[i]
                PassageWords(span: k.span, kind: k.about, note: k.isDashed ? PassageKey.dashed : nil, fill: "SurfaceRaised")
                    .id("\(name) \(i)")
                    .transition(still ? .identity : .opacity)
            }
        }
    }

    private func key(_ i: Int) -> some View {
        let k = keys[i], on = open == i, name = app.atlas.label(k.span)
        return Button {
            withAnimation(still ? nil : .snappy(duration: 0.2)) { open = on ? nil : i }
            if !on { reveal?("\(self.name) \(i)") }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if k.quote != nil { Text("“").font(.system(.body, design: .serif, weight: .bold)).foregroundStyle(Color.accentColor) }
                Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Color("LinkBlue"))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color(on ? "AccentSoft" : "Surface")))
            .overlay(Capsule().strokeBorder(Color(on ? "Muted" : "Hairline"), style: StrokeStyle(lineWidth: 1, dash: k.isDashed ? [4, 3] : [])))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(k.quote.map { "\(name), \($0.prefix(1).lowercased())\($0.dropFirst())" } ?? name)
        .accessibilityHint(on ? "Puts its words away" : "Shows its words here")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension PassageKeys where Extra == EmptyView {
    init(spans: [NoteSpan], in part: String) {
        self.init(keys: spans.map { PassageKey(span: $0) }, in: part) { EmptyView() }
    }
}

/// A passage's words in the BSB. A tap opens it on the page. With `original`, its
/// Hebrew or Greek is under it at Deep, as on the site; a tap there goes word by word.
struct PassageWords: View {
    @PageDepth private var depth
    let span: NoteSpan
    var kind: String?
    var note: String?
    var fill = "Surface"
    var original = false
    /// The most verses shown; past them the page has the rest.
    var most = 3
    @Environment(AppModel.self) private var app
    @State private var words: [Int: String] = [:]

    var body: some View {
        let shown = Array(span.from...min(span.to, span.from + most - 1))
        VStack(alignment: .leading, spacing: 8) {
            Button { app.open(verse: span.from) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if let kind { Text(kind).font(.footnote.weight(.semibold)).foregroundStyle(Color.accentColor) }
                    HStack(alignment: .firstTextBaseline) {
                        Text(app.atlas.label(span)).font(.headline).foregroundStyle(Color("LinkBlue"))
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
                    }
                    ForEach(shown, id: \.self) { v in
                        Text(verse(v, last: shown.last!)).scripture(scale: 0.85).foregroundStyle(Color("Ink"))
                    }
                    if let note { Text(note).font(.footnote).foregroundStyle(Color("Muted")).padding(.top, 2) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens it on the page")
            if original, depth >= .deep {
                ForEach(shown, id: \.self) { v in if let w = words[v] { line(w, v) } }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(fill)))
        .task(id: depth) {
            guard original, depth >= .deep, words.isEmpty else { return }
            for v in shown {
                let w = await OriginalWords.of(v, in: app.atlas)
                if !w.isEmpty { words[v] = w.map { OriginalWords.script($0.text) }.joined(separator: " ") }
            }
        }
    }

    private func verse(_ v: Int, last: Int) -> AttributedString {
        let text = app.atlas.bsb[v]
        var out = AttributedString(text.isEmpty ? omittedVerse : text)
        if span.count > 1 {
            var n = AttributedString("\(app.atlas.number(of: v)) ")
            n.font = .footnote.weight(.semibold)
            n.foregroundColor = .accentColor
            out = n + out
        }
        return v == last && v < span.to ? out + AttributedString(" …") : out
    }

    private func line(_ w: String, _ v: Int) -> some View {
        let hebrew = app.atlas.books[Int(app.atlas.verseBook[v])].isOldTestament
        return NavigationLink(value: VerseStep.words(v)) {
            Text(w).font(hebrew ? .title2 : .title3).fontDesign(.serif).lineSpacing(6).foregroundStyle(Color("Ink"))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .environment(\.layoutDirection, hebrew ? .rightToLeft : .leftToRight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(app.atlas.label(v)) in \(hebrew ? "Hebrew or Aramaic" : "Greek")")
        .accessibilityHint("Goes through it word by word")
    }
}

/// A row that leads on to another page.
struct NoteLinkRow: View {
    let name: String
    var body: some View {
        HStack(spacing: 10) {
            Text(name).font(.body.weight(.medium)).foregroundStyle(Color("LinkBlue"))
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
        }
        .padding(16)
        .frame(minHeight: 56)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
        .contentShape(RoundedRectangle(cornerRadius: 18))
    }
}

extension View {
    /// A work named in a credit opens its card on the Sources shelf.
    func opensSources() -> some View { modifier(OpensSources()) }
}

private struct OpensSources: ViewModifier {
    private struct Work: Identifiable { let id: String }
    @State private var work: Work?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "atlasshelf" else { return .systemAction }
                work = Work(id: String(url.absoluteString.dropFirst("atlasshelf:".count)))
                return .handled
            })
            .sheet(item: $work) { WriterBookPage(shelf: $0.id, title: "About this source") }
    }
}
