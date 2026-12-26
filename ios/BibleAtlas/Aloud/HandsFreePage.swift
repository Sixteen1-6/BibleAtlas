// The verses being memorized, read a phrase at a time with room to say each one back. It
// goes on with the phone locked, and the headphones' button pauses it.

import SwiftUI

struct HandsFreePage: View {
    let verses: [Int]
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var reader = ReadToMe()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let sign { Image(systemName: sign).foregroundStyle(Color.accentColor).accessibilityHidden(true) }
                    Text(say).fixedSize(horizontal: false, vertical: true)
                }
                .font(.body).foregroundStyle(Color("Muted"))
                .accessibilityElement(children: .combine)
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
        .onDisappear { reader.stop() }
        .onChange(of: reader.doing) { _, d in if d == .done || d == .paused { AccessibilityNotification.Announcement(say).post() } }
        .sensoryFeedback(.impact, trigger: reader.doing) { _, d in d == .yourTurn }
    }

    private var sign: String? {
        switch reader.doing {
        case .reading: "speaker.wave.2.fill"
        case .yourTurn: "person.wave.2.fill"
        case .paused: "pause.fill"
        case .nothing, .done: nil
        }
    }

    private var say: String {
        let place = verses.count > 1 ? " Verse \(reader.at + 1) of \(verses.count)." : ""
        return switch reader.doing {
        case .nothing: " "
        case .reading: "Listen." + place
        case .yourTurn: "Now you say it." + place
        case .paused: reader.isBusy ? "The iPhone cannot read out loud right now. Something else has its sound." : "Paused." + place
        case .done: "That is all of them."
        }
    }

    @ViewBuilder private var keys: some View {
        if reader.doing == .done {
            key("Done", main: true) { dismiss() }
            key("Hear them again") { Task { await start() } }
        } else {
            key(reader.doing == .paused ? "Go on" : "Pause", main: true) { reader.toggle() }
            HStack(spacing: 10) {
                key("Hear it again") { reader.back() }
                if verses.count > 1 { key("Next verse") { reader.nextVerse() } }
            }
        }
    }

    private func key(_ name: String, main: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(name).frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: main))
    }

    private func start() async {
        var all: [ReadToMe.Verse] = []
        for v in verses { all.append(await .load(v, app.atlas)) }
        guard !Task.isCancelled else { return }
        reader.start(all, whole: true)
    }
}
