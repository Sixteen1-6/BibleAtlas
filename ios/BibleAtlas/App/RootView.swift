// The page, with everything a thumb needs along the bottom.

import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var app = app
        ReaderScreen()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if let last = app.trail.last { BackKey(to: last.place) }
                    if player.now != nil { MiniPlayer() }
                    BottomBar()
                }
            }
            .background(Color("Page").ignoresSafeArea())
            .onChange(of: phase) { if phase != .active { app.keepTop() } }
            // A zip or a recording opened from Files or Mail goes straight to the reader's own audio.
            .onOpenURL { url in
                guard url.isFileURL else { return }
                player.adder?.add([url])
                app.sheet = .ownAudio
            }
            .sheet(item: $app.sheet) { sheet in
                switch sheet {
                case .books: BookPicker()
                case .search: SearchScreen()
                case .verse(let v): VerseSheet(verse: v)
                case .ownAudio: OwnAudioScreen()
                case .player: FullPlayer()
                case .settings: SettingsScreen()
                }
            }
    }
}

/// The way back after a link or a search led to another chapter.
private struct BackKey: View {
    let to: Place
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.goBack() } label: {
            Label("Back to \(app.atlas.title(to))", systemImage: "arrow.uturn.backward")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color("Ink"))
                .lineLimit(1)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(Capsule().fill(Color("SurfaceRaised")))
                .overlay(Capsule().strokeBorder(Color("Hairline")))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.vertical, 6)
    }
}
