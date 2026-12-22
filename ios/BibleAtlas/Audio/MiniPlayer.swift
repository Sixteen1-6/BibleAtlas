// A slim bar over the bottom bar while a chapter is in the player.

import SwiftUI

struct MiniPlayer: View {
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player

    var body: some View {
        if let now = player.now {
            HStack(spacing: 4) {
                Button { app.sheet = .player } label: {
                    HStack(spacing: 11) {
                        BookCover(url: player.cover, name: app.atlas.books[now.book].name)
                            .frame(width: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(app.atlas.title(now))
                                .font(.headline)
                                .fontDesign(.serif)
                                .foregroundStyle(Color("Ink"))
                            if let trouble = player.trouble { Text(trouble).font(.footnote).foregroundStyle(Color("Muted")) } else { MiniTime() }
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens the player")
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .foregroundStyle(Color("Ink"))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(player.playing ? "Pause" : "Play")
                Button { player.close() } label: {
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
            .overlay(alignment: .top) { MiniLine() }
            // The page goes along with the reading, if it was on that chapter.
            .onChange(of: player.now) { old, new in
                guard let old, let new, app.place == old else { return }
                app.arriveAt = nil
                app.place = new
            }
        }
    }
}

/// The parts that change as it plays, by themselves, so the bar is not drawn again each time.
private struct MiniTime: View {
    @Environment(Player.self) private var player
    var body: some View {
        let t = player.time
        Text(t.length > 0 ? "\(AudioText.clock(t.at)) of \(AudioText.clock(t.length))" : " ")
            .font(.footnote.monospacedDigit())
            .foregroundStyle(Color("Muted"))
            .accessibilityHidden(true)
    }
}

private struct MiniLine: View {
    @Environment(Player.self) private var player
    var body: some View {
        let t = player.time
        ZStack(alignment: .leading) {
            Color("Hairline").frame(height: 1)
            GeometryReader { g in
                Color.accentColor.frame(width: t.length > 0 ? g.size.width * min(1, t.at / t.length) : 0)
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}
