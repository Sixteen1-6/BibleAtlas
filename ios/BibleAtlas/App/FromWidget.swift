// A tap on the verse of the day, wherever the app was.

import SwiftUI
import WidgetKit

extension DailyVerse {
    /// The verse an address asks for: bibleatlas://verse/John.3.16
    static func verse(in url: URL, of atlas: Atlas) -> Int? {
        guard url.scheme == "bibleatlas", url.host() == "verse", url.pathComponents.count == 2 else { return nil }
        return atlas.verse(osis: url.lastPathComponent)
    }

    /// Drawn anew each time the app comes to the front, for a reader who has travelled.
    static func refresh() { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
}

extension AppModel {
    /// Lit on its chapter's page with its bar, whatever was open, at the level the
    /// reader is at. The way back is kept.
    func arrive(at v: Int) {
        around.screen = nil
        open(verse: v)
        if focus != v { tap(v) }
    }
}
