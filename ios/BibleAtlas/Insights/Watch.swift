// What tells that something was opened: the app's own state, watched from one place, so
// that no screen has to say so itself. A feature has the site's name for it
// (web/src/data/features.json), or one of the app's own (`InsightNames.own`).
//
// The small app inside the guide is a picture, and is never counted.

import SwiftUI

extension View {
    func countedForInsights() -> some View { modifier(WatchPlaces()).modifier(WatchFeatures()) }
}

extension AppModel {
    /// A part of the app was used.
    func used(_ feature: String) { if !around.isPicture { Insights.shared.used(feature) } }

    /// The reader went on to a page, from a verse or a search.
    func followed(_ old: [VerseStep], _ new: [VerseStep]) {
        guard !around.isPicture, new.count > old.count, let step = new.last else { return }
        let insights = Insights.shared
        switch step {
        case .theme(let j):
            insights.count("h.\(atlas.themes[j].id)")
            insights.used("theme")
        case .word(let r):
            insights.count("w.\(atlas.lemmas.key[r])")
            insights.used("word")
        case .words: insights.used("words")
        case .note(let id, _): insights.used(id == "layers" ? id : "x-\(id)")
        case .layers: insights.used("layers")
        case .walk: insights.used("x-wordplay")
        case .person, .people: insights.used("x-people")
        case .entry, .dictionary: insights.used("x-dictionary")
        case .ask(.asked): insights.used("ask")
        case .ask, .chapter, .deeper: break
        }
    }
}

extension Atlas {
    /// "John.3", as the site names a chapter.
    func osis(_ p: Place) -> String { "\(books[p.book].osis).\(p.chapter)" }
}

/// The page, the verse in focus, and the clock.
private struct WatchPlaces: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @Environment(\.scenePhase) private var phase

    private var insights: Insights? { app.around.isPicture ? nil : .shared }
    private var here: String { app.atlas.osis(app.place) }

    func body(content: Content) -> some View {
        content
            .onChange(of: phase, initial: true) {
                if phase == .active { insights?.came() } else { insights?.left(here, isListening: player.playing) }
            }
            .task {
                guard let insights else { return }
                var ticks = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled else { return }
                    insights.tick(here, top: app.top, isListening: player.playing)
                    ticks += 1
                    if ticks % 12 == 0 { insights.keep() }
                }
            }
            .onChange(of: app.place, initial: true) { old, new in
                insights?.opened(chapter: app.atlas.osis(new), isNew: old != new)
                if old != new, app.atlas.chapter(old, step: 1) == new || app.atlas.chapter(old, step: -1) == new { insights?.used("turn") }
            }
            .onChange(of: app.focus) { if let v = app.focus { insights?.opened(verse: app.atlas.osis(v)) } }
            .onChange(of: player.playing) { if player.playing { insights?.used("listen") } }
    }
}

/// The screens and the settings.
private struct WatchFeatures: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content
            .onChange(of: app.tab) { if let f = name(app.tab) { app.used(f) } }
            .onChange(of: app.sheet) { if let f = app.sheet.flatMap(name) { app.used(f) } }
            .onChange(of: app.depth) { app.used("level") }
            .onChange(of: app.around.screen) { if let s = app.around.screen { app.used(name(s)) } }
            .onChange(of: app.around.path) { old, new in
                if new.count > old.count, let s = new.last { app.used(s == .hubs ? "hubs" : "daily") }
            }
            .onChange(of: Commentary.shared.isOpen) { if Commentary.shared.isOpen { app.used("commentary") } }
            .onChange(of: app.mine.colors.count) { old, new in if new > old { app.used("highlight") } }
            .onChange(of: app.mine.written.count) { old, new in if new > old { app.used("note") } }
    }

    private func name(_ t: VerseTab) -> String? {
        switch t {
        case .links: "links"
        case .places: "x-real-map"
        case .writers: "x-voices"
        case .words: "words"
        case .read, .more: nil
        }
    }

    private func name(_ s: AppModel.Sheet) -> String? {
        switch s {
        case .books: "books"
        case .search: "search"
        case .ownAudio, .player: "own-audio"
        case .listen: "talks"
        case .explore: "explore"
        case .mine(.practice), .mine(.handsFree): "memorize"
        case .mine(.list): "mine"
        case .mine(.note), .settings, .chapter, .photos: nil
        }
    }

    private func name(_ s: Around.Screen) -> String {
        switch s {
        case .tour: "tour"
        case .wheel: "wheel"
        case .guide: "guide"
        }
    }
}
