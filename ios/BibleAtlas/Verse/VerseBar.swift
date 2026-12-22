// The bar of a tapped verse: what there is to see on it, each a tap away.

import SwiftUI

/// How much there is on a verse. Only what is open to the reader is looked up.
struct VerseCounts: Equatable, Sendable {
    let verse: Int
    var links = 0
    var places = false
    var words = false
    var writers = 0

    static func of(_ v: Int, tabs: [VerseTab], depth: Depth = .simple, in atlas: Atlas) async -> VerseCounts {
        async let links = VerseLinks.of(v, depth: depth, in: atlas).all.count
        async let places = PlacesIndex.has(v, in: atlas)
        async let words = tabs.contains(.words) ? !OriginalWords.of(v, in: atlas).isEmpty : false
        async let writers = tabs.contains(.writers) ? WritersIndex.count(v, in: atlas) : 0
        return await VerseCounts(verse: v, links: links, places: places, words: words, writers: writers)
    }

    /// Nothing opens empty.
    func has(_ t: VerseTab) -> Bool {
        switch t {
        case .read, .more: true
        case .links: links > 0
        case .places: places
        case .words: words
        case .writers: writers > 0
        }
    }
}

/// The keys of the bar, in their order.
struct VerseItems: Equatable {
    static let order: [VerseTab] = [.read, .links, .places, .writers, .words, .more]
    let verse: Int
    let tabs: [VerseTab]
    /// Nil while they are looked up.
    var counts: VerseCounts?

    init(_ c: VerseCounts, tabs open: [VerseTab]) {
        verse = c.verse
        counts = c
        tabs = open.filter(c.has)
    }

    init(waitingFor v: Int, tabs open: [VerseTab]) {
        verse = v
        tabs = open
    }

    func isReady(_ t: VerseTab) -> Bool { t == .read || t == .more || counts?.has(t) == true }
}

struct VerseBar: View {
    let items: VerseItems
    @Environment(AppModel.self) private var app
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items.tabs, id: \.self) { t in
                let on = app.tab == t, count = count(t)
                Button { app.go(t) } label: { face(t, on, count) }
                    .buttonStyle(.plain)
                    .disabled(!items.isReady(t))
                    .accessibilityLabel(count.map { "\(t.name), \($0)" } ?? t.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityShowsLargeContentViewer { Label(count.map { "\($0) \(t.name)" } ?? t.name, systemImage: icon(t)) }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1).ignoresSafeArea(edges: .horizontal) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.atlas.label(items.verse))
        // Six keys have to fit across: larger settings hold a key to see it large.
        .dynamicTypeSize(...(items.tabs.count > 5 ? DynamicTypeSize.xLarge : .xxLarge))
    }

    private func face(_ t: VerseTab, _ on: Bool, _ count: Int?) -> some View {
        // On its side the phone has width to spare and no height.
        let stack = height == .compact ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 2))
        return stack {
            Group {
                if let count {
                    Text(count.formatted()).monospacedDigit()
                } else if t == .words {
                    // The first letters of the language the verse was written in.
                    Text(app.atlas.books[app.atlas.place(of: items.verse).book].isOldTestament ? "אב" : "Αα")
                } else {
                    Image(systemName: icon(t))
                }
            }
            .font(.body.weight(.semibold))
            .frame(minHeight: 22)
            Text(t.name).font(.caption.weight(.medium))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(on ? Color.accentColor : Color("Muted"))
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, minHeight: height == .compact ? 44 : 52)
        .background { if on { RoundedRectangle(cornerRadius: 16).fill(Color("AccentSoft")) } }
        .opacity(items.isReady(t) ? 1 : 0.4)
        .contentShape(Rectangle())
    }

    private func count(_ t: VerseTab) -> Int? {
        switch t {
        case .links: items.counts?.links
        case .writers: items.counts?.writers
        default: nil
        }
    }

    private func icon(_ t: VerseTab) -> String {
        switch t {
        case .read: "text.justify.left"
        case .links: "link"
        case .places: "scope"
        case .writers: "text.quote"
        case .words: "character.book.closed"
        case .more: "ellipsis"
        }
    }
}

/// Over the bar while reading: which verse it is about, and what to do with its words.
struct FocusRow: View {
    let verse: Int
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            Text(app.atlas.label(verse))
                .font(.headline)
                .foregroundStyle(Color("Ink"))
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            if !app.atlas.bsb[verse].isEmpty {
                CopyKey(text: app.atlas.quotation(verse)).id(verse)
                ShareLink(item: app.atlas.quotation(verse)) { face("square.and.arrow.up") }
                    .accessibilityLabel("Share")
            }
            Button { app.closeVerse() } label: { face("xmark").foregroundStyle(Color("Muted")) }
                .accessibilityLabel("Close \(app.atlas.label(verse))")
        }
        .padding(.leading, 20)
        .padding(.trailing, 6)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .background { Color("Surface").ignoresSafeArea(edges: .horizontal) }
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1).ignoresSafeArea(edges: .horizontal) }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func face(_ icon: String) -> some View {
        Image(systemName: icon).font(.title3).frame(width: 48, height: 48).contentShape(Rectangle())
    }
}
