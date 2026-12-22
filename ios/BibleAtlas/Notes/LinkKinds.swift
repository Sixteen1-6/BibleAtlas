// The links the map draws in colors of their own, as on the site
// (web/src/ui/mapKinds.ts): a prophecy and its fulfilment, where the New Testament
// quotes the Old (and, from Study on, echoes it), and where the same thing is told again.

import SwiftUI

enum LinkKind: Sendable, Hashable {
    case fulfil, quote, echo, parallel(Parallels.Kind)

    /// The site's name for it.
    var id: String {
        switch self {
        case .fulfil: "fulfil"
        case .quote: "quote"
        case .echo: "echo"
        case .parallel: "parallel"
        }
    }

    /// Drawn dashed, as on the site.
    var isDashed: Bool { self == .echo }

    /// On the map, which is a night sky in both appearances (KIND in web/src/ui/colors.ts).
    var onMap: Color {
        switch self {
        case .fulfil: MapColor.hex(0x8fe3a1)
        case .quote, .echo: MapColor.hex(0xff8fbf)
        case .parallel: MapColor.hex(0x7fd4ff)
        }
    }

    /// On paper: --fulfil, --quote and --parallel in web/src/styles.css, darker in the light.
    var onPage: Color {
        func paper(_ light: Int, _ dark: Color) -> Color {
            let day = UIColor(MapColor.hex(light)), night = UIColor(dark)
            return Color(UIColor { $0.userInterfaceStyle == .dark ? night : day })
        }
        return switch self {
        case .fulfil: paper(0x23905a, onMap)
        case .quote, .echo: paper(0xc93a78, onMap)
        case .parallel: paper(0x1f84bf, onMap)
        }
    }

    /// What the other passage is to the verse the reader is on, in plain words.
    func words(fromNew: Bool) -> String {
        switch self {
        case .fulfil: fromNew ? "The prophecy fulfilled here" : "Its fulfilment"
        case .quote: fromNew ? "Quoted here" : "Quotes this verse"
        case .echo: fromNew ? "Echoed here" : "Echoes this verse"
        case .parallel(let k):
            switch k {
            case .account: "Also told here"
            case .event: "The same event"
            case .song: "The same song"
            case .list: "The same list"
            case .law: "The same law"
            case .prophecy: "Much the same prophecy"
            case .letter: "Says much the same"
            }
        }
    }
}

enum LinkKinds {
    struct Found: Sendable {
        let passage: ClosedRange<Int>
        let kind: LinkKind
    }

    /// The kind of each colored link, by the other passage's first verse, where its arc lands.
    static func of(_ v: Int, depth: Depth, in atlas: Atlas) async -> [Int: LinkKind] {
        Dictionary(uniqueKeysWithValues: await passages(v, depth: depth, in: atlas).map { ($0.passage.lowerBound, $0.kind) })
    }

    /// The same, with each passage whole and in the site's order. Many are no cross-reference,
    /// so the map has to add them.
    static func passages(_ v: Int, depth: Depth, in atlas: Atlas) async -> [Found] {
        let how = NoteReading(depth: depth, isOpen: await Commentary.shared.isOpen)
        let notes = BibleNotes.shared
        return await found(v, how, try? notes.quotes(atlas), try? notes.prophecies(atlas), try? notes.parallels(atlas), atlas)
    }

    /// Fulfilments first, then quotations, echoes and parallels: a passage has the first kind that names it.
    static func found(_ v: Int, _ how: NoteReading, _ q: QuoteLinks?, _ f: Prophecies?, _ p: Parallels?, _ atlas: Atlas) -> [Found] {
        let new = atlas.isNewTestament(v)
        var seen: Set<Int> = [v], many: [String: Int] = [:], out: [Found] = []
        func add(_ r: ClosedRange<Int>, _ k: LinkKind) {
            // At most eight of each, so that a much-told passage stays readable.
            guard many[k.id, default: 0] < 8, seen.insert(r.lowerBound).inserted else { return }
            many[k.id, default: 0] += 1
            out.append(Found(passage: r, kind: k))
        }
        for x in f?.on(v, how) ?? [] { add(new ? x.old : x.new, .fulfil) }
        for l in q?.on(v, echoes: how.depth >= .study) ?? [] { add(l.other(fromNew: new), l.isEcho ? .echo : .quote) }
        for g in p?.on(v) ?? [] { for (i, r) in g.passages.enumerated() where i != g.home(v) { add(r, .parallel(g.kind)) } }
        return out
    }
}
