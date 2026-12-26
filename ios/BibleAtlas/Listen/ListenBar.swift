// A slim bar over the bottom bar while Listen is what was heard last. It has
// the shape of MiniPlayer, and only one of the two is ever there.

import SwiftUI

struct ListenBar: View {
    var listen = Listen.shared
    @Environment(AppModel.self) private var app

    var body: some View {
        if let now = listen.now {
            HStack(spacing: 4) {
                Button { app.sheet = .listen } label: {
                    HStack(spacing: 11) {
                        BookCover(url: nil, name: "Listen").frame(width: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(now.title)
                                .font(.headline)
                                .fontDesign(.serif)
                                .foregroundStyle(Color("Ink"))
                            if let trouble = listen.trouble { Text(trouble).font(.footnote).foregroundStyle(Color("Muted")) } else { MiniTime(time: listen.time) }
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens Listen")
                Button { listen.toggle() } label: {
                    Image(systemName: listen.playing ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .foregroundStyle(Color("Ink"))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(listen.playing ? "Pause" : "Play")
                Button { listen.close() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color("Muted"))
                        .frame(width: 44, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Stop and put the player away")
            }
            .buttonStyle(.plain)
            // A bar stays a bar: past this size its words would push the page away.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .padding(.vertical, 5)
            .background(Color("SurfaceRaised"))
            .overlay(alignment: .top) { MiniLine(time: listen.time) }
        }
    }
}
