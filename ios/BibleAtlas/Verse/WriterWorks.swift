// The works behind "Christian writers", and the words said about them, as
// web/src/ui/extras/voices/model.ts and Panel.tsx have them. WritersTests holds
// every line here to the site's.

import Foundation

struct WriterWork: Sendable {
    /// How a line names the work, in full and when the full names are too long.
    let short: String, brief: String
    /// The heading over its notes, and under it the book and when it was written.
    let name: String, book: String
    /// Its card on the Sources shelf.
    let shelf: String

    /// As the build numbers them.
    static let all: [WriterWork] = [
        WriterWork(short: "the Church Fathers", brief: "the Church Fathers", name: "The Church Fathers",
                   book: "As Thomas Aquinas gathered them in the Catena Aurea (the Golden Chain), 1260s; translated 1841–45", shelf: "catena-aurea"),
        WriterWork(short: "Matthew Henry", brief: "Henry", name: "Matthew Henry’s Concise Commentary",
                   book: "Concise Commentary on the Whole Bible, from his commentary of 1706–21", shelf: "henry-concise"),
        WriterWork(short: "John Wesley", brief: "Wesley", name: "John Wesley",
                   book: "Explanatory Notes on the Old and New Testaments, 1755–66", shelf: "wesley-notes"),
        WriterWork(short: "John Calvin", brief: "Calvin", name: "John Calvin",
                   book: "Commentaries on the New Testament, written 1540–64 (the dates the copy gives his commentaries); in the Calvin Translation Society’s English, from 1844", shelf: "calvin-commentaries"),
        WriterWork(short: "Matthew Henry", brief: "Henry", name: "Matthew Henry, his full commentary",
                   book: "An Exposition of the Old and New Testament, published from 1708, the whole of what he wrote, section by section; he wrote as far as Acts before his death in 1714", shelf: "henry-complete"),
        WriterWork(short: "a minister who finished Matthew Henry’s commentary", brief: "Henry’s finishers", name: "The ministers who finished Matthew Henry’s commentary",
                   book: "Henry died in 1714, having written as far as Acts. Other ministers wrote Romans to Revelation for his Exposition", shelf: "henry-complete"),
        WriterWork(short: "Jamieson, Fausset and Brown", brief: "JFB", name: "Jamieson, Fausset and Brown",
                   book: "A Commentary, Critical and Explanatory, on the Whole Bible, 1871 (the date the copy gives)", shelf: "jfb"),
        WriterWork(short: "Keil and Delitzsch", brief: "Keil and Delitzsch", name: "Keil and Delitzsch",
                   book: "Biblical Commentary on the Old Testament, written in German 1861–75 and put into English 1864–78", shelf: "keil-delitzsch"),
        WriterWork(short: "Albert Barnes", brief: "Barnes", name: "Albert Barnes",
                   book: "Notes, Explanatory and Practical, on the New Testament, 1832 to 1852 (the dates of its volumes), in a printing after 1858 that this copy does not name", shelf: "barnes-nt"),
        WriterWork(short: "Martin Luther", brief: "Luther", name: "Martin Luther",
                   book: "Commentary on the Epistle to the Galatians, from his lectures of 1531, printed in 1535; abridged and put into modern English by Theodore Graebner, 1939", shelf: "luther-galatians"),
        WriterWork(short: "Martin Luther", brief: "Luther", name: "Martin Luther",
                   book: "Lectures on Genesis, given 1535 to 1545; chapters 1 to 4 in Henry Cole’s translation as revised by John Nicholas Lenker, 1904, and chapters 4 to 9 in Lenker’s translation, 1910", shelf: "luther-genesis"),
    ]

    static let fathers = 0, calvin = 3, full = 4, finished = 5, jfb = 6, kd = 7, barnes = 8, galatians = 9, genesis = 10
    /// By when they were written.
    static let oldestFirst = [fathers, galatians, genesis, calvin, full, finished, 1, 2, barnes, kd, jfb]

    /// Who wrote a verse's notes, where that is not the work's own name, changes what is said under it.
    static func bookLine(_ w: Int, writer: String?) -> String {
        guard writer != nil else { return all[w].book }
        return switch w {
        case finished: "Writing for Matthew Henry’s Exposition of the Old and New Testament, which Henry wrote as far as Acts before his death in 1714"
        case jfb: "Writing in Jamieson, Fausset and Brown’s \(all[w].book)"
        case kd: "Writing in Keil and Delitzsch’s \(all[w].book)"
        default: all[w].book
        }
    }

    static func lead(_ place: String) -> String {
        "What Christian writers of the past wrote about \(place), in their own words. They are not Scripture, and they do not always agree."
    }

    /// How these are chosen.
    static let chosen: [(of: String, how: String)] = [
        ("The Church Fathers", "On the Gospels only: the early and medieval teachers Aquinas quoted on each passage, under their names. In this copy his few short words joining one quotation to the next are part of the quotation before them. Quotations from Origen, Didymus the Blind, Clement of Alexandria and the unfinished work on Matthew are left out, and a line says where each stood and why."),
        ("Martin Luther", "On Galatians and on Genesis 1 to 9: each note shows with the verses his heading names, and opens with that heading and the words of Scripture it prints, as the translator gives them. Several headings in a row on one verse show as one note. Galatians is Theodore Graebner’s abridged version, which his preface says was condensed to about half, with no mark where words are left out. On Genesis 1:1 to 4:7 each note is named by its part of the book; from 4:8 on, by its section and the translator’s paragraph numbers. The translators’ prefaces, and the outlines before each section of the second Genesis volume, are left out. A passage that says a word of Scripture is a mistake is left out, and marked where it was."),
        ("Matthew Henry’s full commentary", "Each of his sections shows with every verse it covers, under the title his commentary gives it. The King James verses it prints before each comment, and its prefaces and chapter outlines, are left out. He wrote as far as Acts; from Romans on, the notes are by the ministers who finished his work after he died, under their own names where a printed list names them. A passage that says a word of Scripture is a mistake is left out, and marked where it was."),
        ("Matthew Henry’s Concise Commentary", "A later shortening of his commentary, placed by its own headings, such as “Verses 1–9”. A chapter it treats as a whole shows with every verse in it."),
        ("John Calvin", "Each note shows with the verse he comments on. On Matthew, Mark and Luke he wrote one Harmony of the three, filed under Matthew: where this copy has no note of his on a passage of Mark or Luke, his notes on the same passage in Matthew show there. The verses the copy prints before his notes, in English and Latin, are left out. Not shown on 1 and 2 Timothy and Titus, which this copy keeps only in part; he wrote no commentary on 2 and 3 John or Revelation, and his Old Testament commentaries are not here yet. A passage that says a word of Scripture is a mistake is left out, and marked where it was."),
        ("John Wesley", "Each note shows with the verse it is on."),
        ("Keil and Delitzsch", "On the Old Testament: each note shows with the verses the copy links it to, under the one of the two scholars who wrote that book, C. F. Keil or Franz Delitzsch. Their introductions to the books are left out, and so is Delitzsch’s Ecclesiastes, because he holds that Solomon did not write it. A passage that denies what the text says of its writer, or says a word of Scripture is a mistake, is left out, and marked where it was. Footnotes follow their paragraph."),
        ("Albert Barnes", "On the New Testament: each note shows with the verse it is on, or with every verse where the copy joins several. His prefaces and introductions to the books are left out, and so are the copy’s lists of references keyed to the King James text; his outlines of the chapters stay. The copy does not say which printing of his Notes it follows; it seems to be one later than 1858. A passage that says a word of Scripture is a mistake is left out, and marked where it was."),
        ("Jamieson, Fausset and Brown", "Each note shows with the verse it is on, or with every verse where the copy joins several, under the one of the three ministers who wrote that book: Robert Jamieson, A. R. Fausset or David Brown. Its introductions to the Bible, its books and chapters are left out. A passage that says a word of Scripture is a mistake is left out, and marked where it was."),
        ("Verse numbers", "The notes are placed by the King James Version’s verse numbers, which match the Berean Standard Bible’s almost everywhere."),
    ]

    /// Where they come from.
    static let source = "Public domain: the Catena Aurea in the Oxford translation (1841–45), from the Catena project; Matthew Henry’s complete and Concise commentaries, John Wesley’s Notes and John Calvin’s Commentaries (in the Calvin Translation Society’s English; Henry’s and Calvin’s transcribed by the Christian Classics Ethereal Library), from the CrossWire SWORD modules via Let’s Church; Jamieson, Fausset and Brown’s Commentary (1871), in the Christian Classics Ethereal Library’s edition, from CrossWire’s SWORD module. Keil and Delitzsch’s Biblical Commentary on the Old Testament (English 1864–78, public domain): text by Wikisource contributors (CC BY-SA 3.0), from CrossWire’s SWORD module; the notes shown here are shared under CC BY-SA 4.0. Albert Barnes’s Notes on the New Testament (1832 to 1852), from CrossWire’s SWORD module, which names no printing. Martin Luther’s Commentary on Galatians, in Theodore Graebner’s abridged translation (1939), and his Lectures on Genesis 1 to 9, in John Nicholas Lenker’s translations (1904 and 1910), from Project Gutenberg’s ebooks 1549, 48193 and 27978."
}
