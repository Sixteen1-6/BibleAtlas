// Everything often used, in one row under the thumb.

import SwiftUI

struct BottomBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let due = app.mine.due.count
        let before = app.atlas.chapter(app.place, step: -1), after = app.atlas.chapter(app.place, step: 1)
        HStack(spacing: 2) {
            key("chevron.left", "Previous chapter") { app.turn(-1) }
                .disabled(before == nil)
            Button { app.sheet = .books } label: {
                HStack(spacing: 6) {
                    Text(app.atlas.title(app.place)).font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Color("Muted"))
                }
                .foregroundStyle(Color("Ink"))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Capsule().fill(Color("SurfaceRaised")))
                .overlay(Capsule().strokeBorder(Color("Hairline")))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(app.atlas.title(app.place)). Choose a book and chapter")
            key("chevron.right", "Next chapter") { app.turn(1) }
                .disabled(after == nil)
            key("magnifyingglass", "Search") { app.sheet = .search }
            Menu {
                Button("Explore", systemImage: "map") { app.sheet = .explore }
                Button("Settings", systemImage: "gearshape") { app.sheet = .settings }
                Button { app.sheet = .mine(.list) } label: {
                    Text("Your verses and notes")
                    if due > 0 { Text("\(due) ready to practice") }
                    Image(systemName: "highlighter")
                }
                Button("Your own audio", systemImage: "headphones") { app.sheet = .ownAudio }
                Button("Listen", systemImage: "play.circle") { app.sheet = .listen }
                Button("Photo widget", systemImage: "photo") { app.sheet = .photos }
            } label: { face("ellipsis") }
                .accessibilityLabel("More")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .background { Color("Surface").ignoresSafeArea(edges: [.bottom, .horizontal]) }
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1).ignoresSafeArea(edges: .horizontal) }
        // One row has to hold it all: larger settings hold a key to see it large.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func face(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.title3.weight(.medium))
            .frame(width: 46, height: 48)
            .contentShape(Rectangle())
    }

    private func key(_ icon: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { face(icon) }
            .accessibilityLabel(name)
            .accessibilityShowsLargeContentViewer { Label(name, systemImage: icon) }
    }
}
