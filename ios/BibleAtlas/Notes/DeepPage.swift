// A page of the Deep level, drawn from its parts (DeepParts.swift).

import SwiftUI

/// What the reader has opened and lit on a page.
@MainActor @Observable final class DeepState {
    /// The folds that are open.
    private(set) var open: Set<String>
    /// The pair that is lit, by note.
    var lit: [String: Int] = [:]
    /// The part of a scene that is lit.
    var part: String?
    /// A note further down that the page is to go to.
    var goal: String?

    /// Which writers the reader opened stays on this phone, as on the site.
    private static let key = "atlas.figures.open"
    private static let most = 200
    init() { open = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? []) }

    func toggle(_ f: DeepFold) {
        let on = open.remove(f.id) == nil
        if on { open.insert(f.id) }
        guard f.id.contains(":") else { return }
        var kept = (UserDefaults.standard.stringArray(forKey: Self.key) ?? []).filter { $0 != f.id }
        if on { kept.append(f.id) }
        UserDefaults.standard.set(Array(kept.suffix(Self.most)), forKey: Self.key)
    }
}

struct DeepPage: View {
    private let verse: Int?, chapter: Place?
    private let title: String
    private let load: (Atlas) async throws -> DeepPlan
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var plan: DeepPlan?
    @State private var failed = false
    @State private var own = DeepState()
    /// The same, there again when the page is gone back to.
    @Stays("state") private var kept: DeepState? = nil
    @State private var work: Work?
    @AccessibilityFocusState private var head: String?

    private var state: DeepState { kept ?? own }

    private struct Work: Identifiable { let id: String }

    init(verse: Int, title: String, load: @escaping (Atlas) async throws -> DeepPlan) {
        (self.verse, chapter, self.title, self.load) = (verse, nil, title, load)
    }

    init(chapter: Place, title: String, load: @escaping (Atlas) async throws -> DeepPlan) {
        (verse, self.chapter, self.title, self.load) = (nil, chapter, title, load)
    }

    var body: some View {
        let first = verse ?? chapter.map { app.atlas.verses(in: $0).lowerBound } ?? 0
        ScrollViewReader { scroll in
            NotePage(verse: first, title: title, chapter: chapter, source: plan?.source) {
                if let plan {
                    if let c = plan.closed {
                        AfterNotice(line: c.line, button: c.button) { DeepBlocks(plan.blocks) }
                    } else {
                        DeepBlocks(plan.blocks)
                    }
                } else if failed {
                    Text("This could not be opened.").foregroundStyle(Color("Ink"))
                    Button { Task { await read() } } label: { Text("Try again").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
                } else {
                    Color.clear.frame(height: 160).accessibilityLabel("Loading")
                }
            }
            .onChange(of: state.goal) {
                guard let id = state.goal else { return }
                state.goal = nil
                withAnimation(still ? nil : .snappy) { scroll.scrollTo(id, anchor: .top) }
                head = id
            }
        }
        .environment(state)
        .environment(\.deepHead, $head)
        .environment(\.openURL, OpenURLAction(handler: opened))
        .sheet(item: $work) { WriterBookPage(shelf: $0.id, title: "About this source") }
        .onAppear { if kept == nil { kept = own } }
        .task { if plan == nil { await read() } }
    }

    private func read() async {
        failed = false
        do { plan = try await load(app.atlas) } catch { failed = !(error is CancellationError) }
    }

    /// A tap on words that lead somewhere.
    private func opened(_ url: URL) -> OpenURLAction.Result {
        if let v = WriterText.verse(url) {
            app.open(verse: v)
            return .handled
        }
        let rest = String(url.absoluteString.drop { $0 != ":" }.dropFirst())
        switch url.scheme {
        case DeepLink.work: work = Work(id: rest)
        case DeepLink.writer:
            if let v = verse, let w = Int(rest) { app.stays[v, default: .init()].writer = w }
            app.go(.writers)
        case DeepLink.pair:
            let p = rest.split(separator: "/", maxSplits: 1)
            guard p.count == 2, let k = Int(p[0]) else { return .discarded }
            let id = String(p[1])
            withAnimation(still ? nil : .easeOut(duration: 0.15)) { state.lit[id] = state.lit[id] == k ? nil : k }
        default: return .systemAction
        }
        return .handled
    }
}

/// The addresses words carry inside a page.
enum DeepLink {
    static let work = "atlasshelf", writer = "atlaswriter", pair = "atlaspair"
}

private extension EnvironmentValues {
    @Entry var deepHead: AccessibilityFocusState<String?>.Binding?
}

struct DeepBlocks: View {
    let blocks: [DeepBlock]
    init(_ blocks: [DeepBlock]) { self.blocks = blocks }
    var body: some View {
        ForEach(blocks.indices, id: \.self) { DeepPart(block: blocks[$0], isFirst: $0 == 0) }
    }
}

// MARK: Words

private struct DeepWords: View {
    let runs: [DeepRun]
    let style: DeepStyle
    /// The note whose pairs these are, and the one that is lit.
    var lights = "", lit: Int?

    private var unsure: [String] { runs.compactMap { if case .unsure(let s) = $0 { s } else { nil } } }

    var body: some View {
        let text = Text(set).tint(Color("LinkBlue")).fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(Text(aloud))
            .frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .leading, spacing: 6) {
            switch style {
            case .lead: text.font(.body).lineSpacing(4).foregroundStyle(Color("Ink"))
            case .title: HeadingPiece(plain)
            case .small: text.font(.subheadline.weight(.semibold)).foregroundStyle(Color("Muted")).padding(.top, 10).accessibilityAddTraits(.isHeader)
            case .name: text.font(.body).foregroundStyle(Color("Ink"))
            case .body, .ref: text.font(.body).lineSpacing(2).foregroundStyle(Color("Ink"))
            case .scripture: text.scripture(scale: 0.9).foregroundStyle(Color("Ink"))
            case .quote:
                text.scripture(scale: 0.85).foregroundStyle(Color("Ink"))
                    .padding(.leading, 14)
                    .overlay(alignment: .leading) { Capsule().fill(DeepColor.ink.opacity(0.5)).frame(width: 3) }
            case .credit: text.font(.footnote).foregroundStyle(Color("Muted"))
            }
            ForEach(unsure, id: \.self) { UnsurePiece($0) }
        }
    }

    private var plain: String { runs.map { if case .words(let s) = $0 { s } else { "" } }.joined() }

    private var set: AttributedString {
        runs.reduce(into: AttributedString()) { out, r in
            func piece(_ s: String, _ change: (inout AttributedString) -> Void = { _ in }) {
                var p = AttributedString(s)
                change(&p)
                out += p
            }
            func link(_ s: String, _ url: String) {
                piece(s) {
                    $0.link = URL(string: url)
                    $0.underlineStyle = .single
                }
            }
            switch r {
            case .words(let s): piece(s) { if style == .name { $0.inlinePresentationIntent = .stronglyEmphasized } }
            case .strong(let s): piece(s) { $0.inlinePresentationIntent = .stronglyEmphasized }
            case .mark(let s):
                piece(s) {
                    $0.backgroundColor = DeepColor.tint
                    $0.underlineStyle = Text.LineStyle(pattern: .solid, color: DeepColor.ink)
                }
            case .pair(let s, let k, let answers):
                let on = lit == k, url = URL(string: "\(DeepLink.pair):\(k)/\(lights)")
                piece(s) {
                    $0.link = url
                    $0.foregroundColor = Color("Ink")
                    $0.underlineStyle = Text.LineStyle(pattern: on ? .solid : .dot, color: DeepColor.ink)
                    if on { $0.backgroundColor = DeepColor.tint }
                }
                piece(DeepRun.letter(k, answers: answers)) {
                    $0.link = url
                    $0.font = .caption2.weight(.bold)
                    $0.baselineOffset = 7
                    $0.foregroundColor = DeepColor.ink
                }
            case .quiet(let s):
                piece(out.characters.isEmpty ? s : " \(s)") {
                    $0.foregroundColor = Color("Muted")
                    if style != .credit { $0.font = .subheadline }
                }
            case .unsure: break
            case .verse(let v, let s): link(s, "atlasverse:\(v)")
            case .page(let s, let url): link(s, url)
            case .work(let s, let shelf): link(s, "\(DeepLink.work):\(shelf)")
            case .writer(let s, let w): link(s, "\(DeepLink.writer):\(w)")
            }
        }
    }

    /// The letters say which word answers which; aloud, words do.
    private var aloud: AttributedString {
        guard runs.contains(where: { if case .pair = $0 { true } else { false } }) else { return set }
        return AttributedString(runs.map { r in
            switch r {
            case .pair(let s, let k, let answers): "\(s), \(answers ? "answers" : "answered by") the word marked \(DeepRun.letter(k, answers: !answers)),"
            case .words(let s), .strong(let s), .mark(let s), .quiet(let s), .unsure(let s), .verse(_, let s), .page(let s, _), .work(let s, _), .writer(let s, _): s
            }
        }.joined())
    }
}

/// A verse's name as a key to it.
private struct DeepRef: View {
    let verse: Int, name: String
    @Environment(AppModel.self) private var app
    var body: some View {
        Button { app.open(verse: verse) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(Color("LinkBlue"))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens it on the page")
    }
}

/// A word of the original with its English: a way to its page.
private struct DeepTile: View {
    let word: DeepWord, old: Bool

    var body: some View {
        if let r = word.root {
            NavigationLink(value: VerseStep.word(r)) { face(true) }.buttonStyle(.plain).accessibilityElement(children: .combine)
        } else {
            face(false).accessibilityElement(children: .combine)
        }
    }

    private func face(_ leads: Bool) -> some View {
        VStack(spacing: 2) {
            Text(OriginalWords.script(word.text)).font(old ? .title2 : .title3).fontDesign(.serif).foregroundStyle(Color("Ink"))
            if !word.english.isEmpty { Text(word.english).font(.footnote).foregroundStyle(Color("Ink")) }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minWidth: 56, minHeight: 44)
        .background { if leads { RoundedRectangle(cornerRadius: 12).fill(Color("SurfaceRaised")) } }
        .overlay { if leads { RoundedRectangle(cornerRadius: 12).strokeBorder(Color("Hairline")) } }
        .contentShape(Rectangle())
    }
}

// MARK: One part

private struct DeepPart: View {
    let block: DeepBlock
    let isFirst: Bool
    @Environment(AppModel.self) private var app
    @Environment(DeepState.self) private var state
    @Environment(\.deepHead) private var focus
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        switch block {
        case .jump(let names):
            Flow(spacing: 8) {
                ForEach(names.indices, id: \.self) { i in
                    Button(names[i].name) { state.goal = names[i].id }.buttonStyle(DeepChip()).accessibilityHint("Goes to it on this page")
                }
            }
        case .head(let name, let quiet, let unsure, let id): head(name, quiet, unsure, id)
        case .line(let runs, .ref):
            if case .verse(let v, let name)? = runs.first { DeepRef(verse: v, name: name) }
        case .line(let runs, let style): DeepWords(runs: runs, style: style)
        case .aside(let s): HintPiece(s)
        case .strip(let s, let id):
            DeepSky(strip: s, lit: Binding { state.lit[id] } set: { state.lit[id] = $0 })
        case .ladder(let rungs, let id): ladder(rungs, id)
        case .original(let v, let words): original(v, words)
        case .roots(let roots):
            Flow(spacing: 8) { ForEach(roots, id: \.self) { root($0) } }
        case .study(let r):
            NavigationLink(value: VerseStep.word(r)) {
                HStack(spacing: 6) {
                    Text("Study the word").font(.body.weight(.semibold))
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).accessibilityHidden(true)
                }
                .foregroundStyle(Color("LinkBlue"))
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        case .words(let words, let old):
            Flow(spacing: 8) {
                ForEach(words.indices, id: \.self) { DeepTile(word: words[$0], old: old).accessibilitySortPriority(Double(-$0)) }
            }
            .accessibilityElement(children: .contain)
            .environment(\.layoutDirection, old ? .rightToLeft : .leftToRight)
        case .beside(let word, let old, let blocks):
            let row = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
            row {
                DeepTile(word: word, old: old).frame(minWidth: 92, maxWidth: size.isAccessibilitySize ? nil : 124, alignment: .leading).layoutPriority(1)
                VStack(alignment: .leading, spacing: 6) { DeepBlocks(blocks) }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 4)
        case .card(let blocks): VStack(alignment: .leading, spacing: 8) { DeepBlocks(blocks) }.noteCard()
        case .bar(let from, let width):
            GeometryReader { g in
                Capsule().fill(Color("Hairline"))
                Capsule().fill(DeepColor.ink).frame(width: max(4, g.size.width * width)).offset(x: min(g.size.width - 4, g.size.width * from))
            }
            .frame(height: 5)
            .accessibilityHidden(true)
        case .passage(let from, let to, let note):
            PassageWords(span: NoteSpan(from: from, to: to), kind: note, fill: "SurfaceRaised", original: true, most: 200)
        case .fold(let f): fold(f)
        case .rest(let f):
            let on = state.open.contains(f.id)
            if on { DeepBlocks(f.blocks) }
            QuietKey(on ? f.hide ?? f.show : f.show) { withAnimation(still ? nil : .snappy(duration: 0.25)) { state.toggle(f) } }
        case .facts(let rows):
            VStack(alignment: .leading, spacing: 12) {
                ForEach(rows.indices, id: \.self) { i in FactPiece(name: rows[i].name) { DeepWords(runs: rows[i].runs, style: .body) } }
            }
            .noteCard()
        case .scene(let parts, let tellings): scene(parts, tellings)
        case .syriac(let name, let words, let latin, let unsure): syriac(name, words, latin, unsure)
        case .notice(let line, let button, let blocks): AfterNotice(line: line, button: button) { DeepBlocks(blocks) }
        }
    }

    // MARK: A note's head, and what opens

    @ViewBuilder private func head(_ name: String, _ quiet: String?, _ unsure: String?, _ id: String) -> some View {
        let title = VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.title3.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink"))
            if let quiet { Text(quiet).font(.subheadline).foregroundStyle(Color("Muted")) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 8) {
            if !isFirst { Color("Hairline").frame(height: 1).padding(.top, 18).padding(.bottom, 10) }
            if let focus { title.accessibilityFocused(focus, equals: id) } else { title }
            if let unsure { UnsurePiece(unsure) }
        }
        .id(id)
    }

    private func fold(_ f: DeepFold) -> some View {
        let on = state.open.contains(f.id), name = on ? f.hide ?? f.show : f.show
        return StudyFold(name: name + (f.on.map { " \($0)" } ?? ""), isOpen: Binding { on } set: { if $0 != on { state.toggle(f) } }) { DeepBlocks(f.blocks) }
    }

    // MARK: Lines that answer each other

    private func ladder(_ rungs: [DeepRung], _ id: String) -> some View {
        let lit = state.lit[id], large = size.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(rungs.indices, id: \.self) { i in
                let r = rungs[i], on = r.pair != nil && lit == r.pair
                // At the largest sizes the number and the letter stand over the words, which need the whole width.
                let row = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
                row {
                    if large {
                        if r.number != nil || r.mark != nil {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                if r.number != nil { number(r) }
                                if let m = r.mark { mark(m, r, id, on) }
                            }
                        }
                    } else {
                        if rungs.contains(where: { $0.number != nil }) { number(r) }
                        if let m = r.mark { mark(m, r, id, on) }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        if let ref = r.ref { DeepRef(verse: ref.verse, name: ref.words) }
                        DeepWords(runs: r.runs, style: id.isEmpty ? .body : .scripture, lights: id, lit: lit)
                    }
                }
                .modifier(RungKey(verse: Self.opened(by: r)))
                .padding(.leading, CGFloat(r.step) * (large ? 6 : 14))
                .padding(.vertical, 4)
                .padding(.trailing, 6)
                .background(RoundedRectangle(cornerRadius: 10).fill(on ? DeepColor.tint : .clear).padding(.leading, -8))
            }
        }
    }

    /// The verse a whole line is a key to: one with nothing else in it to tap.
    private static func opened(by r: DeepRung) -> Int? {
        r.mark == nil && r.ref == nil && !r.runs.contains { if case .pair = $0 { true } else { false } } ? r.number?.verse : nil
    }

    /// The verse's number, a key to the verse.
    @ViewBuilder private func number(_ r: DeepRung) -> some View {
        if let n = r.number, Self.opened(by: r) != nil {
            Text(n.words).font(.subheadline.weight(.semibold)).foregroundStyle(Color("LinkBlue")).frame(minWidth: 34, alignment: .leading)
        } else if let n = r.number {
            Button { app.open(verse: n.verse) } label: {
                Text(n.words).font(.subheadline.weight(.semibold)).foregroundStyle(Color("LinkBlue"))
                    .frame(minWidth: 34, alignment: .leading)
                    // As tall for a thumb as any key, and no taller on the page.
                    .padding(.vertical, 12).contentShape(Rectangle()).padding(.vertical, -12)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Read \(app.atlas.label(n.verse)) in its chapter")
        } else {
            Color.clear.frame(width: 34, height: 1)
        }
    }

    @ViewBuilder private func mark(_ m: String, _ r: DeepRung, _ id: String, _ on: Bool) -> some View {
        if let pair = r.pair {
            Button { withAnimation(still ? nil : .easeOut(duration: 0.15)) { state.lit[id] = on ? nil : pair } } label: {
                Text(m).font(.subheadline.weight(.bold)).foregroundStyle(DeepColor.ink)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 36, minHeight: 36)
                    .background(Capsule().fill(on ? DeepColor.tint : .clear))
                    .overlay(Capsule().strokeBorder(DeepColor.ink))
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(m), light the parts marked the same")
            .accessibilityAddTraits(on ? .isSelected : [])
        } else {
            Text(m).font(.subheadline.weight(.bold)).foregroundStyle(DeepColor.ink).accessibilityLabel("Line \(m)")
        }
    }

    // MARK: The original

    private func original(_ v: Int, _ words: [DeepWord]) -> some View {
        let old = app.atlas.isOld(v)
        let line = words.enumerated().reduce(into: AttributedString()) { out, w in
            var p = AttributedString(OriginalWords.script(w.element.text))
            if w.element.marked {
                p.foregroundColor = DeepColor.ink
                p.underlineStyle = .single
            }
            out += (w.offset > 0 ? AttributedString(" ") : AttributedString()) + p
        }
        return NavigationLink(value: VerseStep.words(v)) {
            Text(line).font(old ? .title2 : .title3).fontDesign(.serif).lineSpacing(6).foregroundStyle(Color("Ink"))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .environment(\.layoutDirection, old ? .rightToLeft : .leftToRight)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 18).strokeBorder(Color("Hairline")))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(app.atlas.label(v)) in \(old ? "Hebrew or Aramaic" : "Greek"), the marked words \(words.filter(\.marked).map(\.text).joined(separator: ", "))")
        .accessibilityHint("Goes through it word by word")
    }

    private func root(_ r: Int) -> some View {
        let l = app.atlas.lemmas
        return NavigationLink(value: VerseStep.word(r)) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(l.word[r]).font(.body).fontDesign(.serif).foregroundStyle(DeepColor.ink)
                Text(OriginalWords.meaning(r, app.atlas)).font(.subheadline).foregroundStyle(Color("Ink")).multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color("SurfaceRaised")))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: A scene told again

    @ViewBuilder private func scene(_ parts: [(id: String, name: String)], _ tellings: [DeepTelling]) -> some View {
        HintPiece("Tap a part to light it in every telling.")
        Flow(spacing: 8) {
            ForEach(parts.indices, id: \.self) { i in
                let p = parts[i], on = state.part == p.id
                Button("\(i + 1). \(p.name)") {
                    withAnimation(still ? nil : .easeOut(duration: 0.15)) { state.part = on ? nil : p.id }
                    // The tellings are further down than a phone shows, so what was lit comes up.
                    if !on { state.goal = "telling" }
                }
                    .buttonStyle(DeepChip(on: on))
                    .accessibilityLabel("\(p.name), in \(tellings.count { $0.words[p.id] != nil }) of the \(tellings.count) tellings")
                    .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        ForEach(tellings.indices, id: \.self) { i in
            let t = tellings[i]
            VStack(alignment: .leading, spacing: 2) {
                Text(t.who).font(.headline).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                DeepRef(verse: t.verse, name: t.ref)
                ForEach(parts.indices, id: \.self) { k in
                    if let w = t.words[parts[k].id] {
                        Button { app.open(verse: w.verse) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(parts[k].name).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
                                Text(w.words).scripture(scale: 0.85).foregroundStyle(Color("Ink"))
                            }
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.vertical, 6).padding(.horizontal, 10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(state.part == parts[k].id ? DeepColor.tint : .clear))
                            .contentShape(Rectangle())
                            .padding(.horizontal, -10)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityHint("Opens it on the page")
                    }
                }
            }
            .noteCard()
            .id(i == 0 ? "telling" : "telling \(i)")
        }
    }

    // MARK: Syriac

    private func syriac(_ name: String, _ words: String, _ latin: String, _ unsure: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.footnote.weight(.semibold)).foregroundStyle(Color("Muted"))
            // Vowels stand over and under the letters, so the lines need room.
            SyriacText(words: Self.syriac(words))
            if !latin.isEmpty {
                Text(latin).font(.body).fontDesign(.serif).italic().foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
                UnsurePiece(unsure)
            }
        }
        .noteCard()
    }

    private static func syriac(_ s: String) -> AttributedString {
        var t = AttributedString(s)
        t.languageIdentifier = "syc"
        return t
    }
}

/// A line that is one key to its verse, or is left as it is.
private struct RungKey: ViewModifier {
    let verse: Int?
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        if let verse {
            Button { app.open(verse: verse) } label: { content.frame(minHeight: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens it on the page")
        } else { content }
    }
}

/// Syriac, right to left. A last letter's tail reaches past its line's edge, where a plain
/// Text cuts it off, so the words are drawn on a sheet a little larger than they are. The
/// plain Text under it, unseen, gives the size and is what VoiceOver reads.
private struct SyriacText: View {
    let words: AttributedString
    private static let room: CGFloat = 28

    var body: some View {
        let text = Text(words).font(.system(.title, design: .default))
        text.foregroundStyle(.clear)
            .fixedSize(horizontal: false, vertical: true)
            .overlay {
                Canvas { ctx, size in
                    ctx.draw(text.foregroundStyle(Color("Ink")), in: CGRect(origin: .zero, size: size).insetBy(dx: Self.room, dy: Self.room))
                }
                .padding(-Self.room)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .lineSpacing(12)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, .rightToLeft)
    }
}

private struct DeepChip: ButtonStyle {
    var on = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium)).multilineTextAlignment(.leading).foregroundStyle(Color("Ink"))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 22).fill(on ? DeepColor.tint : Color("SurfaceRaised")))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(on ? DeepColor.ink : .clear))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}
