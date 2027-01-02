import SwiftUI

@main
struct BibleAtlasApp: App {
    @State private var app: AppModel?
    @State private var trouble: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if let app {
                    RootView().environment(app).environment(Player.shared)
                } else {
                    ZStack {
                        Color("Page").ignoresSafeArea()
                        if let trouble { Text(trouble).foregroundStyle(Color("Muted")).padding() }
                    }
                }
            }
            .tint(Color.accentColor)
            .task {
                guard app == nil else { return }
                do {
                    let atlas = try await Atlas.load()
                    let model = AppModel(atlas: atlas)
                    Listen.shared.begin()
                    Listen.shared.refresh()
                    PhotoAlbum.shared.begin()
                    PhotoAlbum.shared.refresh()
                    Player.shared.begin(atlas: atlas)
                    app = model
                } catch {
                    trouble = "The Bible text could not be opened. Delete the app and install it again. (\(error.localizedDescription))"
                }
            }
        }
    }
}
