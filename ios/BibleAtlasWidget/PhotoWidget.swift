// A photo from a folder the reader chose, over the whole widget, another one each hour.
// The app keeps the copies and settles their order (PhotoShare/); nothing is fetched here.

import SwiftUI
import WidgetKit

struct PhotoEntry: TimelineEntry {
    let turn: PhotoTurn
    var date: Date { turn.date }
}

struct PhotoProvider: TimelineProvider {
    /// A few hours at a time: every entry is drawn at once, and a widget gets little memory.
    private static let hours = 4

    private func next(_ count: Int) -> (turns: [PhotoTurn], again: Date?) { PhotoTurn.next(count, from: .now, on: .shared) }

    func placeholder(in context: Context) -> PhotoEntry { PhotoEntry(turn: next(1).turns[0]) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (PhotoEntry) -> Void) { completion(PhotoEntry(turn: next(1).turns[0])) }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<PhotoEntry>) -> Void) {
        let (turns, again) = next(Self.hours)
        completion(Timeline(entries: turns.map(PhotoEntry.init), policy: again.map { .after($0) } ?? .never))
    }
}

struct PhotoWidget: Widget {
    private static var families: [WidgetFamily] {
        var all: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
        if #available(iOS 27.0, *) { all.append(.systemExtraLargePortrait) }
        return all
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PhotoCard.kind, provider: PhotoProvider()) { PhotoCard(shows: $0.turn.shows).containerBackground(Color("Page"), for: .widget) }
            .configurationDisplayName("Photo")
            .description("A photo from a folder you choose, another one each hour.")
            .supportedFamilies(Self.families)
            // The photo goes to the edge.
            .contentMarginsDisabled()
            // For the Home Screen only.
            .disfavoredLocations([.lockScreen, .standBy], for: [.systemSmall])
    }
}
