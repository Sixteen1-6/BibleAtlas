import SwiftUI

/// Play or pause a chapter. Shows only where a shelf holds that chapter.
struct ListenButton: View {
    let place: Place
    @Environment(Player.self) private var player
    @Environment(AppModel.self) private var app

    var body: some View {
        if player.has(place) {
            let on = player.now == place && player.playing
            Button { player.listen(place) } label: {
                Label(on ? "Pause" : "Listen", systemImage: on ? "pause.fill" : "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Color("AccentSoft"), in: Capsule())
                    .foregroundStyle(Color("Ink"))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(on ? "Pause" : "Listen to \(app.atlas.title(place))")
        }
    }
}
