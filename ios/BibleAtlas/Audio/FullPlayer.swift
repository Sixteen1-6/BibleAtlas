// The player, full size: the words with the line being said lit, and every
// control along the bottom where the thumb is.

import SwiftUI

struct FullPlayer: View {
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var bigCover = false

    var body: some View {
        ZStack {
            Color("Page").ignoresSafeArea()
            if let now = player.now {
                if height == .compact {
                    HStack(spacing: 24) {
                        middle(now)
                        VStack(spacing: 8) {
                            done
                            Spacer(minLength: 0)
                            title(now)
                            controls(now)
                        }
                        .frame(maxWidth: 380)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                } else {
                    VStack(spacing: 0) {
                        done.padding(.horizontal, 20)
                        middle(now)
                        controls(now)
                            .padding(.horizontal, 20)
                            .padding(.top, 10)
                    }
                    .padding(.top, 12)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        // Its book was removed, or it was put away from the lock screen.
        .onChange(of: player.now == nil) { _, gone in if gone { dismiss() } }
        // Following the words needs no touch, so the phone would lock by itself.
        .onChange(of: [follows, adding], initial: true) { UIApplication.shared.isIdleTimerDisabled = follows || adding }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = adding }
    }

    private var adding: Bool { player.adder?.busy == true }
    private var follows: Bool { player.playing && !large && player.sleep == .off }

    private var done: some View {
        Button("Done") { dismiss() }
            .font(.body.weight(.semibold))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var hasWords: Bool { !player.lines.isEmpty }
    private var large: Bool { bigCover || !hasWords }

    @ViewBuilder private func middle(_ now: Place) -> some View {
        let name = app.atlas.books[now.book].name
        if large {
            VStack(spacing: 20) {
                Spacer(minLength: 0)
                cover(name).frame(maxWidth: 320)
                if height != .compact { title(now) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 0) {
                if height != .compact {
                    HStack(spacing: 14) {
                        cover(name).frame(width: 56)
                        title(now)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
                    Divider().overlay(Color("Hairline"))
                }
                SpokenWords(player: player)
                    // A new chapter starts at its own first line.
                    .id(now)
                if height != .compact { Divider().overlay(Color("Hairline")) }
            }
        }
    }

    @ViewBuilder private func cover(_ name: String) -> some View {
        let picture = BookCover(url: player.cover, name: name, corner: large ? 14 : 8)
        if hasWords {
            Button { withAnimation(still ? nil : .snappy) { bigCover.toggle() } } label: { picture }
                .buttonStyle(.plain)
                .accessibilityLabel(large ? "Show the words" : "Show the cover larger")
        } else {
            picture
        }
    }

    private func title(_ now: Place) -> some View {
        Text(app.atlas.title(now))
            .font(large ? .title.weight(.semibold) : .title2.weight(.semibold))
            .fontDesign(.serif)
            .foregroundStyle(Color("Ink"))
            .multilineTextAlignment(large ? .center : .leading)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Controls

    private func controls(_ now: Place) -> some View {
        VStack(spacing: 6) {
            if let trouble = player.trouble {
                Text(trouble).font(.subheadline).foregroundStyle(Color("Ink")).multilineTextAlignment(.center)
            }
            Scrubber(time: player.time, piece: player.now, name: "Place in the chapter") { player.seek(to: $0) }
            HStack(spacing: 0) {
                key("gobackward.15", "Back 15 seconds", .title2) { player.back() }
                key("backward.end.fill", "Start again, or the chapter before", .title2) { player.previous() }
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(Color("Page"))
                        .frame(width: 76, height: 76)
                        .background(Color.accentColor, in: Circle())
                        .contentShape(Circle())
                }
                .accessibilityLabel(player.playing ? "Pause" : "Play")
                .padding(.horizontal, 4)
                key("forward.end.fill", "Next chapter", .title2) { player.next() }
                    .disabled(player.beside(1) == nil)
                speed
            }
            .buttonStyle(.plain)
            // One under the other when large text needs the width.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    chapter(now)
                    Spacer(minLength: 8)
                    sleep
                }
                VStack(spacing: 0) {
                    chapter(now)
                    sleep
                }
            }
            .font(.subheadline)
            .foregroundStyle(Color("Muted"))
            .lineLimit(1)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.bottom, 4)
    }

    private func chapter(_ now: Place) -> some View {
        Button { app.open(now) } label: {
            Label("Open the chapter", systemImage: "book").frame(minHeight: 44).contentShape(Rectangle())
        }
    }

    private func key(_ icon: String, _ label: String, _ font: Font, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: icon)
                .font(font)
                .foregroundStyle(Color("Ink"))
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private var speed: some View {
        Menu {
            Picker("Speed", selection: Binding(get: { player.speed }, set: { player.setSpeed($0) })) {
                ForEach(Player.speeds.reversed(), id: \.self) { Text(Self.times($0)).tag($0) }
            }
        } label: {
            Text(Self.times(player.speed))
                .font(.headline.monospacedDigit())
                .foregroundStyle(Color("Ink"))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Speed")
        .accessibilityValue("\(player.speed.formatted()) times")
    }

    private static func times(_ s: Double) -> String { "\(s.formatted())×" }

    private var sleep: some View {
        Menu {
            Section("Stop playing") {
                Button { player.setSleep(.endOfChapter) } label: { check("At the end of the chapter", player.sleep == .endOfChapter) }
                ForEach([15, 30, 60], id: \.self) { m in
                    Button("In \(m) minutes") { player.setSleep(.at(Date(timeIntervalSinceNow: Double(m) * 60))) }
                }
            }
            if player.sleep != .off { Button("Do not stop", role: .destructive) { player.setSleep(.off) } }
        } label: {
            Label(sleepText, systemImage: player.sleep == .off ? "moon.zzz" : "moon.zzz.fill").frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Sleep timer")
        .accessibilityValue(player.sleep == .off ? "Off" : sleepText)
    }

    @ViewBuilder private func check(_ s: String, _ on: Bool) -> some View {
        if on { Label(s, systemImage: "checkmark") } else { Text(s) }
    }

    private var sleepText: String {
        switch player.sleep {
        case .off: "Sleep timer"
        case .endOfChapter: "Stops after this"
        case .at(let d): "Stops at \(d.formatted(date: .omitted, time: .shortened))"
        }
    }
}

/// Where the recording is. Alone in reading the clock, so only this is drawn as it plays.
struct Scrubber: View {
    let time: PlayTime
    /// What is in the player: when that changes, the thumb lets go.
    let piece: AnyHashable?
    let name: String
    let go: (Double) -> Void
    /// Where the thumb has it, until it is let go.
    @State private var held: Double?

    var body: some View {
        let length = time.length, at = held ?? min(time.at, max(length, 0))
        VStack(spacing: 0) {
            Slider(value: Binding(get: { at }, set: { held = $0 }), in: 0...max(length, 1)) { editing in
                if !editing, let h = held {
                    go(h)
                    held = nil
                }
            }
            .tint(Color.accentColor)
            // The slider does not always say that it was let go. Once it has been still a moment, go there.
            .task(id: held) {
                guard let h = held else { return }
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
                go(h)
                held = nil
            }
            .onChange(of: piece) { held = nil }
            .disabled(length <= 0)
            .frame(minHeight: 44)
            .accessibilityLabel(name)
            .accessibilityValue("\(AudioText.spoken(at)) of \(AudioText.spoken(length))")
            .accessibilityAdjustableAction { go(time.at + ($0 == .increment ? Player.skip : -Player.skip)) }
            HStack {
                Text(AudioText.clock(at))
                Spacer()
                Text(length > 0 ? AudioText.clock(length) : " ")
            }
            .font(.footnote.monospacedDigit())
            .foregroundStyle(Color("Muted"))
            .accessibilityHidden(true)
        }
    }
}

/// The words, with the line being said lit and kept in view until the reader scrolls.
private struct SpokenWords: View {
    let player: Player
    @Environment(\.accessibilityReduceMotion) private var still
    /// Until when the reader's own scrolling is left alone.
    @State private var free = Date.distantPast
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        // One copy for the whole list, so a row never asks a shorter new chapter for a line it has not.
        let lines = player.lines
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(lines.indices, id: \.self) { i in
                        Line(line: lines[i], number: number(lines, i), on: i == player.line) {
                            free = .distantPast
                            player.seek(to: lines[i].from)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 16)
            }
            .onScrollPhaseChange { _, new in
                if new == .tracking || new == .interacting || new == .decelerating { free = Date(timeIntervalSinceNow: 5) }
            }
            .onAppear { show(scroll, calm: true) }
            .onChange(of: player.line) { show(scroll, calm: still) }
        }
    }

    private func show(_ scroll: ScrollViewProxy, calm: Bool) {
        guard Date() > free else { return }
        // Before the first line is said, the top: the list may still be where the last chapter was.
        withAnimation(calm ? nil : .easeInOut(duration: 0.35)) { scroll.scrollTo(max(player.line, 0), anchor: isLargeType || height == .compact ? .top : UnitPoint(x: 0.5, y: 0.38)) }
    }

    /// The verse number, on the verse's first line only.
    private func number(_ lines: [CaptionLine], _ i: Int) -> Int? {
        guard let v = lines[i].verse, v > 0, i == 0 || lines[i - 1].verse != v else { return nil }
        return v
    }

    private struct Line: View {
        let line: CaptionLine
        let number: Int?
        let on: Bool
        let go: () -> Void

        var body: some View {
            Button(action: go) {
                (Text(number.map { "\($0) " } ?? "").font(.footnote.weight(.semibold)).baselineOffset(5).foregroundStyle(Color.accentColor) + Text(line.text))
                    .font(.title3)
                    .fontDesign(.serif)
                    .lineSpacing(4)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(on ? Color("Ink") : Color("Muted"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(on ? Color("AccentSoft") : .clear, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityHint("Goes to this line")
        }
    }
}
