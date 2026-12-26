// Which book and chapter a file is, from its name, then its folder, then the
// zip it came in. A port of placer, namesOf and pictureOf in
// web/src/data/own-audio.ts, tested against it: the same files must land in
// the same place on the site and here.

import Foundation

struct FileNames: @unchecked Sendable {
    // Every pattern below runs on plain(), which leaves only a to z, digits
    // and spaces. NSRegularExpression is safe to share between threads.

    static let audio: Set<String> = ["mp3", "m4a", "m4b", "mp4", "aac", "wav", "flac", "ogg", "oga", "opus"]
    static let pictures: Set<String> = ["jpg", "jpeg", "png", "webp"]
    static let words: Set<String> = ["vtt", "srt"]

    /// Other names people give a book, by its short code.
    private static let also: [String: [String]] = [
        "Ps": ["psalm"],
        "Song": ["song of songs", "canticles"],
        "Acts": ["acts of the apostles"],
        "Rev": ["revelations"],
        "Phlm": ["philem"],
    ]

    enum Picture: Equatable { case book(Int), all }

    /// Every name of every book, longest first, so "1 John" is met before "John".
    private let names: [(name: NSRegularExpression, book: Int)]
    private let chapters: [Int]

    init(books: [Book]) {
        chapters = books.map(\.chapters.count)
        var all: [(text: String, book: Int)] = []
        for (i, b) in books.enumerated() {
            for n in [b.name, b.osis] + (Self.also[b.osis] ?? []) {
                let numbered = n.first?.isNumber == true && n.dropFirst().first != " "
                all.append((Self.plain(numbered ? "\(n.prefix(1)) \(n.dropFirst())" : n), i))
            }
        }
        let sorted = all.enumerated().sorted { ($1.element.text.utf8.count, $0.offset) < ($0.element.text.utf8.count, $1.offset) }
        names = sorted.map { _, e in
            var text = e.text
            if text.first!.isNumber { text = "\(text.prefix(1)) ?\(text.dropFirst(2))" }
            return (Self.pattern("(?:^|[^a-z0-9])\(text)(?![a-z])"), e.book)
        }
    }

    // MARK: Reading a name

    static func base(_ path: String) -> String { path.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? "" }

    /// "mp3" for "John 3.MP3", or "".
    static func ending(_ path: String) -> String {
        let b = base(path)
        guard let r = match(anEnding, b) else { return "" }
        return (b as NSString).substring(from: r.range.location + 1).lowercased()
    }

    static func stem(_ path: String) -> String {
        let b = base(path)
        guard let r = match(anEnding, b) else { return b }
        return (b as NSString).substring(to: r.range.location)
    }

    static func plain(_ s: String) -> String {
        var t = replace(notPlain, in: s.lowercased(), with: " ")
        for (p, n) in ordinals {
            // Once each, as the site does.
            guard let m = match(p, t) else { continue }
            let before = (t as NSString).substring(with: m.range(at: 1))
            t = (t as NSString).replacingCharacters(in: m.range, with: "\(before)\(n) ")
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    private func find(_ s: String) -> (book: Int, rest: String)? {
        let text = Self.plain(s)
        for (name, book) in names {
            if let m = Self.match(name, text) { return (book, (text as NSString).substring(from: m.range.upperBound)) }
        }
        return nil
    }

    func place(of path: String, zip: String = "") -> Place? {
        let stem = Self.stem(path)
        var hit = find(stem)
        if hit == nil {
            // "03.mp3" or "Chapter 3.mp3": the folder or the zip says which book.
            let text = Self.plain(stem)
            guard let only = Self.match(Self.onlyChapter, text) else { return nil }
            let number = (text as NSString).substring(with: only.range(at: 1))
            var around = path.split(separator: "/", omittingEmptySubsequences: false).dropLast().reversed().map(String.init)
            if !zip.isEmpty { around.append(zip.lowercased().hasSuffix(".zip") ? String(zip.dropLast(4)) : zip) }
            guard let f = around.lazy.compactMap({ self.find($0) }).first else { return nil }
            hit = (f.book, number)
        }
        guard let hit else { return nil }
        let count = chapters[hit.book]
        let chapter = Self.match(Self.aNumber, hit.rest).flatMap { Int((hit.rest as NSString).substring(with: $0.range)) } ?? (count == 1 ? 1 : 0)
        return (1...count).contains(chapter) ? Place(book: hit.book, chapter: chapter) : nil
    }

    /// The book a picture is named for, or .all for a cover of whatever it came with.
    func picture(_ path: String) -> Picture? {
        let text = Self.plain(Self.stem(path))
        if Self.match(Self.anyCover, text) != nil { return .all }
        return names.first { Self.match($0.name, text) != nil }.map { .book($0.book) }
    }

    // MARK: Patterns

    private static func pattern(_ p: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: options) }
    private static func match(_ p: NSRegularExpression, _ s: String) -> NSTextCheckingResult? { p.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) }
    private static func replace(_ p: NSRegularExpression, in s: String, with t: String) -> String {
        p.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: t)
    }

    private static let anEnding = pattern(#"\.[a-zA-Z0-9]+\z"#)
    private static let notPlain = pattern("[^a-z0-9]+")
    private static let ordinals = [
        (pattern("(^| )(first|1st|i) (?=[a-z])"), 1),
        (pattern("(^| )(second|2nd|ii) (?=[a-z])"), 2),
        (pattern("(^| )(third|3rd|iii) (?=[a-z])"), 3),
    ]
    private static let onlyChapter = pattern(#"^(?:chapter |chap |ch |track )?([0-9]{1,3})\z"#)
    private static let aNumber = pattern("[0-9]{1,3}")
    private static let anyCover = pattern(#"^(cover|folder|front|album|artwork|art)( art)?\z"#)
}
