// Answers what is typed, away from the main thread, ready to be shown.

import Foundation

/// Everything the search screen shows for one query.
struct SearchAnswer: Sendable {
    struct Row: Identifiable, Sendable {
        let verse: Int
        let label: String
        /// The verse, and the next when the words were spread over both, with matched
        /// words marked. Empty for a verse the BSB leaves out (Matthew 17:21).
        let pieces: [EnglishSearch.Piece]
        /// "Matched King James wording", when that is what matched, and why a verse has no words.
        let note: String?
        var id: Int { verse }
    }

    /// A typed reference, and the words it opens with.
    struct Destination: Sendable, Equatable {
        let reference: Reference
        let label: String
        let opening: String
    }

    let query: String
    var destination: Destination?
    /// A quiet line over the results: how a typo was read, or that these are only close.
    var note: String?
    var rows: [Row] = []
    /// What to say when nothing was found.
    var nothing: String?
    /// The typed words that are in no Bible here: slips of the thumb, or words of today.
    var strange: [String] = []
    /// The verses for someone in danger.
    var isHelp = false
}

actor SearchEngine {
    private var search: EnglishSearch?
    private let atlas: Atlas
    private var preparing: Task<Void, Never>?

    init(atlas: Atlas) { self.atlas = atlas }

    @MainActor private static var kept: SearchEngine?
    /// One for the whole app, so the KJV and ASV are read once.
    @MainActor static func shared(_ atlas: Atlas) -> SearchEngine {
        if let k = kept, k.atlas === atlas { return k }
        let e = SearchEngine(atlas: atlas)
        kept = e
        return e
    }

    private func ready() -> EnglishSearch {
        if let search { return search }
        let s = EnglishSearch(atlas: atlas)
        search = s
        return s
    }

    /// Read the KJV and ASV in the background. Answers before then come from the BSB alone.
    func prepare() async {
        if preparing == nil {
            let atlas = atlas, base = ready().base
            preparing = Task {
                let extra = await Task.detached(priority: .utility) { ExtraIndex(atlas: atlas, lexicon: base) }.value
                search?.extra = extra
            }
        }
        await preparing?.value
    }

    /// The words of all three translations, once they are read.
    func words() async -> EnglishSearch {
        await prepare()
        return ready()
    }

    /// Two of the longest verses fit well inside this. A whole book pasted by
    /// mistake would take hundreds of megabytes, and nothing would match it.
    static let longestQuery = 1000

    /// 16 verses are in the KJV and only in a footnote of the BSB.
    static let leftOut = "The Berean Standard Bible leaves this verse out."

    /// nil when a newer query took its place.
    func answer(_ typed: String) -> SearchAnswer? {
        guard !Task.isCancelled else { return nil }
        let typed = String(typed.prefix(Self.longestQuery))
        let query = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = SearchAnswer(query: query)
        guard !query.isEmpty else { return out }

        let hasDigit = query.utf8.contains { $0 >= 48 && $0 <= 57 }
        if hasDigit || query.utf16.count >= 3, let r = Reference(query, in: atlas) {
            out.destination = .init(reference: r, label: r.label(in: atlas), opening: atlas.bsb[r.first].isEmpty ? Self.leftOut : atlas.bsb[r.first])
            // "Mathew 5:3" is a reference, not words to look for.
            if hasDigit { return out }
        }
        if Self.isAboutEndingLife(query) { return help(query) }
        if Self.isOriginalLetters(query) {
            out.nothing = "Search reads the English text. Try an English word, or a place like John 3:16."
            return out
        }

        guard let found = ready().search(typed) else { return nil }
        out.rows = found.verses.enumerated().map { i, v in
            let span = found.spans[i]
            let text = (v..<v + span).map { atlas.bsb[$0] }.filter { !$0.isEmpty }.joined(separator: " ")
            var note = found.via[i].map { "Matched \(Self.name(of: $0)) wording" }
            if text.isEmpty { note = [note, Self.leftOut].compactMap { $0 }.joined(separator: ". ") }
            return .init(verse: v, label: atlas.label(v, span: span), pieces: EnglishSearch.markWords(text, found.words), note: note)
        }
        out.strange = found.guesses.map(\.typed) + found.unknown
        // "jn 3:99" is a place that is not there, not a word no verse uses.
        let limit = hasDigit ? Reference.limit(query, in: atlas) : nil
        if out.rows.isEmpty {
            if out.destination == nil { out.nothing = limit ?? "No verse found for “\(query)”. Try fewer words, or a place like John 3:16." }
        } else {
            var notes = found.guesses.map { "Showing \(Self.list($0.read)) for “\($0.typed)”." }
            if !found.unknown.isEmpty { notes.append("No verse uses \(Self.list(found.unknown.map { "“\($0)”" })).") }
            if found.total == 0, notes.isEmpty { notes.append("No verse has all these words. These are the closest.") }
            if let limit { notes = [limit] }
            out.note = notes.isEmpty ? nil : notes.joined(separator: " ")
        }
        return out
    }

    private static func name(of translation: String) -> String {
        switch translation {
        case "KJV": "King James"
        case "ASV": "American Standard"
        default: translation
        }
    }

    /// "a", "a or b", "a, b or c"
    private static func list(_ words: [String]) -> String {
        guard words.count > 1 else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " or " + words[words.count - 1]
    }

    /// The site has no English matches for a word in Hebrew or Greek letters either.
    private static func isOriginalLetters(_ q: String) -> Bool {
        q.range(of: "[\\p{Script=Hebrew}\\p{Script=Greek}]", options: .regularExpression) != nil && q.range(of: "\\p{Script=Latin}", options: .regularExpression) == nil
    }

    // MARK: Someone in danger

    /// Words about ending one's own life. As on the site (web/src/ui/ask/ask.ts),
    /// the answer is verses of hope, not every verse that says "kill" or "die".
    private static let endingLife = try! NSRegularExpression(
        pattern: #"\b(suicid\w*|kill(ing|ed|s)? (my|our|him|her|them|your)sel(f|ves)|end(ing)? (it all|my (own )?life)|(take|took|taken|taking) (my|his|her|their|your) (own )?life|(wants?|wanted|wanna) (to )?die|wish i (was|were|had) (dead|never been born)|(don'?t|do not) want to (live|be alive|be here|wake up|exist)|better off (dead|without me)|(no one|nobody) would (miss|care about|notice) me|no reason to live|not worth living|(can'?t|cannot) go on|self[- ]?harm(ing)?|(hurt(ing|s)?|cut(ting|s)?) (my|her|him|them|your)sel(f|ves)|overdos\w*)\b"#,
        options: .caseInsensitive)

    static func isAboutEndingLife(_ query: String) -> Bool {
        let q = query.replacingOccurrences(of: "[’‘]", with: "'", options: .regularExpression)
        return endingLife.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)) != nil
    }

    func help(_ query: String) -> SearchAnswer { SearchAnswer(query: query, note: "Help, and hope", rows: hope(), isHelp: true) }

    /// The site's passages (web/src/ui/ask/AskSheet.tsx, HOPE).
    private func hope() -> [SearchAnswer.Row] {
        let passages: [(String, Int, ClosedRange<Int>)] = [("Ps", 34, 18...18), ("1Kgs", 19, 3...5), ("Ps", 42, 11...11), ("2Cor", 1, 8...10), ("Ps", 40, 1...2), ("Lam", 3, 21...23), ("Matt", 11, 28...29)]
        return passages.compactMap { osis, chapter, verses in
            guard let b = atlas.books.firstIndex(where: { $0.osis == osis }) else { return nil }
            let v = atlas.verse(Place(book: b, chapter: chapter), verses.lowerBound)
            let text = (v..<v + verses.count).map { atlas.bsb[$0] }.joined(separator: " ")
            return .init(verse: v, label: atlas.label(v, span: verses.count), pieces: [.init(text: text, mark: false)], note: nil)
        }
    }
}
