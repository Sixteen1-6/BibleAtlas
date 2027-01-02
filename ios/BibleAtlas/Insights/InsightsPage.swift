// Insights, in Settings: the reader's own time and what they open most, from this iPhone
// alone, and everyone's from the site. Both sides are the same few pieces, as on the site
// (web/src/ui/insights/View.tsx): figures, one chart of days, and lists.

import SwiftUI

struct InsightsPage: View {
    enum Side: String, CaseIterable { case yours = "Yours", everyone = "Everyone" }

    var insights = Insights.shared
    @State var side = Side.yours
    @State private var everyone: Everyone?
    @State private var isLost = false
    @State private var tries = 0
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                switch side {
                case .yours: YourInsights(insights: insights)
                case .everyone: EveryoneInsights(all: everyone, isLost: isLost) { tries += 1 }
                }
            }
            .frame(maxWidth: 600, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .id(side)
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BackBar {
                Picker("Whose", selection: $side) { ForEach(Side.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented)
                    .controlSize(.large)
                    .frame(minHeight: 44)
            }
        }
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .onAppear { app.used("insights") }
        .task(id: Asked(side: side, tries: tries)) {
            guard side == .everyone, everyone == nil else { return }
            isLost = false
            do { everyone = try await Everyone.load() } catch { isLost = !Task.isCancelled }
        }
    }

    private struct Asked: Equatable { let side: Side, tries: Int }
}

// MARK: Yours

private struct YourInsights: View {
    let insights: Insights
    @Environment(AppModel.self) private var app
    @State private var asking: Asking?

    private enum Asking { case erase, stop }

    var body: some View {
        Group {
            if !insights.isKeeping {
                Lead("Your own history is off, and nothing is kept.")
            } else if let t = insights.kept {
                kept(t)
            } else {
                Lead("Open a verse or read for a moment, and it shows here.")
            }
        }
        VStack(alignment: .leading, spacing: 14) {
            Text("Kept only on this iPhone and never sent anywhere. No one else can see it. The website keeps its own, in your browser.")
                .font(.footnote).foregroundStyle(Color("Muted"))
            Toggle("Keep my history here", isOn: Binding { insights.isKeeping } set: { on in
                if on || insights.kept == nil { insights.setKeeping(on) } else { asking = .stop }
            })
            .frame(minHeight: 44)
            if insights.isKeeping, insights.kept != nil {
                Button("Erase my history") { asking = .erase }
                    .foregroundStyle(Color.accentColor)
                    .frame(minHeight: 44)
            }
        }
        .confirmationDialog(asking == .stop ? "This erases the history kept here." : "Erase all of it? This cannot be undone.",
                            isPresented: Binding { asking != nil } set: { if !$0 { asking = nil } }, titleVisibility: .visible, presenting: asking) { what in
            Button(what == .stop ? "Turn off and erase" : "Erase", role: .destructive) {
                if what == .stop { insights.setKeeping(false) } else { insights.erase() }
            }
        }
    }

    @ViewBuilder private func kept(_ t: Tally) -> some View {
        let verses = t.most("v"), chapters = t.most("c")
        let visits = max(1, t.n["s.visits"] ?? 1), heard = t.n["s.listen"] ?? 0
        let times = { (n: Int) in InsightWords.many(n, "time") }
        Hero(InsightWords.time(t.n["s.secs"] ?? 0),
             "here since \(InsightWords.day(t.since)), on \(InsightWords.many(max(1, t.days.count), "day"))\(heard >= 60 ? ", and \(InsightWords.time(heard)) of listening" : "")")
        Figures([
            (verses.count.formatted(), verses.count == 1 ? "verse opened" : "verses opened"),
            (chapters.count.formatted(), chapters.count == 1 ? "chapter opened" : "chapters opened"),
            (visits.formatted(), visits == 1 ? "visit" : "visits"),
        ])
        if t.days.count > 1 {
            DayBars(title: "Your last 30 days", today: MineDays.name(.now), of: t.days.mapValues(\.secs)) { _, secs in secs > 0 ? InsightWords.time(secs) : "not here" }
        }
        InsightList("Where you spend the most time", t.most("t").compactMap { app.chapterRow($0, InsightWords.time) })
        InsightList("Verses you open most", verses.compactMap { app.verseRow($0, times) })
        InsightList("Opened last", t.recent.compactMap { r in app.verseRow((r.id, 0)) { _ in InsightWords.when(r.at) } }, hasBars: false)
        InsightList("What you use most", InsightNames.every(InsightNames.here.features.merging(InsightNames.own) { $1 }, "f", in: t.n).filter { $0.n > 0 }.map { InsightRow(id: $0.id, name: $0.name, n: $0.n, value: times($0.n)) })
        InsightList("Themes you open", t.most("h").compactMap { app.themeRow($0, times) })
        InsightList("Words you study", t.most("w").compactMap { app.wordRow($0, times) })
    }
}

// MARK: Everyone

private struct EveryoneInsights: View {
    let all: Everyone?
    let isLost: Bool
    let again: () -> Void
    @Environment(AppModel.self) private var app
    @State private var isMonth = false
    @State private var isOpen = false

    var body: some View {
        if let all {
            if let since = all.since, all.all.visits > 0 { totals(all, since) } else {
                Lead("Counting has just begun. The first totals show within about ten minutes of a visit.")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("These are the totals of everyversemap.com, for everyone together. Nothing says who opened what. This app adds nothing to them.")
                    .font(.footnote).foregroundStyle(Color("Muted"))
                SwiftUI.Link("How it is counted", destination: Everyone.site).foregroundStyle(Color("LinkBlue")).frame(minHeight: 44)
            }
        } else if isLost {
            Lead("The totals could not be loaded just now. They need a connection.")
            Button { again() } label: { Text("Try again").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
        } else {
            Lead("Adding it up…")
        }
    }

    @ViewBuilder private func totals(_ e: Everyone, _ since: String) -> some View {
        let hasMonths = since.prefix(7) != e.today.prefix(7)
        let k = hasMonths && isMonth ? e.month : e.all, visits = max(1, k.visits), isAll = !(hasMonths && isMonth)
        let new = k.n["s.new"] ?? 0
        let times = { (n: Int) in InsightWords.many(n, "time") }
        let verses = InsightWords.average(k.total("v"), visits), pressed = InsightWords.average(k.pressed, visits)
        let each = { (n: Int) in n > 0 ? "\(times(n)), \(InsightWords.perVisit(n, visits))" : "not yet" }
        if hasMonths {
            Picker("How far back", selection: $isMonth) {
                Text("All time").tag(false)
                Text("This month").tag(true)
            }
            .pickerStyle(.segmented)
        }
        Hero(InsightWords.time(k.secs), "spent at everyversemap.com by everyone \(isAll ? "since \(InsightWords.day(since))" : "this month")")
        Figures([
            (k.visits.formatted(), k.visits == 1 ? "visit" : "visits"),
            (new.formatted(), isAll ? (new == 1 ? "device" : "devices") : "new devices"),
            (k.total("v").formatted(), k.total("v") == 1 ? "time a verse was opened" : "times a verse was opened"),
        ])
        VStack(alignment: .leading, spacing: 8) {
            Heading("On average, a visit")
            Figures([
                (InsightWords.time(Int((Double(k.secs) / Double(visits)).rounded())).replacing(#/ minutes?$/#, with: " min"), "long"),
                (verses, verses == "1" ? "verse opened" : "verses opened"),
                (pressed, pressed == "1" ? "button pressed" : "buttons pressed"),
            ])
        }
        InsightList("Features people use", InsightNames.every(InsightNames.here.features, "f", in: k.n).map { InsightRow(id: $0.id, name: $0.name, n: $0.n, value: each($0.n)) }, short: 8)
        InsightList("Every button", InsightNames.every(InsightNames.here.buttons, "k", in: k.n).map { InsightRow(id: $0.id, name: $0.name, n: $0.n, value: each($0.n)) }, short: 8)
        if e.days.count > 1 {
            DayBars(title: "Visits in the last 30 days", today: e.today, of: Dictionary(e.days.map { ($0.day, $0.visits) }) { $1 }) { day, n in
                n > 0 ? "\(InsightWords.many(n, "visit")), \(InsightWords.time(e.days.first { $0.day == day }?.secs ?? 0))" : "no visits"
            }
        }
        InsightList("Verses opened most", (k.top["v"] ?? []).compactMap { app.verseRow(($0.id, $0.n), times) })
        InsightList("Chapters people spend the most time in", (k.top["t"] ?? []).compactMap { app.chapterRow(($0.id, $0.n), InsightWords.time) })
        InsightList("Themes opened most", (k.top["h"] ?? []).compactMap { app.themeRow(($0.id, $0.n), times) })
        InsightList("Hebrew and Greek words studied most", (k.top["w"] ?? []).compactMap { app.wordRow(($0.id, $0.n), times) })
        Button { isOpen.toggle() } label: {
            HStack {
                Text("About the visits").font(.body.weight(.semibold)).foregroundStyle(Color.accentColor)
                Spacer(minLength: 0)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            }
        }
        .buttonStyle(RowStyle())
        .accessibilityValue(isOpen ? "open" : "closed")
        if isOpen {
            let inVisits = { (n: Int) in InsightWords.many(n, "visit") }
            InsightList("Countries", rows("g", k.n, inVisits) { InsightWords.country($0) })
            ForEach(InsightWords.kinds, id: \.kind) { x in InsightList(x.title, rows(x.kind, k.n, inVisits) { x.names[$0] }) }
            InsightList("Time of day, by each reader’s own clock", rows("o", k.n, inVisits) { Int($0).map(InsightWords.hour) })
        }
    }

    private func rows(_ kind: String, _ n: [String: Int], _ value: (Int) -> String, _ name: (String) -> String?) -> [InsightRow] {
        Tally(since: "", n: n).most(kind).compactMap { x in name(x.id).map { InsightRow(id: x.id, name: $0, n: x.n, value: value(x.n)) } }
    }
}

// MARK: Names that lead somewhere

private extension AppModel {
    func verseRow(_ x: (id: String, n: Int), _ value: (Int) -> String) -> InsightRow? {
        atlas.verse(osis: x.id).map { v in InsightRow(id: x.id, name: atlas.label(v), n: x.n, value: value(x.n)) { self.open(verse: v); if self.focus != v { self.tap(v) } } }
    }

    func chapterRow(_ x: (id: String, n: Int), _ value: (Int) -> String) -> InsightRow? {
        let p = x.id.split(separator: ".")
        guard p.count == 2, let b = atlas.books.firstIndex(where: { $0.osis == p[0] }), let c = Int(p[1]) else { return nil }
        let place = Place(book: b, chapter: c)
        guard atlas.isPlace(place) else { return nil }
        return InsightRow(id: x.id, name: atlas.title(place), n: x.n, value: value(x.n)) { self.open(found: place) }
    }

    func themeRow(_ x: (id: String, n: Int), _ value: (Int) -> String) -> InsightRow? {
        atlas.themes.first { $0.id == x.id }.map { InsightRow(id: x.id, name: $0.name, n: x.n, value: value(x.n)) }
    }

    func wordRow(_ x: (id: String, n: Int), _ value: (Int) -> String) -> InsightRow? {
        atlas.lemmas.key.firstIndex(of: x.id).map { InsightRow(id: x.id, name: atlas.lemmas.translit[$0], about: atlas.lemmas.gloss[$0], n: x.n, value: value(x.n)) }
    }
}

// MARK: The pieces

private struct Lead: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true).padding(.vertical, 8) }
}

private struct Hero: View {
    let value: String, about: String
    init(_ value: String, _ about: String) { (self.value, self.about) = (value, about) }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.largeTitle.weight(.semibold)).foregroundStyle(Color("Ink"))
            Text(about).font(.subheadline).foregroundStyle(Color("Muted"))
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private struct Figures: View {
    let all: [(value: String, name: String)]
    init(_ all: [(value: String, name: String)]) { self.all = all }
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType

    var body: some View {
        // Three beside each other have no room for very large words.
        let across = isLargeType ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        across {
            ForEach(all, id: \.name) { x in
                VStack(alignment: .leading, spacing: 2) {
                    Text(x.value).font(.title3.weight(.semibold)).foregroundStyle(Color("Ink")).lineLimit(1).minimumScaleFactor(0.7)
                    Text(x.name).font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color("Surface")))
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct InsightRow: Identifiable {
    let id: String
    let name: String
    /// Under the name, quieter.
    var about: String?
    let n: Int
    let value: String
    var go: (() -> Void)?
}

/// A list with the largest first: a name, the number and a thin bar.
private struct InsightList: View {
    let title: String, rows: [InsightRow], hasBars: Bool, short: Int
    @State private var isWhole = false
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType

    init(_ title: String, _ rows: [InsightRow], hasBars: Bool = true, short: Int = 5) {
        (self.title, self.rows, self.hasBars, self.short) = (title, rows, hasBars, short)
    }

    var body: some View {
        if !rows.isEmpty {
            // One more is not worth a key.
            let shown = isWhole || rows.count <= short + 1 ? rows : Array(rows.prefix(short))
            let top = max(rows.map(\.n).max() ?? 1, 1)
            VStack(alignment: .leading, spacing: 4) {
                Heading(title)
                ForEach(shown) { r in
                    if let go = r.go {
                        Button(action: go) { row(r, top) }.buttonStyle(RowStyle()).accessibilityElement(children: .combine)
                    } else {
                        row(r, top).frame(minHeight: 44).accessibilityElement(children: .combine)
                    }
                }
                if shown.count < rows.count {
                    Button("Show all \(rows.count)") { isWhole = true }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor).frame(minHeight: 44)
                }
            }
        }
    }

    private func row(_ r: InsightRow, _ top: Int) -> some View {
        let across = isLargeType ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return VStack(alignment: .leading, spacing: 5) {
            across {
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.name).foregroundStyle(r.go == nil ? Color("Ink") : Color("LinkBlue"))
                    if let about = r.about { Text(about).font(.footnote).foregroundStyle(Color("Muted")) }
                }
                .multilineTextAlignment(.leading)
                if !isLargeType { Spacer(minLength: 0) }
                Text(r.value).font(.footnote).monospacedDigit().foregroundStyle(Color("Muted")).multilineTextAlignment(isLargeType ? .leading : .trailing)
            }
            if hasBars, r.n > 0 {
                Capsule().fill(Color.accentColor).frame(height: 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .scaleEffect(x: max(0.01, Double(r.n) / Double(top)), anchor: .leading)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
    }
}

/// The last 30 days, one bar each. The line over them reads the day that was tapped.
private struct DayBars: View {
    let title: String
    let today: String
    let of: [String: Int]
    let say: (String, Int) -> String
    @State private var picked: Int?
    private static let count = 30

    var body: some View {
        let end = MineDays.date(today) ?? .now
        let days = (0..<Self.count).map { MineDays.name(end, ahead: $0 - Self.count + 1) }
        let n = days.map { of[$0] ?? 0 }, top = max(n.max() ?? 1, 1)
        let best = n.indices.reduce(n.count - 1) { n[$1] > n[$0] ? $1 : $0 }, at = picked ?? best
        VStack(alignment: .leading, spacing: 8) {
            Heading(title)
            Text("\(Text(InsightWords.day(days[at])).fontWeight(.semibold)) \(say(days[at], n[at]) + (picked == nil ? ", the busiest day" : ""))")
                .font(.subheadline).foregroundStyle(Color("Ink"))
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(days.indices, id: \.self) { i in
                    UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                        .fill(Color.accentColor.opacity(i == at ? 1 : 0.45))
                        .frame(height: n[i] > 0 ? max(3, 84 * Double(n[i]) / Double(top)) : 0)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 84, alignment: .bottom)
            .overlay(alignment: .bottom) { Color("Hairline").frame(height: 1).offset(y: 1) }
            .overlay {
                GeometryReader { g in
                    Color.clear.contentShape(Rectangle()).onTapGesture { p in
                        picked = min(max(Int(p.x / max(g.size.width, 1) * Double(Self.count)), 0), Self.count - 1)
                    }
                }
            }
            HStack {
                Text(InsightWords.day(days[0], short: true))
                Spacer()
                Text("Today")
            }
            .font(.caption).foregroundStyle(Color("Muted"))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(InsightWords.day(days[at])): \(say(days[at], n[at]))")
        .accessibilityAdjustableAction { way in picked = min(max(at + (way == .increment ? 1 : -1), 0), Self.count - 1) }
    }
}
