// The stops of "Show me around", in parts, after the site's own guide
// (web/src/ui/guide/stops.ts): each thing the app can do, in plain words, shown on
// the app's real screens. This file is the only place to edit when the app gains a
// feature: add a stop to the part it belongs to.
//
// A stop says what the small screen above its words should show. Commentary stays
// closed here as everywhere: the picture is the app itself, behind the same notice.

import Foundation

struct GuideStop: Identifiable, Equatable {
    let id: String
    let title: String
    let body: String
    var scene = GuideScene()
}

struct GuidePart: Identifiable, Equatable {
    let id: String
    let name: String
    /// What the part covers, for the list of parts.
    let about: String
    let stops: [GuideStop]
}

/// How the small screen looks at a stop. What a scene leaves out is plain.
struct GuideScene: Equatable {
    enum Page: Equatable { case app, settings, sources, theme(String), ask(String), tour, hubs, daily, wheel, ownNote, practice, mine, insights, picture }
    /// What to draw a line around, at the foot of the small screen.
    enum Light: Equatable { case bar, row, marks }

    var page = Page.app
    /// The verse in focus, as in the site's addresses.
    var verse: String?
    /// The chapter on the page when no verse is in focus.
    var chapter: String?
    var tab = VerseTab.read
    var depth = Depth.simple
    var light: Light?
    /// The verse was followed from another, so that there is a way back.
    var from: String?
    /// Some verses are highlighted, written on and being learned. They are the picture's
    /// own (GuideStage.kept), never the reader's.
    var isMine = false
}

enum GuideStops {
    static let hello = GuideStop(
        id: "hello", title: "Welcome to Bible Atlas",
        body: "The Bible often points to itself: one passage quotes, echoes or answers another. This app shows you those links, one verse at a time. The basics take a minute, and you can go on from there to see everything the app can do.",
        scene: GuideScene(verse: "Isa.53.5", tab: .links))

    static let parts: [GuidePart] = [
        GuidePart(id: "basics", name: "The basics", about: "The page, a verse, its links, search, asking, going deeper", stops: [
            GuideStop(id: "page", title: "Move through the Bible",
                      body: "Swipe left or right to turn the chapter, or use the arrows at the foot of the page. Tap the chapter’s name between them to go to any book.",
                      scene: GuideScene(chapter: "John.3.1", light: .bar)),
            GuideStop(id: "verse", title: "Open any verse",
                      body: "Tap a verse to open it. The bar along the bottom is then about that verse, and holds what there is to see. Tap the verse again to let it go.",
                      scene: GuideScene(verse: "Isa.53.5", light: .bar)),
            GuideStop(id: "links", title: "What a verse is linked to",
                      body: "The whole Bible runs down the side, from Genesis at the top to Revelation at the foot. Each arc joins your verse to a linked passage. Slide your thumb up or down to light one after another.",
                      scene: GuideScene(verse: "Isa.53.5", tab: .links)),
            GuideStop(id: "search", title: "Find a verse or a word",
                      body: "The magnifying glass is at the foot of the page. Type a reference like John 3:16, or a few words you remember in any translation. Typing mistakes are fine. A Hebrew or Greek word works too, even by its sound, like “shalom”.",
                      scene: GuideScene(chapter: "John.3.1", light: .bar)),
            GuideStop(id: "ask", title: "Ask the Bible a question",
                      body: "Type a question into search, such as “who is Jesus”, and tap the line marked Ask. The answer is whole verses and words of the Bible, one after another, with nothing written in between.",
                      scene: GuideScene(page: .ask("who-is-jesus"))),
            GuideStop(id: "depth", title: "Go deeper when you want",
                      body: "You start at Simple. Study adds the Hebrew and Greek, people, journeys, study notes and why verses are linked. Deep adds how a verse is written, and Christian writers. You can switch at any time, under More on a verse or in Settings.",
                      scene: GuideScene(page: .settings)),
            GuideStop(id: "enough", title: "That is enough to start",
                      body: "You can begin reading now, or keep going to see everything else the app can do. Either way, “Show me around” is in Settings whenever you like.",
                      scene: GuideScene(chapter: "John.3.1")),
        ]),
        GuidePart(id: "reading", name: "Reading", about: "When a chapter happened, larger words, your own audio", stops: [
            GuideStop(id: "when", title: "When it happened",
                      body: "Under the chapter’s name, a line says when its events took place. Tap it for when the chapter was written, and for the sources behind each date.",
                      scene: GuideScene(chapter: "Exod.14.1")),
            GuideStop(id: "size", title: "Larger words, light or dark",
                      body: "Settings makes the words larger or smaller, and keeps the page light or dark, or as your phone has it.",
                      scene: GuideScene(page: .settings)),
            GuideStop(id: "own-audio", title: "Listen to your own recording",
                      body: "“Your own audio” is in the menu at the foot of the page. Add a recording of the Bible, even one you or a friend made, and listen beside the text. It stays on this device. If it comes with captions, the verse being read lights up. “Listen”, beside it, plays talks and other recordings from a folder you choose, and “Photo widget” puts your own photos on your Home Screen.",
                      scene: GuideScene(chapter: "John.3.1", light: .bar)),
        ]),
        GuidePart(id: "verse", name: "On an open verse", about: "Places, quotations, parallels, notes, sharing, a picture", stops: [
            GuideStop(id: "places", title: "Places on a real map",
                      body: "When a verse names a place, open it on a map of the Bible lands.",
                      scene: GuideScene(verse: "Matt.2.1", tab: .places)),
            GuideStop(id: "more", title: "Where the Bible points to itself",
                      body: "More starts with the Bible itself. When a verse quotes another, fulfils a promise or tells the same event again, a line says so and opens the passages together.",
                      scene: GuideScene(verse: "Isa.53.5", tab: .more)),
            GuideStop(id: "commentary", title: "God’s Word first, then people’s words",
                      body: "Notes written by people stay closed until you ask for them. The first time, two short pages explain that commentary is not God’s Word. After that, notes open right away.",
                      scene: GuideScene(verse: "John.3.14", tab: .more)),
            GuideStop(id: "share", title: "Copy or share a verse",
                      body: "While you read, the open verse is named above the bar. The keys beside its name copy it or send it to someone.",
                      scene: GuideScene(verse: "John.3.16", light: .row)),
            GuideStop(id: "picture", title: "Share a verse as a picture",
                      body: "The share key beside the verse’s name makes a picture of it with its links in a night sky, ready to send or save. It comes in three shapes, and the words can go on their own too.",
                      scene: GuideScene(page: .picture, verse: "John.3.16")),
        ]),
        GuidePart(id: "mine", name: "Your own verses and notes", about: "Highlights, your notes, learning by heart, your time here", stops: [
            GuideStop(id: "highlight", title: "Highlight in any color",
                      body: "Tap a verse, then the marker beside its name. Pick a color, or mix one of your own. Tap the same color again to take it away.",
                      scene: GuideScene(verse: "John.3.16", light: .marks, isMine: true)),
            GuideStop(id: "own-notes", title: "Write your own notes",
                      body: "The same marker has a key to add a note, for what you see in a verse. A small pencil then stands under the verse on the page, and a tap on it opens your note.",
                      scene: GuideScene(page: .ownNote, verse: "John.3.16", isMine: true)),
            GuideStop(id: "memorize", title: "Learn a verse by heart",
                      body: "Memorize, beside the note key, starts with the whole verse to read out loud. A few words are hidden, then more, until you can say it all. “Hear it” reads it to you a phrase at a time\(Aloud.canHear ? ", and “Say it” lights up each word as the iPhone hears you" : ""). For several verses as one, tap “Add more verses”, then the last one you want. It comes back the next day, a few days later, a week later, then once a month.",
                      scene: GuideScene(page: .practice, verse: "John.3.16")),
            GuideStop(id: "mine", title: "All of them in one list",
                      body: "“Your verses and notes”, in the “...” menu at the foot of the page, lists what you are memorizing, your notes and your highlights. They are kept only on this iPhone, and you can save a copy there.",
                      scene: GuideScene(page: .mine, isMine: true)),
            GuideStop(id: "insights", title: "Your time here",
                      body: "Insights, in Settings, shows how long you have read here and the verses and parts of the app you open most. It is kept only on this iPhone. “Everyone” shows what is opened most at everyversemap.com.",
                      scene: GuideScene(page: .insights)),
        ]),
        GuidePart(id: "themes", name: "Themes and guided tours", about: "One idea followed from Genesis to Revelation", stops: [
            GuideStop(id: "theme", title: "Follow one theme",
                      body: "Here is the Lamb. A verse’s themes are under More, and each one leads to every verse that has it. Each theme follows real Hebrew and Greek words, so you can check every one.",
                      scene: GuideScene(page: .theme("lamb"))),
            GuideStop(id: "tour", title: "Take a guided tour",
                      body: "A guided tour is a short walk through chosen verses. Next moves you along, and the key with the number lists every stop. Tours start from Explore, in the “...” menu at the foot of the page, and carry on there from where you left.",
                      scene: GuideScene(page: .tour)),
        ]),
        GuidePart(id: "study", name: "Study", about: "Hebrew and Greek, why verses are linked, journeys, notes, the wheel", stops: [
            GuideStop(id: "original", title: "The Hebrew and Greek",
                      body: "At Study, Words shows the words the verse was first written in. Tap one for its study: what it means, how else it is translated, its family, and every verse that has it. You do not need to know the alphabet.",
                      scene: GuideScene(verse: "John.3.16", tab: .words, depth: .study)),
            GuideStop(id: "shared", title: "Why two verses are linked",
                      body: "At Study, two more keys stand under a link. Why linked shows the words both verses share, and how many readers voted for the link. Paths finds chains of links that lead from one verse to the other.",
                      scene: GuideScene(verse: "John.3.16", tab: .links, depth: .study)),
            GuideStop(id: "journeys", title: "Follow a journey",
                      body: "Walk with Abraham, the Exodus, Jesus or Paul on the map of the Bible lands, stop by stop, with the verse for each. At Study, the journeys are under Places on a verse that is a stop.",
                      scene: GuideScene(verse: "Acts.13.6", tab: .places, depth: .study)),
            GuideStop(id: "notes", title: "Study notes and more",
                      body: "At Study, More has more to show: the people a verse names, short notes from an open study Bible, old Bible dictionaries, and questions people often ask. Like all commentary, notes open after the notice.",
                      scene: GuideScene(verse: "John.3.16", tab: .more, depth: .study)),
            GuideStop(id: "hubs", title: "The most connected verses",
                      body: "These are the verses that the rest of the Bible leans on most, a good place to look around when you are not sure where to start. They are in Explore, in the “...” menu. At Simple, tap “Study has two more” there.",
                      scene: GuideScene(page: .hubs, depth: .study)),
            GuideStop(id: "wheel", title: "The Bible as a wheel",
                      body: "The wheel shows which books speak to each other most. Turn it with your thumb, and the book that comes to the foot lights its ribbons. It is in Explore too, beside the most connected verses.",
                      scene: GuideScene(page: .wheel, depth: .study)),
        ]),
        GuidePart(id: "deep", name: "Deep", about: "How a verse is written, Christian writers, sources", stops: [
            GuideStop(id: "deep-verse", title: "A verse at Deep",
                      body: "At Deep, More also shows how a passage is written: its figures of speech, its patterns, the way it is built and the choice of its words. In the New Testament it has the verse in Syriac too, an early translation.",
                      scene: GuideScene(verse: "John.1.1", tab: .more, depth: .deep)),
            GuideStop(id: "voices", title: "Christian writers",
                      body: "What writers such as the Church Fathers, Luther, Calvin, Matthew Henry and John Wesley wrote about the verse, in their own words. At Deep they are under Writers, in the bar of an open verse.",
                      scene: GuideScene(verse: "John.3.16", tab: .writers, depth: .deep)),
            GuideStop(id: "sources", title: "Where everything comes from",
                      body: "Sources, at the end of Settings, lists the works the app uses: what each is for, who made it, and where to see it yourself.",
                      scene: GuideScene(page: .sources, depth: .deep)),
        ]),
        GuidePart(id: "good", name: "Good to know", about: "Finding your way back, no connection needed", stops: [
            GuideStop(id: "back", title: "The way back",
                      body: "After you follow a link, a search or an answer, a key above the bar takes you back to where you were. On nearly every page that opens over another, Back or Done is at the foot, by your thumb.",
                      scene: GuideScene(verse: "John.1.29", from: "Isa.53.7")),
            GuideStop(id: "daily", title: "A verse each morning",
                      body: "Bible Atlas can put a verse on your Home Screen or Lock Screen, a new one each day. Tap it to read it in its chapter. “Verse of the day” in Explore shows how to add it.",
                      scene: GuideScene(page: .daily)),
            GuideStop(id: "offline", title: "It works without a connection",
                      body: "The text, its links, maps and notes are all on your phone. Only the website’s pages, and everyone’s totals in Insights, need a connection.",
                      scene: GuideScene(chapter: "Ps.23.1")),
            GuideStop(id: "end", title: "That is everything",
                      body: "“Show me around”, in Settings and in Explore, brings this back, and you can jump straight to any part. Your page is where you left it, at the level you were using.",
                      scene: GuideScene(chapter: "Ps.23.1")),
        ]),
    ]

    /// Every stop in order, with its part and its place there.
    static let all: [(part: GuidePart, stop: GuideStop, k: Int)] = parts.flatMap { p in p.stops.enumerated().map { (p, $1, $0) } }
}

/// Where a voice could be added: it would read each stop as it comes up. None is
/// included, and the guide makes no sound.
@MainActor protocol GuideVoice {
    func read(_ stop: GuideStop)
    func stop()
}

@MainActor enum GuideVoices {
    static let one: (any GuideVoice)? = nil
}
