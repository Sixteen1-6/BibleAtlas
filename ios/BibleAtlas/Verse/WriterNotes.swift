// What Christian writers wrote on a verse, read as the site reads it
// (web/src/ui/extras/voices/model.ts and Panel.tsx) from packs that
// scripts/copy-data.sh makes of the site's own files. Read away from the main
// thread; what was read last is kept, so the next verse is at once.

import Foundation

/// Words, or words that name a passage.
enum WriterRun: Sendable, Equatable {
    case words(String)
    case verses(Int, Int, String)

    /// Lengths are counted as the site counts them.
    var length: Int {
        switch self {
        case .words(let s): s.utf16.count
        case .verses(_, _, let s): s.utf16.count
        }
    }
}

/// One line of a writer's card, in the order it shows.
enum WriterLine: Sendable {
    /// "On verses 6–8", when a note is on more than the verse.
    case on(String)
    /// Whose words come next: a Father, or a heading; who that is; where it is from.
    case who(String, note: String?, cite: String)
    case words([WriterRun], cut: Bool)
    /// Said by the app: what is left out here, and why.
    case quiet(String, source: String? = nil, url: String? = nil)
    /// "Read all", where words are folded.
    case readAll
    /// How many more of the Fathers there are.
    case more(Int)
}

/// One work's words on a verse.
struct WriterCard: Identifiable, Sendable {
    let id: Int
    let name: String
    /// The book, and when it was written, or nil where nothing of it is shown.
    let book: String?
    let shelf: String
    /// As it opens, with long notes folded, and in full.
    let folded: [WriterLine]
    let whole: [WriterLine]
    let isFolded: Bool
}

enum WritersIndex {
    /// How many works have a note on a verse.
    static func count(_ v: Int, in atlas: Atlas) async -> Int {
        await Task.detached(priority: .userInitiated) { (try? WriterShelf.shared.index())?.works(on: v).count ?? 0 }.value
    }
}

/// voices.json: which works are on which verse, and who wrote what.
final class WriterIndex: @unchecked Sendable {
    private let has: [UInt8], more: [UInt8]
    let parts: [[Int]]
    private let finished: [Int: String]
    private let writers: [Int: String]
    private let who: [(name: String, note: String, books: [Int])]
    private let gone: [(from: Int, to: Int, line: String, why: [String])]
    private let why: [String: (String, String)]

    init(_ data: Data) throws {
        guard let f = try JSONSerialization.jsonObject(with: data) as? [String: Any], let has = f["has"] as? String, let parts = f["parts"] as? [[Int]] else {
            throw AtlasError("writers.json could not be read")
        }
        self.has = Array(has.utf8)
        more = Array((f["more"] as? String ?? "").utf8)
        self.parts = parts
        var finished: [Int: String] = [:], writers: [Int: String] = [:], why: [String: (String, String)] = [:]
        for r in f["finished"] as? [[Any]] ?? [] { if let b = r[0] as? Int { finished[b] = r[1] as? String } }
        for r in f["writers"] as? [[Any]] ?? [] {
            guard let w = r[0] as? Int, let books = r[2] as? [Int] else { continue }
            for b in books { writers[w * 100 + b] = r[1] as? String }
        }
        for r in f["why"] as? [[String]] ?? [] { why[r[0]] = (r[1], r[2]) }
        self.finished = finished
        self.writers = writers
        self.why = why
        who = (f["who"] as? [[Any]] ?? []).compactMap { r in
            guard let n = r[0] as? String, let note = r[1] as? String, let books = r[2] as? [Int] else { return nil }
            return (n, note, books)
        }
        gone = (f["gone"] as? [[Any]] ?? []).compactMap { r in
            guard let a = r[0] as? Int, let b = r[1] as? Int, let line = r[2] as? String, let why = r[3] as? [String] else { return nil }
            return (a, b, line, why)
        }
    }

    /// The works with a note on a verse, oldest first.
    func works(on v: Int) -> [Int] {
        func bits(_ a: [UInt8]) -> Int { a.indices.contains(v) ? Int(a[v]) - 48 : 0 }
        let all = bits(has) | bits(more) << 6
        return WriterWork.oldestFirst.filter { all & (1 << $0) != 0 }
    }

    /// Who wrote a work's notes on a book, where that is not the work's own name.
    func writer(_ w: Int, book: Int) -> String? { w == WriterWork.finished ? finished[book] : writers[w * 100 + book] }

    /// Who a Father's name stands for, where the name alone could mislead.
    func whoIs(_ name: String, book: Int) -> String? { who.first { $0.name == name && ($0.books.isEmpty || $0.books.contains(book)) }?.note }

    /// The line for a passage of the Fathers whose quotations are all left out.
    func gone(on v: Int) -> [WriterLine]? {
        guard let g = gone.first(where: { $0.from <= v && v <= $0.to }) else { return nil }
        return [.quiet(g.line)] + whys(g.why)
    }

    func whys(_ list: [String]) -> [WriterLine] { list.map { .quiet($0, source: why[$0]?.0, url: why[$0]?.1) } }

    /// The writers on a verse as one line names them: in full, or by surname
    /// when the full names would make the line long.
    func line(on v: Int, book: Int) -> String {
        func names(short: Bool) -> String {
            var out: [String] = []
            for w in works(on: v) {
                let by = writer(w, book: book), work = WriterWork.all[w]
                let n = short ? by.map { String($0.split(separator: " ").last ?? "") } ?? work.brief : by ?? work.short
                if !out.contains(n) { out.append(n) }
            }
            return out.count < 2 ? out.first ?? "" : "\(out.dropLast().joined(separator: ", ")) and \(out.last!)"
        }
        let full = names(short: false)
        return full.utf16.count <= 50 ? full : names(short: true)
    }
}

final class WriterShelf: @unchecked Sendable {
    static let shared = WriterShelf()
    private static let folder = Atlas.folder.appendingPathComponent("writers")

    private let lock = NSLock()
    private var kept: WriterIndex?
    /// Where each of the site's files is: its pack, where it starts there and its length.
    private var places: [String: (pack: Int, at: Int, size: Int)] = [:]
    /// Packs last opened, about half a megabyte each.
    private let packs = NSCache<NSNumber, NSData>()

    private init() { packs.countLimit = 12 }

    func index() throws -> WriterIndex {
        lock.lock()
        defer { lock.unlock() }
        if let kept { return kept }
        let i = try WriterIndex(Data(contentsOf: Atlas.folder.appendingPathComponent("writers.json")))
        kept = i
        return i
    }

    private func place(of file: String) throws -> (pack: Int, at: Int, size: Int) {
        lock.lock()
        defer { lock.unlock() }
        if places.isEmpty {
            for row in try String(contentsOf: Self.folder.appendingPathComponent("index.txt"), encoding: .utf8).utf8.split(separator: 10) {
                let p = row.split(separator: 32)
                guard p.count == 4, let pack = Int(Substring(p[1])), let at = Int(Substring(p[2])), let size = Int(Substring(p[3])) else { continue }
                places[String(Substring(p[0]))] = (pack, at, size)
            }
        }
        guard let p = places[file] else { throw AtlasError("The writers' notes have no \(file)") }
        return p
    }

    private static func opened(_ name: String) throws -> NSData {
        try NSData(contentsOf: folder.appendingPathComponent(name)).decompressed(using: .lzma)
    }

    /// The items of one of the site's files that are on a verse, as the file has them.
    private func items(_ file: String, on v: Int) throws -> [[Any]] {
        let p = try place(of: file)
        let pack: NSData
        if let had = packs.object(forKey: p.pack as NSNumber) { pack = had } else {
            pack = try Self.opened(String(p.pack))
            packs.setObject(pack, forKey: p.pack as NSNumber)
        }
        guard p.at + p.size <= pack.length else { throw AtlasError("The writers' notes in \(file) are cut short") }
        let top = try JSONSerialization.jsonObject(with: pack.subdata(with: NSRange(location: p.at, length: p.size))) as? [String: Any]
        guard let all = top?["items"] as? [[Any]] else { throw AtlasError("The writers' notes in \(file) could not be read") }
        return all.filter { x in
            guard x.count >= 4, let from = x[1] as? Int, let to = x[2] as? Int else { return false }
            return from <= v && v <= to
        }
    }

    /// The site's files with a verse's notes.
    private func files(_ v: Int, _ atlas: Atlas, _ i: WriterIndex) -> [String] {
        let ws = i.works(on: v), p = atlas.place(of: v), osis = atlas.books[p.book].osis
        var out: [String] = []
        if ws.contains(where: { $0 < WriterWork.full }), let k = i.parts[p.book].lastIndex(where: { $0 <= p.chapter }) { out.append("\(osis).\(k).json") }
        let own = "\(osis).\(p.chapter).json"
        if ws.contains(where: { [WriterWork.full, WriterWork.finished, WriterWork.jfb].contains($0) }) { out.append("full/\(own)") }
        if ws.contains(WriterWork.kd) { out.append("kd/\(own)") }
        if ws.contains(WriterWork.barnes) { out.append("barnes/\(own)") }
        if ws.contains(where: { [WriterWork.galatians, WriterWork.genesis].contains($0) }) { out.append("luther/\(own)") }
        return out
    }

    /// Every writer on a verse, oldest first.
    func cards(_ v: Int, in atlas: Atlas) async throws -> [WriterCard] {
        let i = try index()
        let files = files(v, atlas, i)
        // Each file is in a pack of its own, opened side by side.
        let found = try await withThrowingTaskGroup(of: (Int, [WriterNote]).self) { group in
            for (k, f) in files.enumerated() {
                group.addTask { (k, try self.items(f, on: v).map(WriterNote.init)) }
            }
            var out = [[WriterNote]](repeating: [], count: files.count)
            for try await (k, notes) in group { out[k] = notes }
            return out.flatMap { $0 }
        }
        let book = Int(atlas.verseBook[v])
        return WriterWork.oldestFirst.compactMap { w in
            let mine = found.enumerated().filter { $0.element.work == w }
                .sorted { ($0.element.to - $0.element.from, $0.offset) < ($1.element.to - $1.element.from, $1.offset) }.map(\.element)
            let work = WriterWork.all[w]
            guard !mine.isEmpty else {
                guard w == WriterWork.fathers, let gone = i.gone(on: v) else { return nil }
                return WriterCard(id: w, name: work.name, book: nil, shelf: work.shelf, folded: gone, whole: gone, isFolded: false)
            }
            let by = i.writer(w, book: book)
            let folded = mine.flatMap { $0.lines(on: v, atlas, i, whole: false) }
            return WriterCard(
                id: w, name: by ?? work.name, book: WriterWork.bookLine(w, writer: by), shelf: work.shelf,
                folded: folded, whole: mine.flatMap { $0.lines(on: v, atlas, i, whole: true) },
                isFolded: folded.contains { switch $0 { case .readAll, .more: true; default: false } }
            )
        }
    }

    /// A work's card on the Sources shelf.
    func source(_ id: String) throws -> WriterSource? {
        struct Shelf: Decodable { let works: [WriterSource] }
        return try JSONDecoder().decode(Shelf.self, from: Self.opened("shelf") as Data).works.first { $0.id == id }
    }
}

/// What a work is, who made it and where to read it, from the Sources shelf (shelf.json).
struct WriterSource: Decodable, Sendable {
    struct Page: Decodable, Sendable {
        let url: String?
        let label: String?
    }
    let id: String, title: String, by: String, what: String, license: String, citation: String
    let when: String?, licenseNote: String?
    let read: Page?, find: Page?

    /// LICENSE_WORDS in web/src/data/shelf.ts.
    var licenseWords: String {
        switch license {
        case "public-domain": "Free to read and share (public domain)"
        case "cc-by-4.0": "Free to share with credit (CC BY 4.0)"
        case "cc-by-sa-4.0": "Free to share with credit, on the same terms (CC BY-SA 4.0)"
        default: license
        }
    }
}

/// One note as the site's file has it: the verses it is on, and its voices.
struct WriterNote: Sendable {
    let work: Int, from: Int, to: Int
    /// No name: a line saying that the Fathers' quotations are left out there.
    let voices: [(who: String?, runs: [WriterRun])]
    /// Why a passage of it is left out.
    let left: [String]

    /// About this many characters of a long note show before "Read all".
    static let fold = 600
    /// The Fathers shown on a passage before the rest are asked for.
    static let firstFathers = 4
    /// What stands in a note where a passage is left out.
    static let leftOut = "[passage left out]"

    init(_ x: [Any]) {
        work = x[0] as? Int ?? -1
        from = x[1] as? Int ?? 0
        to = x[2] as? Int ?? 0
        voices = (x[3] as? [[Any]] ?? []).compactMap { v in
            guard v.count == 2 else { return nil }
            let runs: [WriterRun] = if let s = v[1] as? String { [.words(s)] } else {
                (v[1] as? [Any] ?? []).compactMap { r in
                    if let s = r as? String { return .words(s) }
                    guard let r = r as? [Any], r.count == 3, let a = r[0] as? Int, let b = r[1] as? Int, let s = r[2] as? String else { return nil }
                    return .verses(a, b, s)
                }
            }
            return (v[0] as? String, runs)
        }
        left = x.count > 4 ? x[4] as? [String] ?? [] : []
    }

    /// The note as it shows, folded or whole.
    func lines(on v: Int, _ atlas: Atlas, _ i: WriterIndex, whole: Bool) -> [WriterLine] {
        let father = work == WriterWork.fathers, book = Int(atlas.verseBook[v])
        var out: [WriterLine] = []
        if from != v || to != v { out.append(.on("On \(Self.name(from, to, from: v, atlas))")) }
        var shown = voices.count, hidden = 0
        if father, !whole {
            // The first four Fathers, not counting the lines for quotations left out.
            var named = 0
            for (k, x) in voices.enumerated() where x.who != nil {
                named += 1
                if named > Self.firstFathers { if hidden == 0 { shown = k }; hidden += 1 }
            }
        }
        for x in voices.prefix(shown) {
            guard let who = x.who else {
                if case .words(let s)? = x.runs.first { out.append(.quiet(s)) }
                continue
            }
            var ps = Self.paragraphs(x.runs), cite = ""
            if father { (cite, ps) = Self.leadingCite(ps) }
            if !who.isEmpty { out.append(.who(who, note: father ? i.whoIs(who, book: book) : nil, cite: cite)) }
            let long = !whole && ps.reduce(0) { $0 + $1.reduce(0) { $0 + $1.length } } > Self.fold * 5 / 4
            if long { ps = Self.clip(ps, Self.fold) }
            for (k, p) in ps.enumerated() { out.append(.words(p, cut: long && k == ps.count - 1)) }
            if long { out.append(.readAll) }
        }
        if hidden > 0 { out.append(.more(hidden)) }
        return out + (father ? i.whys(left) : left.map { .quiet($0) })
    }

    /// A note's words as paragraphs.
    static func paragraphs(_ runs: [WriterRun]) -> [[WriterRun]] {
        var out: [[WriterRun]] = [[]]
        for r in runs {
            guard case .words(let s) = r else { out[out.count - 1].append(r); continue }
            for (k, part) in s.components(separatedBy: "\n\n").enumerated() {
                if k > 0 { out.append([]) }
                if !part.isEmpty { out[out.count - 1].append(.words(part)) }
            }
        }
        return out.filter { !$0.isEmpty }
    }

    /// The first `limit` characters or so, cut at a word.
    static func clip(_ ps: [[WriterRun]], _ limit: Int) -> [[WriterRun]] {
        var out: [[WriterRun]] = [], left = limit
        for p in ps {
            var q: [WriterRun] = []
            for r in p {
                if left <= 0 { break }
                guard case .words(let s) = r, r.length > left else { q.append(r); left -= r.length; continue }
                let u = Array(s.utf16.prefix(left + 1))
                let space = u.lastIndex(of: 32) ?? -1
                var end = space > left / 2 ? space : left
                // No space, comma or colon before the dots.
                while end > 0, [32, 10, 160, 44, 59, 58].contains(u[end - 1]) { end -= 1 }
                q.append(.words(String(decoding: u[..<end], as: UTF16.self)))
                left = 0
            }
            if !q.isEmpty { out.append(q) }
            if left <= 0 { break }
        }
        return out
    }

    /// A Father's quotation opens with where it comes from, in brackets.
    static func leadingCite(_ ps: [[WriterRun]]) -> (String, [[WriterRun]]) {
        guard case .words(let s)? = ps.first?.first, s.hasPrefix("("), let end = s.firstIndex(of: ")") else { return ("", ps) }
        let inside = s[s.index(after: s.startIndex)..<end], after = s[s.index(after: end)...]
        guard (1...80).contains(inside.utf16.count), !inside.contains("("), after.first?.isWhitespace == true else { return ("", ps) }
        let rest = after.drop(while: \.isWhitespace)
        return ("(\(inside))", [(rest.isEmpty ? [] : [.words(String(rest))]) + ps[0].dropFirst()] + ps.dropFirst())
    }

    /// A passage's name as seen from a verse: "verses 6–8" in the same chapter, or its full name.
    static func name(_ from: Int, _ to: Int, from v: Int, _ atlas: Atlas) -> String {
        if from == v, to == v { return "this verse" }
        let p = atlas.place(of: v)
        guard atlas.place(of: from) == p, atlas.place(of: to).chapter == p.chapter else { return atlas.label(from, span: to - from + 1) }
        return from == to ? "verse \(atlas.number(of: from))" : "verses \(atlas.number(of: from))–\(atlas.number(of: to))"
    }
}
