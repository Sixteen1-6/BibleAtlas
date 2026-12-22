// Pieces the notes on words and people share: text that names verses, a passage
// with its original words at Deep, a label for what is unsure, and the keys.

import SwiftUI

// MARK: Data

/// Text as the site's files have it: a string, or strings and verses in reading order.
struct PieceText: Decodable, Sendable {
    struct Named: Decodable, Sendable {
        let verse: Int
        let to: Int?
        let text: String?
    }

    enum Part: Decodable, Sendable {
        case words(String), named(Named)
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let s = try? c.decode(String.self) { self = .words(s) } else { self = .named(try c.decode(Named.self)) }
        }
    }

    let parts: [Part]

    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let s = try? c.decode(String.self) { parts = s.isEmpty ? [] : [.words(s)] } else { parts = try c.decode([Part].self) }
    }

    func runs(_ a: Atlas) -> [WriterRun] {
        parts.map { p in
            switch p {
            case .words(let s): .words(s)
            case .named(let n): .verses(n.verse, n.to ?? n.verse, n.text ?? a.pieceName(n.verse, to: n.to))
            }
        }
    }

    /// As one line of plain words.
    func plain(_ a: Atlas) -> String {
        runs(a).map { r in
            switch r {
            case .words(let s), .verses(_, _, let s): s
            }
        }.joined()
    }
}

extension Atlas {
    /// "Mark 2:1–12", as refName in the site's kit.tsx.
    func pieceName(_ v: Int, to: Int? = nil) -> String { label(v, span: max(1, (to ?? v) - v + 1)) }

    func pieceBook(_ v: Int) -> String { books[Int(verseBook[v])].osis }

    static func piece<T: Decodable>(_ file: String, _ type: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: folder.appendingPathComponent(file)))
    }
}

/// Data read once, away from the main thread, and kept. If it fails, the next to ask tries again.
@MainActor final class PieceData<T: Sendable> {
    private let read: @Sendable (Atlas) throws -> T
    private var task: Task<T, Error>?
    init(_ read: @escaping @Sendable (Atlas) throws -> T) { self.read = read }

    func get(_ a: Atlas) async -> T? {
        let read = read
        let t = task ?? Task.detached(priority: .userInitiated) { try read(a) }
        task = t
        do { return try await t.value } catch {
            if task == t { task = nil }
            return nil
        }
    }
}

/// "a, b and c"
func pieceList(_ items: [String], _ last: String = "and") -> String {
    items.count < 2 ? items.first ?? "" : "\(items.dropLast().joined(separator: ", ")) \(last) \(items.last!)"
}

/// The verse as it stands in the original, as the site shows it under a passage: the main text alone.
func pieceWords(_ v: Int, in a: Atlas) async -> [OriginalWord] {
    let p = a.place(of: v)
    guard let book = try? await TextStore.shared.book(a.books[p.book].osis) else { return [] }
    return book.chapters[p.chapter - 1][a.number(of: v) - 1].words
}

// MARK: Words

/// Text whose verses open at a tap.
struct RunsPiece: View {
    let runs: [WriterRun]
    @Environment(AppModel.self) private var app

    var body: some View {
        Text(WriterText.set(runs, cut: false))
            .fixedSize(horizontal: false, vertical: true)
            .tint(Color("LinkBlue"))
            .environment(\.openURL, OpenURLAction { url in
                guard let v = WriterText.verse(url) else { return .systemAction }
                app.open(verse: v)
                return .handled
            })
    }
}

/// The plain sentence a page opens with.
struct LeadPiece: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.title3).fontDesign(.serif).foregroundStyle(Color("Ink"))
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct HeadingPiece: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.title3.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 12)
    }
}

/// Smaller words that explain.
struct HintPiece: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
    }
}

/// A plain label for what is not certain.
struct UnsurePiece: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption.weight(.medium)).foregroundStyle(Color("Muted"))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color("Muted").opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
    }
}

/// A label and what belongs to it.
struct FactPiece<Content: View>: View {
    let name: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// The box a note's own part stands in, as a passage does.
    func noteCard() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
    }
}

/// A large key whose words may run to a second line.
struct PieceKey: ButtonStyle {
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 25).fill(Color("SurfaceRaised")))
            .opacity(on ? (configuration.isPressed ? 0.7 : 1) : 0.35)
            .contentShape(RoundedRectangle(cornerRadius: 25))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// A step one level down on this page, there until it is that deep (GoDeeper on the
/// site). The reader's own level stays as it is.
struct DeeperPiece: View {
    let to: Depth
    let words: String
    @PageDepth private var depth
    @Environment(\.steps) private var steps

    init(_ to: Depth, _ words: String) { self.to = to; self.words = words }

    var body: some View {
        if depth < to {
            Button(words) { withAnimation { steps.deepen(to) } }
                .buttonStyle(PieceKey())
                .accessibilityHint("Shows more on this page")
        }
    }
}

// MARK: A passage

/// A verse in its card, and at Deep its Hebrew or Greek, which opens word by word.
struct VersePiece: View {
    @PageDepth private var depth
    let verse: Int
    init(_ verse: Int) { self.verse = verse }
    @Environment(AppModel.self) private var app
    @State private var words: [OriginalWord] = []

    var body: some View {
        VStack(spacing: 6) {
            NotePassage(verse: verse)
            if depth >= .deep, !words.isEmpty {
                let old = app.atlas.books[Int(app.atlas.verseBook[verse])].isOldTestament
                NavigationLink(value: VerseStep.words(verse)) {
                    HStack(spacing: 10) {
                        if old { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true) }
                        Text(words.map { OriginalWords.script($0.text) }.joined(separator: " "))
                            .font(old ? .title2 : .title3).fontDesign(.serif).foregroundStyle(Color("Ink"))
                            .lineSpacing(6)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(\.layoutDirection, old ? .rightToLeft : .leftToRight)
                        if !old { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 18).strokeBorder(Color("Hairline")))
                    .contentShape(RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("The \(OriginalWords.language(words, app.atlas, verse)) of \(app.atlas.label(verse)), word by word")
            }
        }
        .task(id: depth) {
            if depth >= .deep, words.isEmpty { words = await pieceWords(verse, in: app.atlas).filter { !$0.otherEditionsOnly && !$0.text.isEmpty } }
        }
    }
}

/// While a page's words are read: a blink. If they cannot be, one line that says so.
struct WaitingPiece: View {
    let failed: Bool
    var body: some View {
        if failed { Text("This could not be opened.").foregroundStyle(Color("Muted")) } else { Color.clear.frame(height: 1) }
    }
}
