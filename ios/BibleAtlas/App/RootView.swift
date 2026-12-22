// The page, with everything a thumb needs along the bottom.

import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var app = app
        ReaderScreen()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if player.now != nil { MiniPlayer() }
                    BottomBar()
                }
            }
            .background(Color("Page").ignoresSafeArea())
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
