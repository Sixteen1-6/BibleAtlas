// What a reader keeps for themselves: the verses they are learning by heart, their
// own notes, and the verses they highlighted, as the site keeps them
// (web/src/data/mine.ts): by a verse's name ("John.3.16"), never by its words.

import Foundation

struct MineKept: Equatable, Sendable {
    struct Learning: Codable, Equatable, Sendable {
        /// How many times in a row the reader has said it by heart when it came back; 0 while first learning it.
        var step: Int
        /// The day it comes back, by the reader's own clock: "2026-12-25".
        var due: String
    }

    struct Note: Codable, Equatable, Sendable {
        var text: String
        /// When it was last changed: "2026-12-22T21:04:05.000Z".
        var at: String
    }

    struct Highlight: Codable, Equatable, Sendable {
        /// "#rrggbb", as the reader picked it. The page shows it as a tint (`Tint`).
        var color: String
        var at: String
    }

    var learning: [String: Learning] = [:]
    var notes: [String: Note] = [:]
    var highlights: [String: Highlight] = [:]

    var isEmpty: Bool { learning.isEmpty && notes.isEmpty && highlights.isEmpty }
}

/// The file, and the last line of a saved copy: the site's own three lists under the
/// names it has for them, and the version of the form they are in.
extension MineKept {
    static let version = 1
    private enum Name {
        static let version = "version", learning = "atlas.learning", notes = "atlas.notes", highlights = "atlas.highlights"
        static let all: Set = [version, learning, notes, highlights]
    }

    private struct File: Encodable {
        let version: Int, learning: [String: Learning], notes: [String: Note], highlights: [String: Highlight]
        enum CodingKeys: String, CodingKey {
            case version
            case learning = "atlas.learning", notes = "atlas.notes", highlights = "atlas.highlights"
        }
    }

    var data: Data {
        get throws {
            let e = JSONEncoder()
            e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return try e.encode(File(version: Self.version, learning: learning, notes: notes, highlights: highlights))
        }
    }

    /// What can be read of such a file, entry by entry as the site does it, and whether that
    /// was all of it. Nil when it is no such file. A list may also be the text of one, as
    /// a browser keeps it.
    static func read(_ data: Data) -> (kept: MineKept, whole: Bool)? {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any], !Name.all.isDisjoint(with: top.keys) else { return nil }
        var whole = Name.all.isSuperset(of: top.keys) && (top[Name.version] == nil || top[Name.version] as? Int == version)
        func list<T>(_ name: String, _ entry: ([String: Any]) -> T?) -> [String: T] {
            guard var all = top[name] else { return [:] }
            if let text = all as? String { all = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) ?? text }
            guard let all = all as? [String: Any] else {
                whole = false
                return [:]
            }
            let good = all.compactMapValues { ($0 as? [String: Any]).flatMap(entry) }
            if good.count != all.count { whole = false }
            return good
        }
        var kept = MineKept()
        kept.learning = list(Name.learning) { x in
            guard let step = x["step"] as? Int, step >= 0, let due = x["due"] as? String, due.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil else { return nil }
            return Learning(step: step, due: due)
        }
        kept.notes = list(Name.notes) { x in
            guard let text = x["text"] as? String, let at = x["at"] as? String else { return nil }
            return Note(text: text, at: at)
        }
        kept.highlights = list(Name.highlights) { x in
            guard let color = x["color"] as? String, color.wholeMatch(of: /#[0-9a-fA-F]{6}/) != nil, let at = x["at"] as? String else { return nil }
            return Highlight(color: color, at: at)
        }
        return (kept, whole)
    }
}

/// The file on this iPhone. It is only ever replaced whole, and one that could not be
/// read, or not all of it, is copied aside before anything is written in its place.
struct MineFile: Sendable {
    let url: URL
    /// How the phone takes it: the tests stand a full one in its place.
    var put: @Sendable (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }

    static let home = MineFile(url: URL.applicationSupportDirectory.appendingPathComponent("Mine/mine.json"))

    enum Found: Equatable, Sendable {
        /// What it holds, and whether every part of it could be read.
        case kept(MineKept, whole: Bool)
        /// There is a file, and the phone would not give it.
        case shut
    }

    func read() -> Found {
        do {
            let data = try Data(contentsOf: url)
            guard let (kept, whole) = MineKept.read(data) else { return .kept(MineKept(), whole: false) }
            return .kept(kept, whole: whole)
        } catch CocoaError.fileReadNoSuchFile {
            return .kept(MineKept(), whole: true)
        } catch {
            return .shut
        }
    }

    /// Returns where the file that was there has been put aside, if it had to be.
    func write(_ kept: MineKept, aside: Bool) throws -> URL? {
        let files = FileManager.default, folder = url.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        var copied: URL?
        if aside, files.fileExists(atPath: url.path) {
            let copy = folder.appendingPathComponent("\(Self.aside)\(UUID().uuidString.prefix(8)).json")
            try files.copyItem(at: url, to: copy)
            copied = copy
        }
        do {
            try put(kept.data, url)
        } catch {
            // It will be tried again at the next change: a full phone is not filled with copies.
            if let copied { try? files.removeItem(at: copied) }
            throw error
        }
        return copied
    }

    private static let aside = "mine-set-aside-"

    /// The file last put aside, in this visit or an earlier one, so that it can still be saved.
    var lastAside: URL? {
        let all = (try? FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return all.filter { $0.lastPathComponent.hasPrefix(Self.aside) }.max { date($0) < date($1) }
    }
}
