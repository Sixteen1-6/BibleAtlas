// Places on other websites to read more about a verse, as
// web/src/ui/extras/voices/links.ts. Links only: nothing from them is in the
// app or fetched by it.

import Foundation

struct WriterLink: Identifiable, Sendable {
    let label: String, url: String, site: String
    var id: String { url }

    private static let bibleHub = """
        genesis exodus leviticus numbers deuteronomy joshua judges ruth 1_samuel 2_samuel 1_kings 2_kings 1_chronicles 2_chronicles ezra nehemiah esther job
        psalms proverbs ecclesiastes songs isaiah jeremiah lamentations ezekiel daniel hosea joel amos obadiah jonah micah nahum habakkuk zephaniah haggai
        zechariah malachi matthew mark luke john acts romans 1_corinthians 2_corinthians galatians ephesians philippians colossians 1_thessalonians
        2_thessalonians 1_timothy 2_timothy titus philemon hebrews james 1_peter 2_peter 1_john 2_john 3_john jude revelation
        """.split(whereSeparator: \.isWhitespace)
    private static let bibleOrg = """
        Gen Exo Lev Num Deu Jos Jdg Rut 1Sa 2Sa 1Ki 2Ki 1Ch 2Ch Ezr Neh Est Job Psa Pro Ecc Sos Isa Jer Lam Eze Dan Hos Joe Amo Oba Jon Mic Nah Hab Zep Hag
        Zec Mal Mat Mar Luk Joh Act Rom 1Co 2Co Gal Eph Phi Col 1Th 2Th 1Ti 2Ti Tit Phm Heb Jam 1Pe 2Pe 1Jo 2Jo 3Jo Jud Rev
        """.split(whereSeparator: \.isWhitespace)
    private static let names = """
        Genesis Exodus Leviticus Numbers Deuteronomy Joshua Judges Ruth 1-Samuel 2-Samuel 1-Kings 2-Kings 1-Chronicles 2-Chronicles Ezra Nehemiah Esther Job
        Psalms Proverbs Ecclesiastes Song-Solomon Isaiah Jeremiah Lamentations Ezekiel Daniel Hosea Joel Amos Obadiah Jonah Micah Nahum Habakkuk Zephaniah
        Haggai Zechariah Malachi Matthew Mark Luke John Acts Romans 1-Corinthians 2-Corinthians Galatians Ephesians Philippians Colossians 1-Thessalonians
        2-Thessalonians 1-Timothy 2-Timothy Titus Philemon Hebrews James 1-Peter 2-Peter 1-John 2-John 3-John Jude Revelation
        """.split(whereSeparator: \.isWhitespace)

    /// Where BibleRef has notes on single verses in the Old Testament, by book:
    /// from (chapter, verse) to (chapter, verse). None listed means the whole book.
    private static let bibleRef: [Int: [((Int, Int), (Int, Int))]] = [
        0: [], 1: [((1, 1), (20, 17))], 6: [], 7: [], 8: [], 9: [((7, 12), (7, 12))],
        18: [((1, 1), (66, 999)), ((100, 1), (100, 999)), ((139, 1), (139, 999))],
        19: [], 22: [((1, 1), (28, 1))], 26: [], 30: [], 38: [],
    ]

    static func on(_ v: Int, in atlas: Atlas) -> [WriterLink] {
        let p = atlas.place(of: v), n = atlas.number(of: v), b = p.book, c = p.chapter
        var out: [WriterLink] = []
        let ranges = b >= 39 ? [] : bibleRef[b]
        if let ranges, ranges.isEmpty || ranges.contains(where: { $0.0 <= (c, n) && (c, n) <= $0.1 }) {
            out.append(WriterLink(label: "What this verse means", url: "https://www.bibleref.com/\(names[b])/\(c)/\(b == 18 ? "Psalm" : names[b])-\(c)-\(n).html", site: "BibleRef"))
        }
        out.append(WriterLink(label: "Questions about \(atlas.books[b].name)", url: "https://www.gotquestions.org/questions-about-\(names[b]).html", site: "GotQuestions"))
        if b < 39 {
            out.append(WriterLink(label: "Keil and Delitzsch on this chapter", url: "https://biblehub.com/commentaries/kad/\(bibleHub[b])/\(c).htm", site: "Bible Hub"))
        }
        out.append(WriterLink(label: "Jamieson, Fausset and Brown on this chapter", url: "https://biblehub.com/commentaries/jfb/\(bibleHub[b])/\(c).htm", site: "Bible Hub"))
        out.append(WriterLink(label: "Translators’ notes on this verse", url: "https://classic.net.bible.org/verse.php?book=\(bibleOrg[b])&chapter=\(c)&verse=\(n)", site: "NET Bible (Bible.org)"))
        return out
    }

    static let about = "Other websites, by writers who hold the Bible to be God’s true word. Nothing from them is copied here."
}
