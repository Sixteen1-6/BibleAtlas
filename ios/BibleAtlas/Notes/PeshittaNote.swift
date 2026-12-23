// The Syriac translation: at Deep, a New Testament verse in Syriac beside the BSB,
// and plainly what it is and is not. As web/src/ui/extras/peshitta/model.ts and Panel.tsx.

import SwiftUI

struct PeshittaNote: VerseNote {
    let id = "peshitta", title = "Syriac translation"
    let depth = Depth.deep
    let group = NoteGroup.words

    nonisolated static let source = "Syriac text from the Digital Syriac Corpus (syriaccorpus.org): TEI XML edition by James E. Walters, CC BY 4.0. Base text: The New Testament in Syriac (British and Foreign Bible Society, 1905), public domain, transcribed by George A. Kiraz. Verse numbers matched to the BSB, and the romanization added, by this app."
    static let index = PieceData { _ in try JSONDecoder().decode(PeshittaIndex.self, from: DeepPacks.peshitta.file("peshitta.json")) }
    static let files = DeepFiles<PeshittaFile>(DeepPacks.peshitta)

    func line(_ v: Int, depth: Depth, in atlas: Atlas) async -> String? {
        guard depth >= .deep else { return nil }
        return await Self.index.get(atlas)?.line(v)
    }

    func page(_ v: Int) -> AnyView { AnyView(DeepPage(verse: v, title: title) { try await Self.plan(v, $0) }) }

    static func plan(_ v: Int, _ a: Atlas) async throws -> DeepPlan {
        guard let index = await index.get(a) else { throw AtlasError("The Syriac could not be read") }
        return try await plan(v, index.isLater(v), files.get("peshitta/ch/\(a.deepChapter(v)).json"), a)
    }
}

struct PeshittaIndex: Decodable, Sendable {
    /// Runs of verses: with Syriac, and of those the ones the early Peshitta did not have.
    let have: [[Int]], later: [[Int]]

    private static func within(_ v: Int, _ runs: [[Int]]) -> Bool { runs.contains { $0.count == 2 && $0[0] <= v && v <= $0[1] } }
    func isLater(_ v: Int) -> Bool { Self.within(v, later) }

    func line(_ v: Int) -> String? {
        if isLater(v) { return "Syriac (a later version): an Aramaic translation from the Greek" }
        return Self.within(v, have) ? "Syriac: an early Aramaic translation, made from the Greek" : nil
    }
}

struct PeshittaFile: Decodable, Sendable {
    /// The chapter's first verse; `syc` and `rom` run on from it.
    let first: Int
    let syc: [String], rom: [String]
    /// Where the source numbers a verse in another way: how, and its number there.
    let notes: [String: [String]]
    /// Verses the BSB gives in a footnote.
    let omitted: [Int]
    let status: String, date: [Int]
}

extension PeshittaNote {
    /// Books the early Peshitta did not have. The rest of the later text is John 7:53 to 8:11.
    private nonisolated static let laterBooks: Set = ["2Pet", "2John", "3John", "Jude", "Rev"]

    nonisolated static func plan(_ v: Int, _ later: Bool, _ f: PeshittaFile, _ a: Atlas) -> DeepPlan {
        let i = v - f.first, syc = f.syc.indices.contains(i) ? f.syc[i] : "", rom = f.rom.indices.contains(i) ? f.rom[i] : ""
        let what = laterBooks.contains(a.books[Int(a.verseBook[v])].osis) ? "This book" : "This passage"
        var out: [DeepBlock] = [.say(later
            ? "\(what) was not in the Peshitta, the early Syriac translation of about AD 350–450. The Syriac here comes from a later translation from the Greek, which printed Syriac Bibles use to fill the gap. Syriac is a dialect of Aramaic; this is not a record of Jesus’ own words."
            : "This is the verse in Syriac, a dialect of Aramaic, from the Peshitta: a translation made from the Greek around AD 350–450, centuries after Jesus. It shows how early Aramaic-speaking Christians read the verse; it is not a record of Jesus’ own words.", .lead)]
        if !syc.isEmpty {
            out.append(.syriac(name: later ? "Syriac, a later version" : "Syriac Peshitta", syc, latin: rom, unsure: "approximate"))
            if !rom.isEmpty { out.append(.aside("Read letter by letter from the vowel points: a rough guide to the letters, not to how Jesus spoke")) }
        }
        out.append(.passage(v, v, note: "Berean Standard Bible, translated from the Greek"))
        let note = f.notes["\(v)"]
        if let note, note.count == 2 { out.append(.say(placed(note[0], note[1]))) }
        if f.omitted.contains(v) { out.append(.say("The BSB leaves this verse out of its main text and gives it in a footnote; the Syriac has it.")) }

        var facts: [(name: String, runs: [DeepRun])] = [
            ("Language", [.words("Syriac, a dialect of Aramaic, written right to left")]),
            ("Translated", later
                ? [.words("From the Greek, in a later Syriac version, probably of the 500s or 600s "), .unsure("which version is debated")]
                : [.words("From the Greek, around AD \(f.date.first ?? 350)–\(f.date.last ?? 450)")]),
            ("Printed edition", [.words("The New Testament in Syriac, British and Foreign Bible Society, 1905")]),
            ("Verse divisions", [.words("The Syriac sometimes divides verses a few words differently from the BSB, so part of a verse can sit in the verse before or after.")]),
            ("Digital text", [.words("Transcribed by George A. Kiraz; TEI XML edition by James E. Walters (Digital Syriac Corpus)")]),
            ("Proofreading", f.status == "UncorrectedTranscription"
                ? [.words("This digital text has not yet been fully proofread against the printed edition "), .unsure("uncorrected transcription")]
                : [.words("The source gives its status as “\(f.status)”")]),
        ]
        if !rom.isEmpty { facts.append(("Romanization", [.words("Made by this app from the vowel points, letter by letter, and only approximate. (ī) and (ū) mark a letter that is written but not said.")])) }
        if let note, note.count == 2 { facts.append(("Verse number in the Syriac", [.words(note[1])])) }
        return DeepPlan(blocks: out + [.say("About this text", .title), .facts(facts)], source: source)
    }

    /// Why a verse sits where it does, when the source numbers it differently.
    private nonisolated static func placed(_ how: String, _ number: String) -> String {
        switch how {
        case "coded": "The digital edition codes this verse as \(number), at the top of the next chapter, by mistake. It is shown here, where its words belong."
        case "order": "The Syriac has this verse and the one next to it in the other order; there it is verse \(number). They are matched here by their words."
        case "split": "The Syriac splits this verse in two (\(number)). Both parts are shown."
        default: "The Syriac numbers this verse \(number). The verses are matched here by their words."
        }
    }
}
