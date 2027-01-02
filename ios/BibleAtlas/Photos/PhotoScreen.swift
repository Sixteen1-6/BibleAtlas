// The photo widget's own small page: which folder, how many photos, and a way to stop.

import SwiftUI
import UniformTypeIdentifiers

struct PhotoScreen: View {
    var album = PhotoAlbum.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var sure = false

    private var isChosen: Bool { album.kept.folder != nil }
    private var isBusy: Bool { album.isLooking || album.copying != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if isChosen {
                        VStack(alignment: .leading, spacing: 4) {
                            if let t = album.kept.title { Text(t).font(.title2.weight(.semibold)).fontDesign(.serif).foregroundStyle(Color("Ink")) }
                            Text(AudioText.count(album.kept.photos.count, "photo")).foregroundStyle(Color("Ink"))
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if isBusy {
                        if let c = album.copying { ProgressView(value: Double(c.done), total: Double(max(1, c.total))) } else { ProgressView().progressViewStyle(.linear) }
                    }
                    if let line { quiet(line) }
                    if isChosen {
                        say("To put it on your Home Screen, hold down on an empty spot there, tap Edit, then Add Widget, choose Bible Atlas, and swipe to the one called Photo.")
                    } else {
                        say("Choose a folder of photos, and a widget on your Home Screen shows them, another one about every hour.")
                    }
                    quiet("The app keeps its own copies on this iPhone. They are not put in Photos or sent anywhere, and your folder is never changed.")
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .background(Color("Page"))
            .navigationTitle("Photo widget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) { keys }
        }
        .presentationDetents([.medium, .large])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { got in
            if case .success(let url) = got { album.choose(url) }
        }
        .confirmationDialog("Stop using this folder?", isPresented: $sure, titleVisibility: .visible) {
            Button("Delete the copies", role: .destructive) { album.stop() }
        } message: {
            Text("The app’s copies are deleted from this iPhone. Your folder is not touched.")
        }
    }

    private var keys: some View {
        VStack(spacing: 8) {
            Button { picking = true } label: { Label(isChosen ? "Choose another folder" : "Choose a folder", systemImage: "folder").frame(maxWidth: .infinity) }
                .buttonStyle(BigKey(main: !isChosen))
            if isChosen {
                Button { sure = true } label: { Text("Stop using this folder").frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey())
            }
        }
        .frame(maxWidth: 640)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background { Color("Page").ignoresSafeArea() }
    }

    private func say(_ s: String) -> some View { Text(s).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true) }
    private func quiet(_ s: String) -> some View { Text(s).font(.subheadline).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true) }

    private var line: String? {
        if album.isLooking { return "Looking in the folder" }
        if let c = album.copying { return "Adding \(min(c.done + 1, c.total)) of \(c.total)" }
        switch album.folder {
        case .closed: return "The folder could not be opened. Choose it again."
        case .noPhotos: return "There are no photos in that folder."
        case .noRoom: return "This iPhone has no room for more."
        case .missed: return "Some photos could not be fetched yet. They are tried again the next time you open the app."
        case .otherClosed: return "The folder you just chose could not be opened, so this one stays."
        case .otherEmpty: return "There are no photos in the folder you just chose, so this one stays."
        case .fine: break
        }
        let n = album.kept.refused.count
        return n == 0 ? nil : n == 1 ? "1 file could not be read as a photo." : "\(n) files could not be read as photos."
    }
}
