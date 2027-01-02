// Learning a verse by heart, in the site's own steps: it is read in full, then a few of
// its words are hidden, then more, until all are. The reader says it out loud and taps a
// blank to peek. The iPhone can read it out a phrase at a time (ReadToMe) and hear it said
// (SayIt), only when asked. Nothing is graded: the reader says whether they had it, and
// that decides the day it comes back (MineStore.said).
//
// Several verses in a row can be learned as one (Passage). They are all on the page
// together, words are hidden across all of them, and they come back as one.

import SwiftUI

struct PracticePage: View {
    /// The one being practiced, and those waiting after it.
    @State private var passages: [Passage]
    /// More verses are being added to it, or some taken away.
    @State private var choosing = false
    /// The choosing is over, and VoiceOver is to be brought to what came.
    @State private var hasChosen = false
    @Environment(\.dismiss) private var dismiss

    init(passages: [Passage]) { _passages = State(initialValue: passages) }

    var body: some View {
        if let p = passages.first {
            if choosing {
                ChoosePassage(now: p) { chosen in
                    if let chosen { passages[0] = chosen }
                    choosing = false
                    hasChosen = true
                }
            } else {
                Practice(passage: p, next: passages.dropFirst().first, isBack: hasChosen) { if passages.count > 1 { passages.removeFirst() } else { dismiss() } } choose: { choosing = true }.id(p)
            }
        }
    }
}

private struct Practice: View {
    let passage: Passage
    let next: Passage?
    /// Come back to from choosing its verses.
    let isBack: Bool
    /// On to the next one, or away.
    let done: () -> Void
    let choose: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.verticalSizeClass) private var height
    @State private var cut: ByHeart?
    /// The words each round hides.
    @State private var steps: [Set<Int>] = [[]]
    @State private var round = 0
    /// Nothing was hidden or said yet, so the verses may still be chosen.
    @State private var isFresh = true
    @State private var peeked: Set<Int> = []
    @State private var checking = false
    /// When the question came.
    @State private var asked = Date.distantPast
    @State private var back: (day: String, had: Bool)?
    @State private var spot = ScrollPosition(edge: .top)
    @AccessibilityFocusState private var said: Bool
    @State private var reader = ReadToMe()
    @State private var sayer = SayIt()
    @State private var opening: Task<Void, Never>?

    private var mine: MineStore { app.mine }
    private var id: String { app.atlas.osis(passage) }

    var body: some View {
        let last = steps.count - 1, now = min(round, last)
        let hidden = checking || back != nil ? [] : steps[now]
        let marks = back == nil ? sayer.missed : []
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !isAloud { StatusLine(sign: sign, say: say(now, last)).accessibilityFocused($said) }
                if sayer.trouble == .notAllowed, !checking, let settings = URL(string: UIApplication.openSettingsURLString) {
                    SwiftUI.Link("Open Settings", destination: settings).font(.body.weight(.semibold)).frame(minHeight: 44)
                }
                if let cut {
                    HeartVerse(cut: cut, hidden: hidden, peeked: peeked, reading: reader.words, heard: back == nil ? sayer.heard : [], missed: marks) { w in
                        if peeked.remove(w) == nil { peeked.insert(w) }
                    }
                    Text("Berean Standard Bible").font(.footnote).foregroundStyle(Color("Muted"))
                    if isFresh, !isAloud, !checking, back == nil, next == nil {
                        Button(passage.span > 1 ? "Change the verses" : "Add more verses", systemImage: "plus", action: choose)
                            .labelStyle(QuietLabel(hasSign: passage.span == 1))
                    }
                }
                if !mine.keeps { WhereKept() }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($spot)
        .keepsInSight(at)
        // While the verse moves along under it, what to do stays.
        .safeAreaInset(edge: .top, spacing: 0) { if isAloud { StatusLine(sign: sign, say: say(now, last)).pinned() } }
        // Said from memory to its end: only the question is left. Heard nothing, it is still theirs to say.
        .onChange(of: sayer.doing) { _, d in ended(d, now, last) }
        // Felt when the iPhone begins to listen, since a word said before that is lost.
        .sensoryFeedback(.impact, trigger: isListening) { _, now in now }
        .onChange(of: reader.doing) { _, d in
            if d == .done || d == .paused { tell(say(now, last)) }
            if d == .done || d == .nothing { spot.scrollTo(edge: .top) }
        }
        .sensoryFeedback(.impact, trigger: reader.doing) { _, d in d == .yourTurn }
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                if last > 0 { dots(now, steps.count) }
                let all = height == .compact ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 8))
                all { keys(now, last) }
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(Color("Page"))
            // A long verse fades where more of it follows.
            .overlay(alignment: .top) {
                LinearGradient(colors: [Color("Page").opacity(0), Color("Page")], startPoint: .top, endPoint: .bottom).frame(height: 24).offset(y: -24).allowsHitTesting(false)
            }
            // They come with the verse, not before it.
            .opacity(cut == nil ? 0 : 1)
            .accessibilityHidden(cut == nil)
        }
        .onDisappear {
            opening?.cancel()
            reader.stop()
            sayer.clear()
        }
        .navigationTitle(app.atlas.label(passage))
        .navigationBarTitleDisplayMode(.inline)
        .presentationDragIndicator(.visible)
        .task {
            // Without its lines a poem is still its words.
            let made = await ByHeart.load(passage, app.atlas)
            steps = made.hiding(verse: passage.verse)
            // What has come back starts with every word hidden.
            round = (mine.kept.learning[id]?.step ?? 0) > 0 ? .max : 0
            cut = made
            if isBack { said = true }
        }
    }

    private func ended(_ d: SayIt.Doing, _ now: Int, _ last: Int) {
        if d == .done, now == last, !checking, back == nil { check() } else if d == .done || sayer.trouble != nil || sayer.wasCut {
            tell(say(now, last))
            // The verse had moved along, and what to do stands over it.
            spot.scrollTo(edge: .top)
        }
    }

    /// From the first moment to the last, whispers and all.
    private var isListening: Bool { sayer.doing == .listening || sayer.doing == .whispering }

    /// For VoiceOver. "Your turn" is felt and not said, or it would talk over the reader.
    private func tell(_ words: String) { AccessibilityNotification.Announcement(words).post() }

    /// The word that is read, or was said last.
    private var at: Int? {
        if let words = reader.words { return words.lowerBound }
        return sayer.isOn && sayer.reached >= 0 ? sayer.reached : nil
    }

    private var isAloud: Bool { reader.isOn || sayer.isOn }

    /// What the phone is doing, when it reads or listens.
    private var sign: String? {
        switch reader.doing {
        case .reading: return "speaker.wave.2.fill"
        case .yourTurn: return "person.wave.2.fill"
        case .nothing, .paused, .done: break
        }
        switch sayer.doing {
        case .listening: return "mic.fill"
        case .whispering: return "speaker.wave.1.fill"
        case .nothing, .opening, .finishing, .done: return nil
        }
    }

    private func say(_ now: Int, _ last: Int) -> String {
        if let back {
            let whole = mine.kept.cover(of: id).flatMap { app.atlas.passage(named: $0) }
            return "\(back.had ? "Well done." : "That is all right. It takes time.") It comes back \(whole.map { "as part of \(app.atlas.label($0))" } ?? MineDays.words(back.day, today: mine.today))."
        }
        switch reader.doing {
        case .reading: return "Listen."
        case .yourTurn: return "Now you say it."
        case .paused: return reader.isBusy ? "The iPhone cannot read out loud right now. Something else has its sound." : "Paused."
        case .done where now == 0 && !checking: return "Hear it again, or hide a few words."
        case .nothing, .done: break
        }
        switch sayer.doing {
        case .opening: return Self.gettingReady
        case .finishing: return "One moment."
        case .listening, .whispering: return now == last ? "Say it out loud. Pause, and the next word is whispered." : "Say it out loud, the hidden words too."
        case .done: return result + (checking ? " Did you have it?" : "")
        case .nothing: break
        }
        if checking { return "Did you have it?" }
        if sayer.wasCut { return "The iPhone stopped listening. Say it again when you are ready." }
        switch sayer.trouble {
        case .notAllowed: return "To hear you, Bible Atlas needs the microphone. What you say stays on this iPhone. You can go on without it."
        case .busy: return "The microphone is in use. You can go on without it."
        case .notReady: return "The iPhone could not get what it needs to hear you. It needs a connection the first time. You can go on without it."
        case nil: break
        }
        if now == 0 { return "Read it out loud, once or twice." }
        return now == last ? "Now all of it, out loud. Tap a blank if you are stuck." : "Say it out loud. Tap a blank to see the word."
    }

    private static let gettingReady = "Getting ready to listen. The first time can take a minute."

    /// What the phone heard, never as a grade.
    private var result: String {
        if sayer.heard.isEmpty { return "The iPhone did not hear any of it. It is not always right." }
        let missed = sayer.missed.count, helped = sayer.helped.count
        let whispered = helped == 0 ? "" : helped == 1 ? " It whispered 1." : " It whispered \(helped)."
        if missed == 0 { return (helped == 0 ? "The iPhone heard every word." : "The iPhone heard the rest.\(whispered)") }
        return "The iPhone did not hear the \(missed == 1 ? "underlined word" : "\(missed) underlined words").\(whispered) It can mishear, so you decide."
    }

    private func dots(_ now: Int, _ count: Int) -> some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                Circle().strokeBorder(Color.accentColor).background { if i <= now { Circle().fill(Color.accentColor) } }.frame(width: 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(now + 1) of \(count)")
    }

    @ViewBuilder private func keys(_ now: Int, _ last: Int) -> some View {
        if back != nil {
            main(next.map { "Next: \(app.atlas.label($0))" } ?? "Done", done)
            second("Practice again") {
                back = nil
                checking = false
                sayer.clear()
                to(0)
            }
        } else if reader.isOn {
            if reader.doing == .paused { main("Go on") { reader.goOn() } } else { main("Next phrase") { reader.next() } }
            second("Stop") { reader.stop() }
        } else if sayer.isOn {
            main("I said it") {
                sayer.finish()
                // Said before it listened. Otherwise the question comes with the last words.
                if now == last, !sayer.isOn { check() }
            }
            .disabled(sayer.doing == .finishing)
            second("Stop") { sayer.clear() }
        } else if checking {
            main("I had it") { finish(true) }
            second("Not yet") { finish(false) }
        } else {
            if now == last {
                main("Check it") { check() }
            } else {
                main(now == 0 ? "Hide a few words" : now == last - 1 ? "Hide them all" : "Hide more words") {
                    // The first blanks are where learning begins, so just looking keeps nothing.
                    mine.startLearning(id)
                    to(now + 1)
                }
            }
            if now == 0 {
                second("Hear it", "speaker.wave.2") { hear() }
            } else {
                HStack(spacing: 10) {
                    second(Aloud.canHear ? "Show more" : "Show more words") { to(now - 1) }.accessibilityLabel("Show more words")
                    if Aloud.canHear { second("Say it", "mic") { listen(now == last) } }
                }
            }
        }
    }

    private func main(_ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(name).frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
    }

    private func second(_ name: String, _ sign: String? = nil, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 8) {
                if let sign { Image(systemName: sign).accessibilityHidden(true) }
                Text(name)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(BigKey())
    }

    private func hear() {
        sayer.clear()
        opening?.cancel()
        opening = Task {
            let v = await ReadToMe.Verse.load(passage, app.atlas)
            if !Task.isCancelled { reader.start([v], whole: false) }
        }
    }

    private func listen(_ whispers: Bool) {
        guard let cut else { return }
        isFresh = false
        opening?.cancel()
        reader.stop()
        peeked = []
        // The microphone must not hear VoiceOver.
        sayer.start(cut, whispers: whispers) {
            if UIAccessibility.isVoiceOverRunning { await Self.sayOut(Self.gettingReady + " Begin when you feel a tap.") }
        }
        spot.scrollTo(edge: .top)
    }

    /// VoiceOver says this. Returns when it has.
    private static func sayOut(_ words: String) async {
        let ends = NotificationCenter.default.notifications(named: UIAccessibility.announcementDidFinishNotification).map { _ in true }
        let said = Task<Void, Never> { for await _ in ends { return } }
        let limit = Task {
            try? await Task.sleep(for: .seconds(8))
            said.cancel()
        }
        await Task.yield()
        UIAccessibility.post(notification: .announcement, argument: NSAttributedString(string: words, attributes: [NSAttributedString.Key.accessibilitySpeechAnnouncementPriority: UIAccessibilityPriority.high]))
        await said.value
        limit.cancel()
    }

    /// The whole verse again, with what was not heard marked, and the question.
    private func check() {
        isFresh = false
        checking = true
        asked = Date()
        toTheTop()
    }

    private func to(_ r: Int) {
        isFresh = false
        opening?.cancel()
        reader.stop()
        sayer.clear()
        withAnimation(still ? nil : .easeInOut(duration: 0.2)) {
            round = r
            peeked = []
        }
        toTheTop()
    }

    /// What to do next is said over the verse, which may be longer than the screen.
    private func toTheTop() {
        spot.scrollTo(edge: .top)
        said = true
    }

    private func finish(_ had: Bool) {
        // A second tap on the key that stood here a moment ago is no answer.
        guard Date().timeIntervalSince(asked) > 0.7 else { return }
        mine.startLearning(id)
        back = (mine.said(id, byHeart: had), had)
        toTheTop()
    }
}

private struct QuietLabel: LabelStyle {
    let hasSign: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            if hasSign { configuration.icon.font(.footnote.weight(.semibold)).accessibilityHidden(true) }
            configuration.title.multilineTextAlignment(.leading)
        }
        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor).frame(minHeight: 44).contentShape(Rectangle())
    }
}

/// What to do now, over the verse.
struct StatusLine: View {
    let sign: String?
    let say: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let sign { Image(systemName: sign).foregroundStyle(Color.accentColor).accessibilityHidden(true) }
            Text(say).fixedSize(horizontal: false, vertical: true)
        }
        .font(.body).foregroundStyle(Color("Muted"))
        .accessibilityElement(children: .combine)
    }

    /// Where it stood in the page, but staying there.
    func pinned() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            .background(Color("Page"))
    }
}

/// In a long verse or large text, the word they are at is brought into sight.
private struct KeepsInSight: ViewModifier {
    let word: Int?
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        ScrollViewReader { to in
            content.onChange(of: word) { _, w in
                if let w { withAnimation(still ? nil : .easeInOut(duration: 0.3)) { to.scrollTo(HeartVerse.Spot(word: w), anchor: UnitPoint(x: 0, y: 0.3)) } }
            }
        }
    }
}

extension View {
    func keepsInSight(_ word: Int?) -> some View { modifier(KeepsInSight(word: word)) }
}

/// The verse, with some of its words gone. A hidden word keeps its place and its length;
/// only its letters are gone, and a tap shows it. Several verses stand under one another,
/// each with its number.
struct HeartVerse: View {
    let cut: ByHeart
    let hidden: Set<Int>
    let peeked: Set<Int>
    /// The words being read out, or to be said now.
    var reading: Range<Int>?
    var heard: Set<Int> = []
    /// Said to the phone and not heard by it.
    var missed: Set<Int> = []
    let peek: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(cut.parts.indices, id: \.self) { i in
                let part = cut.parts[i], own = { (all: Set<Int>) in cut.parts.count == 1 ? all : all.filter(part.words.contains) }
                HeartPart(number: part.number, lines: Array(cut.lines[part.lines]), hidden: own(hidden), peeked: own(peeked), isReading: reading != nil, reading: reading?.clamped(to: part.words) ?? 0..<0, heard: own(heard), missed: own(missed), peek: peek)
                    // A word heard in one verse does not draw the others again.
                    .equatable()
            }
        }
    }

    /// Where a word stands, to scroll to it.
    struct Spot: Hashable { let word: Int }
}

/// One verse of it.
struct HeartPart: View, Equatable {
    let number: Int?
    let lines: [ByHeart.Line]
    let hidden: Set<Int>, peeked: Set<Int>
    let isReading: Bool, reading: Range<Int>
    let heard: Set<Int>, missed: Set<Int>
    let peek: (Int) -> Void
    @ScaledMetric(relativeTo: .body) private var step: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var space: CGFloat = 5.5

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.number == b.number && a.hidden == b.hidden && a.peeked == b.peeked && a.isReading == b.isReading && a.reading == b.reading && a.heard == b.heard && a.missed == b.missed && a.lines == b.lines
    }

    var body: some View {
        let first = lines.firstIndex { !$0.isTitle }
        VStack(alignment: .leading, spacing: 8) {
            ForEach(lines.indices, id: \.self) { i in
                let line = lines[i]
                if line.isTitle {
                    Text(line.pieces.map(\.text).joined()).italic().scripture(scale: 0.85).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
                } else {
                    RunsOn(space: space) {
                        if i == first, let number { Text("\(number)").font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted")).accessibilityHidden(true) }
                        ForEach(Self.runs(line)) { r in run(r).id(r.pieces.lazy.compactMap(\.word).first.map(HeartVerse.Spot.init) ?? HeartVerse.Spot(word: -1 - r.id)) }
                    }
                    .padding(.leading, line.isIndented ? step : 0)
                }
            }
        }
        // Read as a whole first; then each blank is a key of its own, where it stands.
        .background { Color.clear.accessibilityElement().accessibilityLabel(spoken).accessibilitySortPriority(1) }
        .accessibilityElement(children: .contain)
    }

    /// What stands between two spaces: a word and the marks on it, never parted at a line's end.
    struct Run: Identifiable {
        let id: Int
        var pieces: [ByHeart.Piece]
    }

    static func runs(_ line: ByHeart.Line) -> [Run] {
        var out = [Run(id: 0, pieces: [])]
        for p in line.pieces {
            guard p.word == nil else {
                out[out.count - 1].pieces.append(p)
                continue
            }
            for (i, part) in p.text.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
                if i > 0 { out.append(Run(id: out.count, pieces: [])) }
                if !part.isEmpty { out[out.count - 1].pieces.append(.init(text: String(part), word: nil)) }
            }
        }
        return out.filter { !$0.pieces.isEmpty }
    }

    private func run(_ r: Run) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(r.pieces.indices, id: \.self) { i in
                let p = r.pieces[i]
                if let w = p.word, hidden.contains(w), !heard.contains(w) { blank(p.text, w) } else { shown(p.text, p.word) }
            }
        }
        // Half the space on each side, so that a phrase is lit in one piece.
        .background { if r.pieces.contains(where: { $0.word.map { reading.contains($0) } ?? false }) { Rectangle().fill(Color("AccentSoft")).padding(.horizontal, -space / 2) } }
    }

    private func shown(_ text: String, _ w: Int?) -> some View {
        let isRead = w.map { reading.contains($0) } ?? false, isHeard = w.map(heard.contains) ?? false, isMissed = w.map(missed.contains) ?? false
        return Text(text).scripture(scale: 1.1)
            .foregroundStyle(isHeard ? Color.accentColor : isReading && !isRead ? Color("Muted") : Color("Ink"))
            .overlay(alignment: .bottom) { if isMissed { Rectangle().fill(Color("Ink")).frame(height: 2) } }
            .accessibilityHidden(true)
    }

    private func blank(_ text: String, _ w: Int) -> some View {
        let seen = peeked.contains(w)
        return Button { peek(w) } label: {
            Text(text).scripture(scale: 1.1)
                .foregroundStyle(seen ? Color.accentColor : .clear)
                .background { if !seen { RoundedRectangle(cornerRadius: 3).fill(Color("AccentSoft")) } }
                .overlay(alignment: .bottom) { Rectangle().fill(seen ? Color.accentColor : Color("Muted")).frame(height: 2) }
                // A short word is a small thing to hit.
                .contentShape(Rectangle().inset(by: -5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(seen ? text : name(w))
        .accessibilityHint(seen ? "Hides it again" : "Shows it")
    }

    private func isBlank(_ p: ByHeart.Piece) -> Bool { p.word.map { hidden.contains($0) && !peeked.contains($0) && !heard.contains($0) } ?? false }

    private var spoken: String {
        let verse = lines.map { $0.pieces.map { isBlank($0) ? "blank" : $0.text }.joined() }.joined(separator: " ")
        let named = number.map { "Verse \($0). \(verse)" } ?? verse
        let lost = lines.flatMap(\.pieces).filter { $0.word.map(missed.contains) ?? false }.map(\.text)
        return lost.isEmpty ? named : "\(named) Not heard: \(lost.joined(separator: ", "))."
    }

    /// A blank by the word before it.
    private func name(_ w: Int) -> String {
        let before = lines.flatMap(\.pieces).last { $0.word.map { $0 < w } == true && !isBlank($0) }
        return before.map { "Hidden word, after \($0.text)" } ?? "Hidden word"
    }
}

/// Words side by side, a space apart, that run on to the next line as they do in a book.
private struct RunsOn: Layout {
    let space: CGFloat

    private func place(_ width: CGFloat, _ subviews: Subviews, _ put: (Int, CGPoint, CGSize) -> Void) -> CGSize {
        var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0, wide: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let size = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
            // It is given the width it asked for, rounded to the screen's dots: that is no reason to break a line that fit.
            if x > 0, x + size.width > width + 1 {
                x = 0
                y += tall + space * 1.8
                tall = 0
            }
            put(i, CGPoint(x: x, y: y), size)
            x += size.width + space
            wide = max(wide, x - space)
            tall = max(tall, size.height)
        }
        return CGSize(width: min(wide, width), height: y + tall)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(proposal.width ?? .infinity, subviews) { _, _, _ in }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = place(bounds.width, subviews) { i, p, size in subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: ProposedViewSize(size)) }
    }
}
