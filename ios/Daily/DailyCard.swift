// How the verse of the day is drawn, for every size. A verse is set as large as its
// box allows and is always whole: the first of the tries that fits is the one shown.

import SwiftUI
import UIKit
import WidgetKit

struct DailyCard: View {
    enum Shape: CaseIterable, Sendable { case small, medium, large, tall, rectangle }

    let verse: DailyVerse
    let shape: Shape
    /// The least room between the verse and the line under it.
    var gap: CGFloat = 4
    /// How wide the box is, where it is known: a size at which a word would be broken in two is passed over.
    var width: CGFloat?
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    /// One way to draw the page. No two may be equal: that would stop the widget.
    struct Try: Hashable {
        let passage: DailyVerse.Passage
        let size: CGFloat
        /// How much larger than usual the lines at the foot are.
        let foot: CGFloat
        let isNamed: Bool
        var gap: CGFloat = 4
        /// Ordinary letters, whatever the phone asks for: the last way to have the whole verse in the smallest box.
        var isPlain = false
    }

    var body: some View {
        ViewThatFits(in: .vertical) { ForEach(tries(scale), id: \.self, content: page) }
    }

    /// Larger text on the phone is tried first, then the plain sizes, so that nothing is ever cut.
    func tries(_ scale: CGFloat) -> [Try] {
        let top: CGFloat = switch shape { case .small: 20; case .medium: 24; case .large: 32; case .tall: 40; case .rectangle: 15 }
        let up = min(max(scale, 1), 2)
        var sizes: [CGFloat] = []
        var s = (top * up).rounded()
        while s > top { sizes.append(s); s = min(s - 1, (s * 0.93).rounded()) }
        s = top
        while s >= 11 { sizes.append(s); s -= s > 20 ? 2 : 1 }
        func ladder(_ p: DailyVerse.Passage, to least: CGFloat, named: Bool) -> [Try] {
            sizes.filter { $0 >= least }.map { Try(passage: p, size: $0, foot: $0 > top ? min(up, 1.5) : 1, isNamed: named, gap: gap) }
        }
        let named = verse.day != nil && shape != .rectangle
        var all: [Try]
        switch shape {
        case .rectangle:
            all = ladder(verse.short, to: 11, named: false)
            all.append(Try(passage: verse.short, size: 11, foot: 1, isNamed: false, gap: gap, isPlain: true))
        case .medium: all = ladder(verse.verse, to: 11, named: named)
        case .large, .tall: all = ladder(verse.verse, to: 16, named: named)
        case .small:
            let isShort = verse.short == verse.verse
            all = (named ? [true, false] : [false]).flatMap { n in
                ladder(verse.verse, to: isShort ? 11 : 13, named: n) + (isShort ? [] : ladder(verse.short, to: 11, named: n))
            }
            // A little air above the reference, given up only when nothing else fits.
            let last = all[all.count - 1]
            all = all.map { Try(passage: $0.passage, size: $0.size, foot: $0.foot, isNamed: $0.isNamed, gap: 8) } + [last]
        }
        guard let width else { return all }
        return all.dropLast().filter { Self.isWhole($0.passage.words, $0.size, width) } + all.suffix(1)
    }

    /// Whether every word stands on one line. Measured in bold letters, the widest the phone can ask for.
    static func isWhole(_ words: String, _ size: CGFloat, _ width: CGFloat) -> Bool {
        let plain = UIFont.systemFont(ofSize: size, weight: .bold)
        let font = plain.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? plain
        return words.split(separator: " ").allSatisfy { ($0 as NSString).size(withAttributes: [.font: font]).width <= width }
    }

    func page(_ t: Try) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t.passage.words)
                .font(.system(size: t.size, design: .serif))
                .lineSpacing(shape == .rectangle ? 0 : t.size * 0.12)
                .foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true)
            if shape != .rectangle { Spacer(minLength: t.gap) }
            foot(t)
        }
        .multilineTextAlignment(.leading)
        .transformEnvironment(\.legibilityWeight) { if t.isPlain { $0 = .regular } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(t.passage))
        .widgetURL(t.passage.address)
    }

    @ViewBuilder private func foot(_ t: Try) -> some View {
        let day = t.isNamed ? verse.day : nil
        switch shape {
        case .small, .rectangle:
            name(t.passage, shape == .small ? max(11, (min(t.size, 20) * 0.75).rounded()) * t.foot : 11).fixedSize(horizontal: false, vertical: true)
            if let day { small(day, 11 * t.foot).fixedSize(horizontal: false, vertical: true) }
        case .medium:
            // The Bible's name goes first where a line is too short for all three.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    name(t.passage, 13 * t.foot)
                    small("BSB", 11 * t.foot)
                    Spacer(minLength: 4)
                    if let day { small(day, 11 * t.foot) }
                }
                foot(t.passage, day, 13 * t.foot, 11 * t.foot)
                stacked(t.passage, day, 13 * t.foot, 11 * t.foot)
            }
        case .large, .tall:
            ViewThatFits(in: .horizontal) {
                foot(t.passage, day, 15 * t.foot, 13 * t.foot)
                stacked(t.passage, day, 15 * t.foot, 13 * t.foot)
            }
            small("Berean Standard Bible", 11 * t.foot).padding(.top, 2)
        }
    }

    private func foot(_ p: DailyVerse.Passage, _ day: String?, _ size: CGFloat, _ less: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            name(p, size)
            Spacer(minLength: 4)
            if let day { small(day, less) }
        }
    }

    private func stacked(_ p: DailyVerse.Passage, _ day: String?, _ size: CGFloat, _ less: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            name(p, size)
            if let day { small(day, less) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func name(_ p: DailyVerse.Passage, _ size: CGFloat) -> some View {
        Text(p.name).font(.system(size: size, weight: .semibold)).foregroundStyle(shape == .rectangle ? AnyShapeStyle(.primary) : AnyShapeStyle(Color("AccentColor"))).widgetAccentable()
    }

    private func small(_ words: String, _ size: CGFloat) -> some View {
        Text(words).font(.system(size: size)).foregroundStyle(Color("Muted"))
    }

    /// The Lock Screen has one color of its own.
    private var ink: AnyShapeStyle { shape == .rectangle ? AnyShapeStyle(.primary) : AnyShapeStyle(Color("Ink")) }

    private func spoken(_ p: DailyVerse.Passage) -> String { [p.words, p.name, verse.day].compactMap { $0 }.joined(separator: " ") }
}
