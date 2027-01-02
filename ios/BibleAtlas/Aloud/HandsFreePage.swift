// The verses being memorized, read a phrase at a time with room to say each one back. It
// goes on with the phone locked, and the headphones' button pauses it.

import SwiftUI

struct HandsFreePage: View {
    let passages: [Passage]
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var reader = ReadToMe()
    @State private var opening: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let v = reader.verse {
                    Heading(v.name)
                    HeartVerse(cut: v.cut, hidden: [], peeked: [], reading: reader.words) { _ in }
                    Text("Berean Standard Bible").font(.footnote).foregroundStyle(Color("Muted"))
                }
                Text("You can lock the phone. Press your headphones once to pause and once to go on.")
                    .font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .keepsInSight(reader.words?.lowerBound)
        .safeAreaInset(edge: .top, spacing: 0) { StatusLine(sign: sign, say: say).pinned() }
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) { keys }
                .padding(.horizontal, 24)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .background(Color("Page"))
        }
        .navigationTitle("Hear and repeat")
        .navigationBarTitleDisplayMode(.inline)
        .presentationDragIndicator(.visible)
        .task { if reader.doing == .nothing { await start() } }
        .onDisappear {
            opening?.cancel()
            reader.stop()
        }
        .onChange(of: reader.doing) { _, d in if d == .done || d == .paused || isCut { AccessibilityNotification.Announcement(say).post() } }
        .sensoryFeedback(.impact, trigger: reader.doing) { _, d in d == .yourTurn }
    }

    private var hasLong: Bool { passages.contains { $0.span > 1 } }

    private var sign: String? {
        switch reader.doing {
        case .reading: "speaker.wave.2.fill"
        case .yourTurn: "person.wave.2.fill"
        case .paused: "pause.fill"
        case .nothing, .done: nil
        }
    }

    private var say: String {
        let place = passages.count > 1 ? " \(hasLong ? "" : "Verse ")\(reader.at + 1) of \(passages.count)." : ""
        return switch reader.doing {
        case .nothing: isCut ? "Something else is playing." + place : " "
        case .reading: "Listen." + place
        case .yourTurn: "Now you say it." + place
        case .paused: reader.isBusy ? "The iPhone cannot read out loud right now. Something else has its sound." : "Paused." + place
        case .done: "That is all of them."
        }
    }

    /// The chapters or Listen took the sound, and it was not the reader who stopped it here.
    private var isCut: Bool { reader.doing == .nothing && !reader.verses.isEmpty }

    @ViewBuilder private var keys: some View {
        if reader.doing == .done {
            key("Done", main: true) { dismiss() }
            key("Hear them again") { opening = Task { await start() } }
        } else if isCut {
            key("Go on", main: true) { reader.start(reader.verses, whole: true, from: reader.at) }
        } else {
            key(reader.doing == .paused ? "Go on" : "Pause", main: true) { reader.toggle() }
            HStack(spacing: 10) {
                key("Hear it again") { reader.back() }
                if passages.count > 1 { key(hasLong ? "Next one" : "Next verse") { reader.nextVerse() } }
            }
        }
    }

    private func key(_ name: String, main: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(name).frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: main))
    }

    private func start() async {
        var all: [ReadToMe.Verse] = []
        for p in passages { all.append(await .load(p, app.atlas)) }
        guard !Task.isCancelled else { return }
        reader.start(all, whole: true)
    }
}
