// The people a verse names, and a page for each: how often the Bible names them and
// where, their family, each a tap away, and the verses.

import SwiftUI

struct PeoplePage: View {
    let verse: Int
    let title: String
    @Environment(AppModel.self) private var app
    @State private var data: PeopleData?
    @State private var failed = false

    var body: some View {
        NotePage(verse: verse, title: title, source: data == nil ? nil : PeopleWords.source) {
            if let data {
                let here = data.at[verse] ?? []
                LeadPiece(PeopleWords.lead(app.atlas.label(verse)))
                if here.count == 1 {
                    HeadingPiece(data.people[here[0]].name)
                    PersonView(person: data.people[here[0]], index: here[0], verse: verse, data: data)
                } else {
                    ForEach(here, id: \.self) { row($0, data.people[$0]) }
                }
                PeopleHow()
            } else {
                WaitingPiece(failed: failed)
            }
        }
        .task {
            data = await PeopleNote.data.get(app.atlas)
            failed = data == nil
        }
    }

    private func row(_ i: Int, _ p: PeopleData.Person) -> some View {
        NavigationLink(value: VerseStep.person(i)) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(.title3.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                    Text(p.count).font(.subheadline).foregroundStyle(Color("Muted"))
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true)
            }
            .noteCard()
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Their family, and the other verses")
    }
}

/// One person, met in a verse or in a family.
struct PersonPage: View {
    let index: Int
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var data: PeopleData?

    var body: some View {
        NotePage(verse: verse, title: data?.people[index].name ?? " ", source: PeopleWords.source) {
            if let data {
                PersonView(person: data.people[index], index: index, verse: verse, data: data)
                PeopleHow()
            }
        }
        .task { data = await PeopleNote.data.get(app.atlas) }
    }
}

private struct PersonView: View {
    let person: PeopleData.Person
    let index: Int
    let verse: Int
    let data: PeopleData

    var body: some View {
        let others = person.others(than: verse)
        Text(person.count).foregroundStyle(Color("Muted"))
        if person.verses.count > 1 { PersonStrip(verses: person.verses) }
        if !person.kin.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(person.kin, id: \.name) { kin in
                    FactPiece(name: kin.name) {
                        Flow(spacing: 8) {
                            ForEach(kin.people, id: \.self) { j in
                                NavigationLink(value: VerseStep.person(j)) {
                                    Text(data.people[j].name)
                                        .font(.subheadline.weight(.medium)).foregroundStyle(Color("Ink"))
                                        .multilineTextAlignment(.leading)
                                        .padding(.horizontal, 14).padding(.vertical, 6)
                                        .frame(minHeight: 44)
                                        .background(RoundedRectangle(cornerRadius: 22).fill(Color("AccentSoft")))
                                        .contentShape(RoundedRectangle(cornerRadius: 22))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                ForEach(person.said, id: \.verse) { PersonSaid(said: $0) }
            }
            .noteCard()
        }
        ForEach(others.first, id: \.self) { VersePiece($0) }
        if !others.rest.isEmpty {
            NavigationLink(person.every(others.rest.count.formatted(.number.locale(Locale(identifier: "en_US")))), value: VerseStep.people(index)).buttonStyle(PieceKey())
        }
    }
}

/// What the Bible itself says of a tie in the family above. A tap opens the verse.
private struct PersonSaid: View {
    let said: PeopleData.Said
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(verse: said.verse) } label: {
            (Text(app.atlas.label(said.verse)).foregroundStyle(Color("LinkBlue")) + Text(" \(said.line)").foregroundStyle(Color("Ink")))
                .font(.subheadline)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens it on the page")
    }
}

/// Where in the Bible a person is named, from Genesis to Revelation: on the site their verses are marked on the map.
private struct PersonStrip: View {
    let verses: [Int]
    @Environment(AppModel.self) private var app

    var body: some View {
        let a = app.atlas, n = CGFloat(a.n)
        let half = CGFloat(a.books.first { !$0.isOldTestament }?.start ?? 0) / n
        VStack(spacing: 4) {
            Canvas { c, size in
                c.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6), with: .color(Color("SurfaceRaised")))
                c.fill(Path(CGRect(x: half * size.width, y: 0, width: 1, height: size.height)), with: .color(Color("Muted").opacity(0.5)))
                var ticks = Path()
                for v in verses { ticks.addRect(CGRect(x: CGFloat(v) / n * (size.width - 1.5), y: 5, width: 1.5, height: size.height - 10)) }
                c.fill(ticks, with: .color(Color.accentColor))
            }
            .frame(height: 34)
            HStack {
                Text("Genesis")
                Spacer()
                Text("Revelation")
            }
            .font(.caption).foregroundStyle(Color("Muted"))
        }
        // It runs as the books do, whatever the phone's language.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(a))
    }

    private func spoken(_ a: Atlas) -> String {
        var by: [Int: Int] = [:]
        for v in verses { by[Int(a.verseBook[v]), default: 0] += 1 }
        let most = by.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(3).map { "\(a.books[$0.key].name), \($0.value)" }
        return "Named most in \(most.joined(separator: "; "))"
    }
}

/// Every verse that names a person, in the Bible's order.
struct PersonVerses: View {
    let index: Int
    @Environment(AppModel.self) private var app
    @State private var person: PeopleData.Person?

    var body: some View {
        PassageList(ready: person != nil) {
            if let person {
                Text(person.name).font(.title.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
                    .accessibilityAddTraits(.isHeader)
                Text(person.count).foregroundStyle(Color("Muted")).padding(.top, 4).padding(.bottom, 10)
                ForEach(person.verses, id: \.self) { PassageRow(verse: $0) }
            }
        }
        .task { person = await PeopleNote.data.get(app.atlas)?.people[index] }
    }
}

/// At Deep, how a person comes to be listed.
private struct PeopleHow: View {
    @PageDepth private var depth
    @Environment(AppModel.self) private var app
    @State private var about = false

    var body: some View {
        if depth >= .deep {
            VStack(alignment: .leading, spacing: 0) {
                HintPiece(PeopleWords.how)
                QuietKey(PeopleWords.about) { about = true }
            }
            .sheet(isPresented: $about) { WriterBookPage(shelf: "theographic", title: "About this source") }
        }
    }
}
