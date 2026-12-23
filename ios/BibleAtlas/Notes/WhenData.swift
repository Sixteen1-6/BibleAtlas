// When each part of the Bible happened and when each book was written, in the
// words of the Tyndale Open Bible Dictionary. The rules, and every word shown,
// are the site's (web/src/data/eras.ts and web/src/ui/ChapterWhen.tsx), held to
// it on all 1,189 chapters by WhenTests. Years are BC negative.

import Foundation

struct Eras: Decodable, Sendable {
    struct Cite: Decodable, Sendable, Equatable {
        let title: String, article: String
        let heading: String?

        /// "“Israel, History of” › Patriarchal Age"
        var name: String { "“\(title)”" + (heading.map { " › \($0)" } ?? "") }
    }

    /// Where one end of an era comes from: a chart's row, or a label cut from a quotation.
    struct Source: Decodable, Sendable {
        let label: String
        let event: String?, chart: String?, hedge: String?
        let cite: Cite?
    }

    /// One date the dictionary gives, and whose it is.
    struct Dated: Decodable, Sendable {
        let who: String?, label: String?, era: String?, prefersQuote: String?
        let from: Int?, to: Int?
        let undated: Bool?, prefers: Bool?
        let quote: String
        let cite: Cite
        /// The chapters it is about, first and last. None: the whole book.
        let chapters: [[Int]]?
    }

    struct Era: Decodable, Sendable {
        let id: String, name: String, quote: String
        let from: Int?, to: Int?
        let approx: Bool?
        let start: Source?, end: Source?
        let cite: Cite
        let views: [Dated]?
    }

    struct Span: Decodable, Sendable {
        struct Row: Decodable, Sendable {
            let chart: String
            let header: [String]?
            let cells: [String]
        }
        let book: Int, from: Int, to: Int, era: Int
        let quote: String?
        let cite: Cite?
        let row: Row?
    }

    struct Dates: Decodable, Sendable {
        /// The dates are stages of writing, not alternatives.
        let stages: Bool?
        let written: [Dated]
    }

    let eras: [Era]
    let ranges: [Span]
    /// By chapter of the Bible: its place in `ranges`, or -1.
    let chapters: [Int]
    let books: [Dates]

    // MARK: Reading it

    /// At hand once read, so that a page turned to has its line at once.
    @MainActor private(set) static var kept: Eras?
    @MainActor private static var reading: Task<Eras, Error>?

    @MainActor static func load() async throws -> Eras {
        if let kept { return kept }
        let task = reading ?? Task.detached(priority: .userInitiated) {
            try JSONDecoder().decode(Eras.self, from: Data(contentsOf: Atlas.folder.appendingPathComponent("eras.json")))
        }
        reading = task
        do {
            let e = try await task.value
            kept = e
            return e
        } catch {
            reading = nil
            throw error
        }
    }
}

// MARK: The site's words for a date

extension Eras {
    static let dictionary = "Tyndale Open Bible Dictionary"

    /// "930–722 BC", "AD 30–50", "6 BC – AD 30", "1446 BC", "AD 70".
    static func years(_ from: Int, _ to: Int) -> String {
        if from == to { return from < 0 ? "\(-from) BC" : "AD \(from)" }
        if to < 0 { return "\(-from)–\(-to) BC" }
        if from > 0 { return "AD \(from)–\(to)" }
        return "\(-from) BC – AD \(to)"
    }

    /// A quotation as shown: with dots where it starts or stops within a sentence.
    static func excerpt(_ q: String) -> String {
        let head = q.first.map { ("a"..."z").contains($0) } == true ? "…" : ""
        let tail = q.range(of: #"[.?!]["”’)]*$"#, options: .regularExpression) != nil ? "" : "…"
        return "\(head)\(q)\(tail)"
    }
}

extension Eras.Dated {
    /// The label as shown: a bare year with its era, and no quotation mark left without its partner.
    var shown: String {
        var s = label ?? ""
        let open = s.filter { $0 == "“" }.count, close = s.filter { $0 == "”" }.count
        if close > open, let i = s.firstIndex(of: "”") { s.remove(at: i) } else if open > close, let i = s.firstIndex(of: "“") { s.remove(at: i) }
        if era == "BC" { return "\(s) BC" }
        // Decades ("in the 60s") and ordinals ("first century") are left as they are.
        if let year = from ?? to, year > 0, s.range(of: #"\b(AD|BC)\b"#, options: .regularExpression) == nil,
           let r = s.range(of: #"\b\d{1,4}\b"#, options: .regularExpression) { s.replaceSubrange(r, with: "AD \(s[r])") }
        return s
    }

    /// The label on the line: an aside in parentheses that holds no year is left for the page.
    var short: String {
        var out = "", rest = Substring(shown)
        while let r = rest.range(of: #"\s*\([^()]*\)"#, options: .regularExpression) {
            out += rest[..<r.lowerBound]
            if rest[r].contains(where: { ("0"..."9").contains($0) }) { out += rest[r] }
            rest = rest[r.upperBound...]
        }
        return (out + rest).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whose it is, and the date.
    var title: String { (who.map { "\($0): " } ?? "") + shown }

    func isAbout(_ chapter: Int) -> Bool { chapters?.contains { $0[0] <= chapter && chapter <= $0[1] } ?? true }
    var isDated: Bool { from != nil || to != nil }
    var isPreferred: Bool { prefers == true }
}

extension Eras.Era {
    /// The years can stand beside the name: no other view of them, no doubt, and no number in the name.
    var settled: String? {
        guard views?.isEmpty != false, approx != true, let from, let to, !name.contains(where: { ("0"..."9").contains($0) }) else { return nil }
        return Eras.years(from, to)
    }
    var summary: String { settled.map { "\(name) (\($0))" } ?? name }
}

extension Eras.Dates {
    /// The dates about a chapter in the order they show, and those about other chapters.
    func views(of chapter: Int) -> (here: [Eras.Dated], elsewhere: [Eras.Dated]) {
        (written.filter { $0.isAbout(chapter) }, written.filter { !$0.isAbout(chapter) })
    }

    /// The Written part of the line: the first date, a second one when both are
    /// short, and how many there are when the line names fewer.
    func summary(_ chapter: Int) -> String {
        let w = views(of: chapter).here
        guard let first = w.first else { return "" }
        if first.undated == true { return w.count > 1 ? "date uncertain (\(w.count) views)" : "date uncertain" }
        let join = 50, long = 72
        func bare(_ s: String) -> String { s.replacingOccurrences(of: #"\s*\([^()]*\)\s*$"#, with: "", options: .regularExpression) }
        var text = first.short, named = 1
        if w.count > 1, w[1].undated != true {
            let next = w[1].short
            var both: String?
            if stages == true {
                if w.count == 2, first.from != nil, w[1].from != nil { both = "\(text) to \(next)" }
            } else if "\(text) or \(next)".utf16.count <= join {
                both = "\(text) or \(next)"
            } else if !w.contains(where: \.isPreferred), first.isDated, w[1].isDated {
                both = "\(bare(text)) or \(bare(next))"
            }
            if let both, both.utf16.count <= (stages == true ? join : long) {
                text = both
                named = 2
            }
        }
        return w.count > named ? "\(text) (\(w.count) views)" : text
    }
}

// MARK: One chapter

/// One line of the page, in the order it shows.
enum WhenLine: Sendable, Equatable {
    case era(String, years: String?)
    case quote(String)
    /// Another date the dictionary gives the era.
    case other(who: String?, String, preferred: Bool)
    /// The chapters a date is about, when they are not this one.
    case chapters(String)
    case view(who: String?, String)
    case preferred(String)
    case cite(String?, String)
    /// Where the years of an era come from: "From" or "To", what, and the sentence that qualifies it.
    case end(String, String, hedge: String?)
    case why(String, quote: String?)
    case row([String]?, [String])
}

struct ChapterWhen: Sendable {
    static let framing = "One reference work's view. Scholars date some books differently; where this dictionary names other positions, they are shown."
    static let source = "Adapted from the Tyndale Open Bible Dictionary (Tyndale House Publishers, CC BY-SA 4.0). Quotations are word for word; the choice of era for each chapter is this app's."
    /// The line of a chapter with nothing but dates of writing, until the commentary notice is
    /// finished: the dates are the dictionary's views. The site says "Written: when scholars date it".
    static let closed = "Tap for when it was written"
    /// Dates shown before the rest are asked for.
    static let few = 3

    let place: Place
    /// The era this app places the chapter in, and what places it there.
    let era: Eras.Era?
    let written: String
    let timeline: WhenTimeline
    let happened: [WhenLine]
    /// Dates that quote the same sentence are together.
    let dates: [(lines: [WhenLine], count: Int)]
    let proofHappened: [WhenLine], proofWritten: [WhenLine]

    /// Nil when there is nothing to say.
    init?(_ p: Place, _ e: Eras, _ atlas: Atlas) {
        let r = e.chapters[Int(atlas.bookChapterStart[p.book]) + p.chapter - 1]
        let span = e.ranges.indices.contains(r) ? e.ranges[r] : nil
        let era = span.map { e.eras[$0.era] }, book = e.books[p.book]
        place = p
        self.era = era
        written = book.summary(p.chapter)
        if era == nil, written.isEmpty { return nil }
        let (here, elsewhere) = book.views(of: p.chapter)
        timeline = WhenTimeline(e, atlas, book: p.book, current: span?.era, written: here)
        happened = era.map(Self.block) ?? []
        let groups = Self.grouped(here + elsewhere)
        dates = groups.map { g in
            var out: [WhenLine] = []
            for v in g {
                if let c = v.chapters, !v.isAbout(p.chapter) { out.append(.chapters(Self.name(c, atlas.books[p.book]))) }
                if v.undated != true { out.append(.view(who: v.who, v.shown)) }
            }
            out.append(.quote(Eras.excerpt(g[0].quote)))
            if g.contains(where: \.isPreferred) { out.append(.preferred("The dictionary prefers this view.")) }
            return (out, g.count)
        }
        proofHappened = era.map { Self.proof($0, span!, atlas) } ?? []
        proofWritten = groups.flatMap { g in
            Self.preference(g) + [.cite(Self.key(g), "\(Eras.dictionary), \(g[0].cite.name)")]
        }
    }

    /// The line, which names no dates of writing before the notice.
    func line(open: Bool) -> String {
        let when = era.map { "When: \($0.summary)" }
        guard open else { return when ?? Self.closed }
        return [when, written.isEmpty ? nil : "Written: \(written)"].compactMap { $0 }.joined(separator: " · ")
    }

    /// How many dates "Show more" would add.
    var folded: Int { dates.dropFirst(Self.few).reduce(0) { $0 + $1.count } }

    private static func block(_ e: Eras.Era) -> [WhenLine] {
        [.era(e.name, years: e.settled), .quote(Eras.excerpt(e.quote))]
            + (e.views ?? []).map { .other(who: $0.who, $0.shown, preferred: $0.isPreferred) }
    }

    /// "Chapters 9–14", "Psalm 137", "Psalms 107, 126".
    private static func name(_ pairs: [[Int]], _ book: Book) -> String {
        let one = pairs.reduce(0) { $0 + $1[1] - $1[0] + 1 } == 1
        let unit = book.osis == "Ps" ? (one ? "Psalm" : "Psalms") : (one ? "Chapter" : "Chapters")
        return "\(unit) \(pairs.map { $0[0] == $0[1] ? "\($0[0])" : "\($0[0])–\($0[1])" }.joined(separator: ", "))"
    }

    private static func grouped(_ views: [Eras.Dated]) -> [[Eras.Dated]] {
        var out: [[Eras.Dated]] = []
        for v in views {
            if let i = out.firstIndex(where: { $0[0].quote == v.quote && $0[0].cite.article == v.cite.article && $0[0].cite.heading == v.cite.heading }) { out[i].append(v) } else { out.append([v]) }
        }
        return out
    }

    /// What a citation is for: its dates, or the first words of a quotation that gives none.
    private static func key(_ g: [Eras.Dated]) -> String {
        let labels = g.filter { $0.undated != true }.map(\.short)
        if !labels.isEmpty { return labels.joined(separator: "; ") }
        let words = g[0].quote.components(separatedBy: " ")
        return "“\(words.prefix(7).joined(separator: " "))\(words.count > 7 ? " …" : "")”"
    }

    /// The dictionary's own words for what it prefers, when the quotation does not hold them already.
    private static func preference(_ g: [Eras.Dated]) -> [WhenLine] {
        guard let q = g.first(where: \.isPreferred)?.prefersQuote, !g[0].quote.contains(q) else { return [] }
        return [.preferred("The dictionary prefers this view: “\(Eras.excerpt(q))”")]
    }

    private static func proof(_ e: Eras.Era, _ span: Eras.Span, _ atlas: Atlas) -> [WhenLine] {
        var out: [WhenLine] = [.cite(e.name, "\(Eras.dictionary), \(e.cite.name)")]
        var ends: [(String, Eras.Source, Int)] = []
        if let s = e.start, let t = e.end, let event = s.event, event == t.event { ends = [("Date", s, e.from ?? 0)] } else {
            if let s = e.start, let y = e.from { ends.append(("From", s, y)) }
            if let t = e.end, let y = e.to { ends.append(("To", t, y)) }
        }
        for (k, s, y) in ends {
            let what = s.event.map { "\($0), \(s.label) · chart “\(s.chart ?? "")”" } ?? "\(Eras.years(y, y)) · \(s.cite?.name ?? "")"
            out.append(.end(k, what, hedge: s.hedge.map { "“\(Eras.excerpt($0))”" }))
        }
        for g in grouped(e.views ?? []) {
            out += g.map { .view(who: $0.who, $0.shown) }
            out.append(.quote(Eras.excerpt(g[0].quote)))
            out += preference(g)
            out.append(.cite(nil, "\(Eras.dictionary), \(g[0].cite.name)"))
        }
        let chapters = span.from == span.to ? "\(span.from)" : "\(span.from)–\(span.to)"
        out.append(.why("Why this chapter (\(atlas.books[span.book].name) \(chapters)):", quote: span.quote.map { "“\(Eras.excerpt($0))”" }))
        if span.quote != nil {
            if let c = span.cite { out.append(.cite(nil, "\(Eras.dictionary), \(c.name)")) }
        } else if let r = span.row {
            out += [.row(r.header, r.cells), .cite(nil, "\(Eras.dictionary), chart “\(r.chart)”")]
        }
        return out
    }
}

// MARK: The timeline

/// The eras of a Testament in time order, with this chapter's lit, and the
/// dates of its writing under them. Places are parts of the width, from 0 to 1.
struct WhenTimeline: Sendable {
    enum Fade: Sendable { case left, right }
    enum Kind: Sendable, Equatable {
        case band(other: Bool), current, view, lane
        case written(first: Bool)
    }
    /// A span of time. One side fades where the dictionary leaves its date open.
    struct Bar: Sendable {
        let kind: Kind
        let at: Double, width: Double
        let fade: Fade?
        /// A moment, or a span too short to see.
        var isTick: Bool { width < Self.least }
        static let least = 0.6 / WhenTimeline.plot
    }

    /// How much of the site's picture the plot is, in percent; the row names have the rest.
    static let plot = 82.0

    let bands: [Bar], views: [Bar], lanes: [Bar], written: [Bar]
    let ticks: [(at: Double, name: String)]
    let current: String?
    /// The first date of writing, beside its bar.
    let lead: String?
    let spoken: String

    private struct Range {
        var from: Double, to: Double
        var fade: Fade?
        let title: String

        /// An open end is drawn as a fade of `open` years.
        init?(_ from: Int?, _ to: Int?, open: Double, _ title: String) {
            guard from != nil || to != nil else { return nil }
            self.from = from.map(Double.init) ?? Double(to!) - open
            self.to = to.map(Double.init) ?? Double(from!) + open
            fade = from == nil ? .left : to == nil ? .right : nil
            self.title = title
        }
    }

    init(_ e: Eras, _ atlas: Atlas, book: Int, current at: Int?, written dates: [Eras.Dated]) {
        let nt = !atlas.books[book].isOldTestament
        let lo = nt ? -10.0 : -2200, hi = nt ? 110.0 : -100, step = nt ? 20 : 500
        let length = hi - lo, open = length * 0.12
        func x(_ y: Double) -> Double { (min(max(y, lo), hi) - lo) / length }
        func on(_ r: Range) -> Bool { r.to >= lo && r.from <= hi }
        func bar(_ r: Range, _ k: Kind) -> Bar { Bar(kind: k, at: x(r.from), width: x(r.to) - x(r.from), fade: r.fade) }
        func title(_ e: Eras.Era) -> String {
            guard let a = e.from, let b = e.to else { return e.name }
            return "\(e.name), \(e.approx == true ? "about " : "")\(Eras.years(a, b))"
        }

        // Eras with no chapters of their own are thin lanes beneath.
        var testament: [Int: Bool] = [:]
        for r in e.ranges { testament[r.era] = !atlas.books[r.book].isOldTestament }
        var main: [(i: Int, e: Eras.Era)] = [], under: [Range] = []
        for (i, era) in e.eras.enumerated() where era.from != nil || era.to != nil {
            if let t = testament[i] { if t == nt { main.append((i, era)) } } else if let r = Range(era.from, era.to, open: length, title(era)), on(r) { under.append(r) }
        }
        func start(_ e: Eras.Era) -> Double { e.from.map(Double.init) ?? Double(e.to!) - open }
        main = main.enumerated().sorted { (start($0.element.e), $0.offset) < (start($1.element.e), $1.offset) }.map(\.element)
        // An open end stops where the next era starts; two that face each other share the gap.
        var spans: [(i: Int, r: Range)] = []
        for (k, m) in main.enumerated() {
            guard var r = Range(m.e.from, m.e.to, open: open, title(m.e)) else { continue }
            if r.fade == .right, k + 1 < main.count {
                let next = main[k + 1].e
                r.to = max(r.from, min(r.to, next.from.map(Double.init) ?? (r.from + Double(next.to!)) / 2))
            }
            if r.fade == .left, k > 0 {
                let last = main[k - 1].e
                r.from = min(r.to, max(r.from, last.to.map(Double.init) ?? (Double(last.from!) + r.to) / 2))
            }
            if on(r) { spans.append((m.i, r)) }
        }
        let here = spans.contains { $0.i == at } ? at.map { e.eras[$0] } : nil
        bands = (spans.filter { $0.i != at } + spans.filter { $0.i == at }).enumerated().map { k, s in bar(s.r, s.i == at ? .current : .band(other: k % 2 == 1)) }
        lanes = under.map { bar($0, .lane) }
        let others = (here?.views ?? []).compactMap { Range($0.from, $0.to, open: open, $0.title) }.filter(on)
        views = others.map { bar($0, .view) }
        let rows = dates.compactMap { v in Range(v.from, v.to, open: open, v.title).map { (v, $0) } }.prefix(4)
        written = rows.enumerated().map { k, r in bar(r.1, .written(first: k == 0 || r.0.isPreferred)) }
        lead = rows.first?.0.short
        current = here?.name
        ticks = stride(from: Int((lo / Double(step)).rounded(.up)) * step, to: Int(hi), by: step)
            .filter { $0 != 0 }.map { (x(Double($0)), Eras.years($0, $0)) }
        spoken = [
            "Timeline, \(nt ? "10 BC to AD 110" : "2200 BC to 100 BC").",
            "Eras: \((spans.map(\.r) + under).map(\.title).joined(separator: "; ")).",
            here.map { "This chapter: \($0.summary)." },
            others.isEmpty ? nil : "Other dates for this era: \(others.map(\.title).joined(separator: "; ")).",
            rows.isEmpty ? nil : "Written: \(rows.map(\.1.title).joined(separator: "; ")).",
        ].compactMap { $0 }.joined(separator: " ")
    }
}
