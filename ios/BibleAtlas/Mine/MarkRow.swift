// Where a verse becomes the reader's own: one key in the row of a tapped verse, and what
// it opens above the bar, a row of colors with the keys to a note and to learning by heart.

import SwiftUI

/// Opens the colors and keys for the verse in focus. They stay open from verse to verse,
/// so that several can be highlighted with two taps each, and go with the row.
struct MarkKey: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let mine = app.mine
        Button { withAnimation(still ? nil : .snappy(duration: 0.25)) { mine.isMarking.toggle() } } label: {
            Image(systemName: "highlighter").font(.title3).frame(width: 48, height: 48)
                .background { if mine.isMarking { Circle().fill(Color("AccentSoft")).padding(3) } }
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Highlight, note or memorize")
        .accessibilityValue(mine.isMarking ? "Open" : "")
        .accessibilityShowsLargeContentViewer { Label("Highlight, note or memorize", systemImage: "highlighter") }
        .onDisappear { mine.isMarking = false }
    }
}

struct MarkRow: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType

    var body: some View {
        // On its side the phone has width to spare and no height. Beside very large words
        // each key needs a line of its own.
        let all = height == .compact ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 8))
        let keys = isLargeType && height != .compact ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        let isThere = !app.atlas.bsb[verse].isEmpty, id = app.atlas.osis(verse)
        all {
            // Only when the phone has refused to keep what was marked.
            if !app.mine.keeps { WhereKept().fixedSize(horizontal: false, vertical: true) }
            if isThere { ColorKeys(id: id, name: app.atlas.label(verse)).frame(maxWidth: height == .compact ? 330 : .infinity) }
            keys {
                Button { app.sheet = .mine(.note(verse)) } label: {
                    Label(app.mine.kept.notes[id] == nil ? "Add a note" : "Your note", systemImage: "note.text").frame(maxWidth: .infinity)
                }
                if isThere {
                    // A verse learned as part of a passage is practiced there, unless it is being learned by itself too.
                    let kept = app.mine.kept, known = kept.learning[id] != nil
                    let whole = (known ? kept.cover(of: id) : kept.whole(of: id)).flatMap { app.atlas.passage(named: $0) }
                    Button { app.sheet = .mine(.practice([whole ?? Passage(verse: verse)])) } label: {
                        Label(whole.map { "Practice \(app.atlas.number(of: $0.verse))–\(app.atlas.number(of: $0.verses.upperBound - 1))" } ?? (known ? "Practice" : "Memorize"), systemImage: "text.badge.checkmark").frame(maxWidth: .infinity)
                    }
                    .accessibilityLabel(whole.map { "Practice \(app.atlas.label($0))" } ?? (known ? "Practice" : "Memorize"))
                }
            }
            .buttonStyle(BigKey())
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .background { Color("Surface").ignoresSafeArea(edges: .horizontal) }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
    }
}

/// The colors for one verse. The one it has is marked, and a tap on it takes it away.
private struct ColorKeys: View {
    let id: String, name: String
    @Environment(AppModel.self) private var app
    /// The reader's own colors. They keep their places while one is being mixed here.
    @State private var own: [String] = []

    var body: some View {
        let mine = app.mine, at = mine.kept.highlights[id]?.color
        let known = MineColors.ready.map(\.color) + own
        // One that is mixed just now has its own key too, to take it away again.
        let mixed = own + (at.map { known.contains($0) ? [] : [$0] } ?? []), wide = MineColors.ready.count + 1
        // (A lazy grid draws nothing in the guide's small picture.)
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(MineColors.ready, id: \.color) { key($0.color, $0.name, at) }
                ColorPicker("Any color", selection: Binding { Color(picked: at ?? MineColors.ready[0].color) } set: { mine.highlight(id, $0.picked) }, supportsOpacity: false)
                    .labelsHidden()
                    .scaleEffect(1.15)
                    .frame(minWidth: 44, maxWidth: .infinity, minHeight: 48)
            }
            ForEach(Array(stride(from: 0, to: mixed.count, by: wide)), id: \.self) { i in
                GridRow { ForEach(mixed[i..<min(i + wide, mixed.count)], id: \.self) { key($0, MineColors.name($0), at) } }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Highlight \(name)")
        .sensoryFeedback(.selection, trigger: at)
        .onChange(of: id, initial: true) { own = MineColors.mixed(mine.kept.highlights) }
    }

    private func key(_ color: String, _ word: String, _ at: String?) -> some View {
        let on = at == color, mine = app.mine
        return Button { if on { mine.removeHighlight(id) } else { mine.highlight(id, color) } } label: {
            Circle().fill(Color(picked: color))
                .overlay { Circle().strokeBorder(Color("Muted").opacity(0.5)) }
                .frame(width: 32, height: 32)
                .overlay { if on { Circle().stroke(Color("Ink"), lineWidth: 2.5).padding(-4) } }
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(word)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(on ? "Takes the highlight away" : "")
    }
}

/// Under a verse the reader wrote on. A tap opens the note.
struct NoteMark: View {
    let verse: Int
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.mine.written.contains(app.atlas.osis(verse)) {
            Button { app.sheet = .mine(.note(verse)) } label: {
                Label("Your note ›", systemImage: "pencil").labelStyle(Tight())
                    .font(.footnote.weight(.medium)).foregroundStyle(Color.accentColor)
                    .frame(minWidth: 44, minHeight: 26, alignment: .leading)
                    // Taller to a thumb than to the eye.
                    .contentShape(Rectangle().inset(by: -9))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Your note on \(app.atlas.label(verse))")
            .accessibilityHint("Opens it")
        }
    }

    private struct Tight: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 4) { configuration.icon; configuration.title }
        }
    }
}

/// "Note deleted. Undo", over the bar or at the foot of the list, for a while.
struct UndoRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let mine = app.mine
        if let undo = mine.undo {
            HStack(spacing: 14) {
                Text(undo.words).foregroundStyle(Color("Ink"))
                Button { withAnimation { mine.putBack() } } label: {
                    Text("Undo").fontWeight(.semibold).foregroundStyle(Color.accentColor).frame(minWidth: 52, minHeight: 44).contentShape(Rectangle())
                }
            }
            .font(.subheadline)
            .padding(.leading, 18).padding(.trailing, 10)
            .background(Capsule().fill(Color("SurfaceRaised")))
            .overlay(Capsule().strokeBorder(Color("Hairline")))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.vertical, 6)
            .buttonStyle(.plain)
            .transition(.opacity)
            .task(id: undo) {
                AccessibilityNotification.Announcement("\(undo.words) Undo is near the foot of the screen.").post()
                // Without sight of it, it takes longer to come to.
                try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 60 : 10))
                if !Task.isCancelled, mine.undo == undo { withAnimation { mine.forgetUndo() } }
            }
        }
    }
}

/// Under a chapter's title, on a day a verse comes back.
struct DueLine: View {
    let place: Place
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @AppStorage("learningLater") private var later = ""
    /// Taken when the page opens or the app is come back to: a line that came in over the
    /// words being read would move them.
    @State private var offered: Set<String> = []

    var body: some View {
        let mine = app.mine
        let due = later == mine.today ? [] : mine.due.filter(offered.contains).compactMap { app.atlas.passage(named: $0) }
        Group {
            if let first = due.first {
                let across = isLargeType ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
                across {
                    Text(due.count == 1 ? "\(app.atlas.label(first)) is ready to practice." : "\(due.count) \(due.contains { $0.span > 1 } ? "passages" : "verses") are ready to practice.")
                        .font(.subheadline).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, isLargeType ? 12 : 0)
                    if !isLargeType { Spacer(minLength: 4) }
                    Button { app.sheet = .mine(.practice(due)) } label: {
                        Text("Practice").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor).frame(minWidth: 44, minHeight: 48).contentShape(Rectangle())
                    }
                    Button { later = mine.today } label: {
                        Image(systemName: "xmark").font(.subheadline).foregroundStyle(Color("Muted")).frame(width: 44, height: 48).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Not today")
                }
                .buttonStyle(.plain)
                .padding(.leading, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color("AccentSoft")))
                .padding(.bottom, 14)
                .accessibilityElement(children: .contain)
            } else {
                // Something to come back to, however little is there.
                Color.clear.frame(height: 0).accessibilityHidden(true)
            }
        }
        .onAppear(perform: look)
        .onChange(of: mine.today) { look() }
    }

    private func look() {
        let start = app.atlas.verses(in: place).lowerBound
        // A page that is only now being brought to its verse has not been read yet.
        if app.place != place || app.arrival != nil || app.top ?? start == start { offered = Set(app.mine.due) }
    }
}
