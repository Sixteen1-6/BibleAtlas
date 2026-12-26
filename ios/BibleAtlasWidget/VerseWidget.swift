// The verse of the day on the Home Screen and the Lock Screen. It works the verse out
// by itself (Daily/), so it needs neither the app nor a connection.

import SwiftUI
import WidgetKit

struct VerseEntry: TimelineEntry {
    let date: Date
    let verse: DailyVerse
    init(_ date: Date) { (self.date, verse) = (date, DailyVerse.on(date)) }
}

struct VerseProvider: TimelineProvider {
    func placeholder(in context: Context) -> VerseEntry { VerseEntry(.now) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (VerseEntry) -> Void) { completion(VerseEntry(.now)) }

    /// Eight days at once, each from its first moment. Asked for again after three hours
    /// at most, for a reader who has flown to another time zone.
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<VerseEntry>) -> Void) {
        let days = DailyVerse.starts(from: .now, count: 8)
        completion(Timeline(entries: days.map(VerseEntry.init), policy: .after(min(days[1], .now + 3 * 3600))))
    }
}

struct VerseWidgetView: View {
    let entry: VerseEntry
    @Environment(\.widgetFamily) private var family

    private var shape: DailyCard.Shape {
        switch family {
        case .systemSmall: .small
        case .systemMedium: .medium
        case .systemLarge: .large
        case .accessoryRectangular: .rectangle
        default: .tall
        }
    }

    var body: some View {
        GeometryReader { box in
            DailyCard(verse: entry.verse, shape: shape, width: box.size.width)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: shape == .rectangle ? .leading : .topLeading)
        }
            .containerBackground(Color("Page"), for: .widget)
    }
}

@main
struct VerseWidget: Widget {
    private static var families: [WidgetFamily] {
        var all: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular]
        if #available(iOS 27.0, *) { all.append(.systemExtraLargePortrait) }
        return all
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DailyVerse.kind, provider: VerseProvider()) { VerseWidgetView(entry: $0) }
            .configurationDisplayName("Verse of the day")
            .description("Read a verse each morning.")
            .supportedFamilies(Self.families)
    }
}
