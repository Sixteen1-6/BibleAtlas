// A copy of what the reader keeps, to put away or take to another iPhone. It is the
// site's own "Save a copy": plain words anyone can read. The site's has no room for
// colors and days, so one line at the foot holds everything as it is kept, for this
// app to bring back. A copy saved on the site is read too, from its words.

import SwiftUI
import UniformTypeIdentifiers

enum MineCopy {
    static let fileName = "my-verses-and-notes.txt"
    private static let title = "My verses and notes, from Bible Atlas"
    private static let learning = "Verses I am memorizing", highlights = "Verses I highlighted", notes = "My notes"
    static let foot = "Bible Atlas on iPhone brings these back from the line below. Please leave it as it is."

    /// The kept names that are verses, in Bible order.
    static func inOrder(_ ids: some Sequence<String>, _ atlas: Atlas) -> [(id: String, verse: Int)] {
        ids.compactMap { id in atlas.verse(named: id).map { (id, $0) } }.sorted { $0.verse < $1.verse }
    }

    /// The same of what is being learned, which may be several verses as one.
    static func passages(_ ids: some Sequence<String>, _ atlas: Atlas) -> [(id: String, passage: Passage)] {
        ids.compactMap { id in atlas.passage(named: id).map { (id, $0) } }.sorted { ($0.passage.verse, $0.passage.span) < ($1.passage.verse, $1.passage.span) }
    }

    /// The site's words (saveCopy in web/src/ui/mine/View.tsx).
    static func words(_ kept: MineKept, _ atlas: Atlas) -> String {
        var lines = [title, ""]
        func list(_ head: String, _ all: [String]) { if !all.isEmpty { lines += [head] + all + [""] } }
        list(learning, passages(kept.learning.keys, atlas).map { atlas.label($0.passage) })
        list(highlights, inOrder(kept.highlights.keys, atlas).map { atlas.label($0.verse) })
        let own = inOrder(kept.notes.keys, atlas)
        if !own.isEmpty { lines += [notes, ""] }
        for (id, v) in own { lines += [atlas.label(v), kept.notes[id]!.text.trimmingCharacters(in: .whitespacesAndNewlines), ""] }
        return lines.joined(separator: "\r\n")
    }

    static func text(_ kept: MineKept, _ atlas: Atlas) -> String {
        let line = (try? kept.data).map { String(decoding: $0, as: UTF8.self) }
        return ([words(kept, atlas)] + (line.map { [foot, $0, ""] } ?? [])).joined(separator: "\r\n")
    }

    /// What a saved copy holds, from this app or from the site, or nil when it is something else.
    static func read(_ data: Data, _ atlas: Atlas, now: Date = .now) -> MineKept? {
        if let (kept, _) = MineKept.read(data) { return kept.isEmpty ? nil : kept }
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines = text.components(separatedBy: "\n")
        if lines.first?.hasPrefix("\u{FEFF}") == true { lines[0].removeFirst() }
        guard lines.first?.trimmingCharacters(in: .whitespaces) == title else { return nil }
        if let i = lines.lastIndex(of: foot) {
            if i + 1 < lines.count, let (kept, _) = MineKept.read(Data(lines[i + 1].utf8)), !kept.isEmpty { return kept }
            lines.removeSubrange(i...)
        }
        let kept = read(words: lines, atlas, now)
        return kept.isEmpty ? nil : kept
    }

    private static func read(words lines: [String], _ atlas: Atlas, _ now: Date) -> MineKept {
        var kept = MineKept(), part = "", note: (verse: Int, lines: [String])?
        let at = now.formatted(.iso8601), today = MineDays.name(now)
        func close() {
            guard let n = note else { return }
            let text = n.lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { kept.notes[atlas.osis(n.verse)] = .init(text: text, at: at) }
            note = nil
        }
        for (i, l) in lines.enumerated().dropFirst() {
            // A note may hold any words, so a line begins the next one only where a verse's
            // name stands alone after a gap, further on in the Bible.
            let verse = lines[i - 1].isEmpty ? atlas.verse(labeled: l) : nil
            if part == notes {
                if let verse, verse > note?.verse ?? -1 {
                    close()
                    note = (verse, [])
                } else {
                    note?.lines.append(l)
                }
            } else if [learning, highlights, notes].contains(l) {
                part = l
            } else if part == learning {
                // The site's copy leaves out the day and the color.
                if let p = atlas.passage(labeled: l) { kept.learning[atlas.osis(p)] = .init(step: 0, due: today) }
            } else if let v = atlas.verse(labeled: l) {
                if part == highlights { kept.highlights[atlas.osis(v)] = .init(color: MineColors.ready[0].color, at: "") }
            }
        }
        close()
        return kept
    }
}

extension Atlas {
    /// The verse a whole line names as the app writes it: "Psalm 23:1".
    func verse(labeled s: String) -> Int? {
        guard let m = s.wholeMatch(of: /(.+) ([0-9]{1,3}):([0-9]{1,3})/), let b = books.first(where: { $0.chapterName == m.1 }) else { return nil }
        return verse(named: "\(b.osis).\(m.2).\(m.3)")
    }
}

/// The copy as a file, for Save to Files, AirDrop or wherever the reader sends it.
struct MineCopyFile: Transferable {
    /// Written only once it is asked for, not each time the list is drawn.
    let kept: MineKept, atlas: Atlas
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { Data(MineCopy.text($0.kept, $0.atlas).utf8) }
            .suggestedFileName(MineCopy.fileName)
    }
}
