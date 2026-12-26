// The colors a verse can be highlighted in, and how one looks on the page.

import SwiftUI

enum MineColors {
    /// The colors on offer, before any the reader mixes: the site's own six.
    static let ready: [(name: String, color: String)] = [
        ("Yellow", "#ffd34d"),
        ("Orange", "#ff9f45"),
        ("Pink", "#ff7aa8"),
        ("Purple", "#a98bff"),
        ("Blue", "#5fb4ff"),
        ("Green", "#5fcf80"),
    ]
    /// How many of the reader's own colors stay on offer.
    static let own = 3

    static func name(_ color: String) -> String { ready.first { $0.color == color.lowercased() }?.name ?? "Your own color, \(UIColor(Color(picked: color)).accessibilityName)" }

    /// The colors the reader mixed, the latest first, so a second verse can match the first.
    static func mixed(_ highlights: [String: MineKept.Highlight]) -> [String] {
        var out: [String] = []
        for h in highlights.values.sorted(by: { $0.at > $1.at }) where !ready.contains(where: { $0.color == h.color }) && !out.contains(h.color) { out.append(h.color) }
        return Array(out.prefix(own))
    }
}

/// Any color at all may be picked, so it is laid on thinly: the words keep the page's own
/// ink and stay easy to read, by day and by night. A very dark one is lifted first, or the
/// words would sink into it by day, and it would not show at all by night
/// (`.mine-lit` in web/src/ui/mine/mine.css).
struct Tint: Equatable {
    let r: Double, g: Double, b: Double
    static let byDay = 0.42, byNight = 0.28
    private static let lightest = 0.72

    /// The color as it was picked.
    static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double) {
        let n = Int(hex.dropFirst(), radix: 16) ?? 0xffd34d
        return (Double(n >> 16 & 255) / 255, Double(n >> 8 & 255) / 255, Double(n & 255) / 255)
    }

    /// Lifted, where it is darker than the page can show (in OKLab, as the site does it).
    init(_ hex: String) {
        let c = Self.rgb(hex)
        func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        func curved(_ x: Double) -> Double { min(max(x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055, 0), 1) }
        let (r, g, b) = (linear(c.r), linear(c.g), linear(c.b))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let light = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        guard light < Self.lightest else {
            (self.r, self.g, self.b) = c
            return
        }
        let x = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let y = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let l3 = pow(Self.lightest + 0.3963377774 * x + 0.2158037573 * y, 3)
        let m3 = pow(Self.lightest - 0.1055613458 * x - 0.0638541728 * y, 3)
        let s3 = pow(Self.lightest - 0.0894841775 * x - 1.2914855480 * y, 3)
        self.r = curved(4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3)
        self.g = curved(-1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3)
        self.b = curved(-0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3)
    }

    /// One and the same for a verse that has not changed, so that it is not drawn again.
    @MainActor private static var laid: [String: Color] = [:]
    @MainActor static func color(_ hex: String) -> Color {
        if let c = laid[hex] { return c }
        // A finger moving over every color there is leaves no end of them.
        if laid.count > 100 { laid = [:] }
        let c = Tint(hex).color
        laid[hex] = c
        return c
    }

    var color: Color {
        Color(UIColor { [self] in UIColor(red: r, green: g, blue: b, alpha: $0.userInterfaceStyle == .dark ? Self.byNight : Self.byDay) })
    }
}

extension Color {
    /// A color as the reader picked it.
    init(picked hex: String) {
        let c = Tint.rgb(hex)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b)
    }

    /// "#rrggbb", the form it is kept in.
    var picked: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        // A color from beyond the plain screen's own is brought to its nearest.
        let c = UIColor(self).cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .relativeColorimetric, options: nil).map(UIColor.init(cgColor:)) ?? UIColor(self)
        c.getRed(&r, green: &g, blue: &b, alpha: nil)
        func two(_ x: CGFloat) -> String { String(format: "%02x", Int((min(max(x, 0), 1) * 255).rounded())) }
        return "#\(two(r))\(two(g))\(two(b))"
    }
}

/// Lays the color behind each line of the words, as a marker would.
private struct Marker: TextRenderer {
    let color: Color

    /// Only above and below: room at the sides would let the words run into it, and they
    /// would part into other lines than before the verse was highlighted.
    var displayPadding: EdgeInsets { EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            context.fill(Path(roundedRect: line.typographicBounds.rect.insetBy(dx: -3, dy: -1), cornerRadius: 4), with: .color(color))
        }
        for line in layout { context.draw(line) }
    }
}

extension EnvironmentValues {
    /// The words are highlighted: what is muted elsewhere, a psalm's title, takes the page's ink.
    @Entry var isHighlighted = false
}

extension View {
    /// In the color the reader gave this verse, if any.
    func highlighted(_ verse: Int) -> some View { modifier(Highlighted(verse: verse)) }

    @MainActor @ViewBuilder func tinted(_ hex: String?) -> some View {
        if let hex { textRenderer(Marker(color: Tint.color(hex))).environment(\.isHighlighted, true) } else { self }
    }
}

/// By itself, so that a highlight draws no other verse again.
private struct Highlighted: ViewModifier {
    let verse: Int
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View { content.tinted(app.mine.colors[app.atlas.osis(verse)]) }
}

/// What VoiceOver says of a verse the reader highlighted or wrote on.
struct SaysMine: ViewModifier {
    let verse: Int
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        let id = app.atlas.osis(verse), mine = app.mine
        let said = [mine.colors[id].map { "Highlighted, \(MineColors.name($0).lowercased())" }, mine.written.contains(id) ? "You wrote a note" : nil].compactMap { $0 }
        content.accessibilityValue(said.joined(separator: ". "))
    }
}
