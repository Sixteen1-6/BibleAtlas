// A verse as a picture to share: its words in the BSB under its own links, lit
// over the glow of every link in the Bible, in the site's three sizes. The
// layout and the words are the site's (web/src/ui/share.ts); the arcs and the
// glow are the links map's own, turned so that Genesis is at the left and the
// arcs rise. Always the night sky, as on the site, whatever the phone is set to.

import SwiftUI
import UIKit

enum ShareShape: String, CaseIterable, Sendable {
    case story, square, wide

    var name: String { rawValue.capitalized }
    var about: String {
        switch self {
        case .story: "Tall, for phone stories"
        case .square: "For posts"
        case .wide: "For messages and links"
        }
    }

    /// In pixels.
    var size: CGSize {
        switch self {
        case .story: CGSize(width: 1080, height: 1920)
        case .square: CGSize(width: 1080, height: 1080)
        case .wide: CGSize(width: 1200, height: 630)
        }
    }

    /// The site's look of each size, in pixels of the picture.
    fileprivate var look: Look {
        switch self {
        case .story: Look(pad: 84, arcs: 700, gap: 110, brand: 26, place: 76, largest: 60, smallest: 34, small: 30, foot: 0.9)
        case .square: Look(pad: 72, arcs: 330, gap: 70, brand: 22, place: 56, largest: 44, smallest: 26, small: 24, foot: 0.9)
        case .wide: Look(pad: 56, arcs: 220, gap: 40, brand: 18, place: 40, largest: 32, smallest: 20, small: 19, foot: 0.6)
        }
    }

    fileprivate struct Look {
        let pad: CGFloat
        /// How tall the longest arc is, and the room between the map and the words.
        let arcs: CGFloat, gap: CGFloat
        let brand: CGFloat, place: CGFloat
        /// The verse's own size: the largest that fits, down to three quarters of the smallest.
        let largest: CGFloat, smallest: CGFloat
        let small: CGFloat
        /// The foot's distance from the edge, as a part of `pad`.
        let foot: CGFloat

        /// The height of the verse's place over it, and of the count of its links under it.
        var above: CGFloat { place * 1.55 }
        var below: CGFloat { small * 2 }
    }

    /// Where the letters of the foot stand, and what is left over it for the map and the words.
    fileprivate var foot: CGFloat { size.height - look.pad * look.foot }
    fileprivate var room: CGFloat { foot - look.brand * 2.5 - look.pad }
}

struct SharePicture: @unchecked Sendable {
    let image: UIImage
    /// The same as a PNG with a name of its own, for the share sheet.
    let file: URL

    /// The words as they are drawn, and where: for the tests.
    struct Words: Equatable {
        let verse: String
        let linked: String
        /// The size the verse is set in, and whether every word of it has room.
        let size: CGFloat
        let isWhole: Bool
    }

    static let site = "everyversemap.com"
    static let translation = "Berean Standard Bible"

    // MARK: The words

    /// In quotation marks, as on the site. A verse that has marks of its own keeps
    /// only those: a second pair beside them would not be the BSB's.
    static func quoted(_ v: Int, in atlas: Atlas) -> String {
        let text = atlas.bsb[v]
        return text.contains { $0 == "“" || $0 == "”" } ? text : "“\(text)”"
    }

    static func linked(_ links: [Link], in atlas: Atlas) -> String {
        guard !links.isEmpty else { return "Not yet linked to other passages" }
        let books = Set(links.map { atlas.verseBook[$0.verse] }).count
        return "Linked to \(links.count.formatted()) \(links.count == 1 ? "passage" : "passages")" + (books > 1 ? " in \(books) books" : "")
    }

    /// "John-3-16-story.png", as the site names it.
    static func fileName(_ v: Int, _ shape: ShareShape, in atlas: Atlas) -> String {
        atlas.label(v).split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-") + "-\(shape.rawValue).png"
    }

    private static func serif(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        return font.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? font
    }

    private static func set(_ text: String, _ size: CGFloat) -> NSAttributedString {
        let lines = NSMutableParagraphStyle()
        lines.minimumLineHeight = size * 1.42
        lines.maximumLineHeight = size * 1.42
        // No word alone on the last line where it can be helped.
        lines.lineBreakStrategy = .pushOut
        return NSAttributedString(string: text, attributes: [.font: serif(size), .foregroundColor: UIColor(MapColor.text), .paragraphStyle: lines])
    }

    private struct Fitted {
        let text: NSAttributedString
        let size: CGFloat, height: CGFloat
        let isWhole: Bool
    }

    /// The verse at the largest size that fits, so that a short one reads large and
    /// a long one is still whole.
    private static func fit(_ text: String, _ shape: ShareShape) -> Fitted {
        let l = shape.look, width = shape.size.width - 2 * l.pad, room = shape.room - l.arcs - l.gap - l.above - l.below
        var size = l.largest
        while true {
            let set = set(text, size)
            let height = ceil(set.boundingRect(with: CGSize(width: width, height: .infinity), options: .usesLineFragmentOrigin, context: nil).height)
            if height <= room || size - 2 < l.smallest * 0.75 { return Fitted(text: set, size: size, height: height, isWhole: height <= room) }
            size -= 2
        }
    }

    static func words(_ v: Int, _ shape: ShareShape, in atlas: Atlas) -> Words {
        let f = fit(quoted(v, in: atlas), shape)
        return Words(verse: f.text.string, linked: linked(atlas.links(of: v), in: atlas), size: f.size, isWhole: f.isWhole)
    }

    // MARK: Drawing

    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true)

    /// Draws it and keeps it as a file. For away from the main thread.
    static func make(_ v: Int, _ shape: ShareShape, glow: CGImage?, in atlas: Atlas) throws -> SharePicture {
        let image = draw(v, shape, glow: glow, in: atlas)
        guard let data = image.pngData() else { throw AtlasError("The picture could not be made") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(fileName(v, shape, in: atlas))
        try data.write(to: file, options: .atomic)
        return SharePicture(image: image, file: file)
    }

    static func draw(_ v: Int, _ shape: ShareShape, glow: CGImage?, in atlas: Atlas) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: shape.size, format: format).image { paint(v, shape, glow, atlas, $0.cgContext) }
    }

    private static func paint(_ v: Int, _ shape: ShareShape, _ glow: CGImage?, _ atlas: Atlas, _ g: CGContext) {
        let W = shape.size.width, l = shape.look, foot = shape.foot
        let links = atlas.links(of: v), verse = fit(quoted(v, in: atlas), shape)

        // Map and words together, centred between the top and the foot.
        let tall = l.arcs + l.gap + l.above + verse.height + l.below
        let base = (l.pad + l.arcs + max(0, (shape.room - tall) / 2)).rounded()

        // The links map on its side: its line lies at `base`, from `left` to the same at the right.
        let left = l.pad / 2, span = W - l.pad
        let line = LinksPlan.line
        let matthew = atlas.books.first { !$0.isOldTestament }?.start ?? 0
        let plan = LinksPlan(size: CGSize(width: line + 20 + l.arcs, height: span + 58), matthew: matthew, n: atlas.n)
        let turn = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: left - plan.top, ty: base + line)
        func x(_ u: Int) -> CGFloat { left + span * plan.down(u) }

        sky(v, shape, base, g)

        g.saveGState()
        g.concatenate(turn)
        if let glow {
            UIImage(cgImage: glow).draw(in: CGRect(x: line, y: plan.top, width: plan.reach, height: plan.length), blendMode: .screen, alpha: 0.4)
        }
        g.restoreGState()

        // The verse's own links, the strongest brightest and last.
        let strongest = log(1 + Double(links.first?.votes ?? 1))
        // Many laid over each other add up to white: each is dimmed a little.
        let crowd = min(1, (24 / Double(max(1, links.count))).squareRoot())
        let fine: CGFloat = shape == .wide ? 0.7 : 1
        g.setBlendMode(.plusLighter)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        let arcs = links.reversed().map { link in
            (path: plan.arc(v, link.verse).applying(turn).cgPath, color: UIColor(MapColor.arc(min(v, link.verse), in: atlas)), strength: log(1 + Double(link.votes)) / strongest)
        }
        func stroke(_ path: CGPath, _ color: UIColor, _ light: Double, _ width: CGFloat) {
            g.addPath(path)
            g.setStrokeColor(color.withAlphaComponent(light).cgColor)
            g.setLineWidth(width * fine)
            g.strokePath()
        }
        // Their light first, without a blur to work out for every arc.
        for a in arcs {
            for (more, part) in [(22.0, 0.05), (13.0, 0.07), (6.0, 0.1)] { stroke(a.path, a.color, part * crowd, 2.4 + 3 * a.strength + more) }
        }
        // Then each in its own color, laid over the others so that it keeps it.
        g.setBlendMode(.normal)
        let cream = UIColor(red: 1, green: 0.97, blue: 0.9, alpha: 1)
        for a in arcs {
            stroke(a.path, a.color, (0.5 + 0.4 * a.strength) * (0.6 + 0.4 * crowd), 2.4 + 3 * a.strength)
            stroke(a.path, cream, (0.15 + 0.4 * a.strength) * crowd, 0.8 + 0.8 * a.strength)
        }

        // The line: the books in order, in the colors their links have.
        let marks = stride(from: 0, through: 48, by: 1).map { $0 * (atlas.n - 1) / 48 }
        gradient(marks.map { (UIColor(MapColor.arc($0, in: atlas)).withAlphaComponent(0.6), plan.down($0)) }) { fill in
            g.saveGState()
            g.clip(to: CGRect(x: left, y: base, width: span, height: shape == .wide ? 2 : 3))
            g.drawLinearGradient(fill, start: CGPoint(x: left, y: 0), end: CGPoint(x: left + span, y: 0), options: [])
            g.restoreGState()
        }
        let quiet = UIColor(MapColor.quiet), lamp = UIColor(MapColor.lamp)
        let end = UIFont.systemFont(ofSize: (l.small * 0.8).rounded()), under = base + 12 + end.ascender
        write("Genesis", end, quiet, left, under)
        write("Revelation", end, quiet, left + span, under, isRight: true)

        // The verse's place, lit like a lamp.
        let here = CGPoint(x: x(v), y: base)
        gradient((0...10).map { (lamp.withAlphaComponent(0.55 * pow(1 - CGFloat($0) / 10, 3)), CGFloat($0) / 10) }) {
            g.drawRadialGradient($0, startCenter: here, startRadius: 0, endCenter: here, endRadius: l.arcs * 0.35, options: [])
        }
        func dot(_ p: CGPoint, _ r: CGFloat, _ color: UIColor) {
            g.setFillColor(color.cgColor)
            g.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        }
        for link in links { dot(CGPoint(x: x(link.verse), y: base + 1), (links.count > 40 ? 2.5 : 4) * fine, cream.withAlphaComponent(0.8)) }
        dot(here, 9 * fine, lamp)

        // The words.
        var y = base + l.gap
        write(atlas.label(v), serif(l.place, .semibold), lamp, l.pad, y + l.place)
        y += l.above
        verse.text.draw(with: CGRect(x: l.pad, y: y, width: W - 2 * l.pad, height: verse.height), options: .usesLineFragmentOrigin, context: nil)
        y += verse.height + l.below
        write(linked(links, in: atlas), .systemFont(ofSize: l.small), quiet, l.pad, y)

        // The foot: where it is from, and whose words these are.
        let name = write("Bible Atlas", .systemFont(ofSize: l.brand, weight: .semibold), lamp, l.pad, foot)
        write(site, .systemFont(ofSize: l.brand), quiet, l.pad + name + l.brand * 0.6, foot)
        write(translation, .systemFont(ofSize: l.brand), quiet, W - l.pad, foot, isRight: true)
    }

    /// The night, lighter towards the map's line, with its stars.
    private static func sky(_ v: Int, _ shape: ShareShape, _ base: CGFloat, _ g: CGContext) {
        let (W, H) = (shape.size.width, shape.size.height)
        gradient([(UIColor(MapColor.top), 0), (UIColor(MapColor.horizon), base / H), (UIColor(MapColor.hex(0x080b18)), min(1, (base + 160) / H)), (UIColor(MapColor.hex(0x05070f)), 1)]) {
            g.drawLinearGradient($0, start: .zero, end: CGPoint(x: 0, y: H), options: [])
        }
        let dusk = UIColor(MapColor.glow), middle = CGPoint(x: W / 2, y: base)
        gradient([(dusk.withAlphaComponent(0.55), 0), (dusk.withAlphaComponent(0), 1)]) {
            g.drawRadialGradient($0, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: W * 0.75, options: [])
        }
        // The same verse has the same stars each time.
        var seed = UInt64(v) + 1
        func next() -> CGFloat {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(seed >> 40) / CGFloat(1 << 24)
        }
        for _ in 0..<Int(W * base / 9000) {
            let x = next() * W, y = next() * base, light = 0.08 + next() * 0.4 * (1 - y / base), r = 0.8 + 1.2 * pow(next(), 6)
            g.setFillColor(UIColor(MapColor.text).withAlphaComponent(light).cgColor)
            g.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
    }

    private static func gradient(_ stops: [(UIColor, CGFloat)], _ draw: (CGGradient) -> Void) {
        var places = stops.map(\.1)
        if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.0.cgColor) as CFArray, locations: &places) { draw(g) }
    }

    /// One line, by where its letters stand. Gives how wide it is.
    @discardableResult
    private static func write(_ text: String, _ font: UIFont, _ color: UIColor, _ x: CGFloat, _ y: CGFloat, isRight: Bool = false) -> CGFloat {
        let line = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]), width = line.size().width
        line.draw(at: CGPoint(x: isRight ? x - width : x, y: y - font.ascender))
        return width
    }
}
