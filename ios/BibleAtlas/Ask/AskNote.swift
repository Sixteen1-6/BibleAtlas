// A verse's own line of Ask the Bible, as on the site (web/src/ui/extras/ask.extra.tsx).

import SwiftUI

struct AskNote: VerseNote {
    let id = "ask", title = "Ask the Bible", depth = Depth.study, group = NoteGroup.bible

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= .study else { return nil }
        let questions = await AskBook.questions(on: v)
        guard let first = questions.first, let titles = await AskBook.titles() else { return nil }
        return Self.line(titles.questions[first].title, of: questions.count)
    }

    static func line(_ first: String, of count: Int) -> String { "People ask: \(first)\(count > 1 ? " and \(count - 1) more" : "")" }

    static let lead = "People ask about this verse:"

    func page(_ v: Int) -> AnyView { AnyView(AskNotePage(verse: v)) }
}
