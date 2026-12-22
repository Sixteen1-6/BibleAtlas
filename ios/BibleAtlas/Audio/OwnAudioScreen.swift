// Where a reader adds their own recordings of the Bible, and sees what is kept.

import SwiftUI
import UniformTypeIdentifiers

struct OwnAudioScreen: View {
    @Environment(Player.self) private var player

    var body: some View {
        if let own = player.own, let adder = player.adder { Shelf(own: own, adder: adder) }
    }
}

private struct Shelf: View {
    let own: OwnAudioShelf
    let adder: AudioAdder
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @State private var picking = false
    @State private var folders = false
    @State private var sure = false
    @State private var editing = EditMode.inactive

    private static let files: [UTType] = [.zip, .audio, .mpeg4Movie, .jpeg, .png, .webP]
        + FileNames.audio.union(FileNames.words).sorted().compactMap { UTType(filenameExtension: $0) }

    var body: some View {
        let books = own.booksKept
        NavigationStack {
            List {
                report
                if books.isEmpty { intro }
                if !books.isEmpty {
                    Section {
                        ForEach(books, id: \.self) { b in row(b) }
                            .onDelete { at in
                                for i in at { own.remove(book: books[i]) }
                                adder.forgetResult()
                            }
                            .deleteDisabled(adder.busy)
                    } footer: {
                        Text("\(AudioText.count(own.chapters.count, "chapter")), \(AudioText.size(own.bytes())) on this iPhone.").foregroundStyle(Color("Muted"))
                    }
                    .listRowBackground(Color("SurfaceRaised"))
                }
                // Once there is something to play, it comes first.
                if !books.isEmpty { intro }
                naming(open: books.isEmpty)
                if !books.isEmpty {
                    Section {
                        Button("Remove all recordings", role: .destructive) { sure = true }
                            .frame(minHeight: 44)
                            .disabled(adder.busy)
                            .confirmationDialog("Remove all recordings from this iPhone?", isPresented: $sure, titleVisibility: .visible) {
                                Button("Remove all", role: .destructive) {
                                    own.remove(book: nil)
                                    // "Added 2 chapters" is no longer so.
                                    adder.forgetResult()
                                    editing = .inactive
                                }
                            } message: {
                                Text("The files you added them from are not touched.")
                            }
                    }
                    .listRowBackground(Color("SurfaceRaised"))
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color("Page").ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom(empty: books.isEmpty) }
            .navigationTitle("Your own audio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !books.isEmpty { EditButton().disabled(adder.busy) }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.fontWeight(.semibold) }
            }
            .environment(\.editMode, $editing)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .fileImporter(isPresented: $picking, allowedContentTypes: folders ? [.folder] : Self.files, allowsMultipleSelection: true) { got in
            if case .success(let urls) = got { adder.add(urls) }
        }
        .onChange(of: books.isEmpty) { _, none in if none { editing = .inactive } }
        .onChange(of: adder.busy) { _, busy in
            if !busy, let said = summary { AccessibilityNotification.Announcement(said).post() }
        }
        .onDisappear { if !adder.busy { adder.forgetResult() } }
    }

    private var intro: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Do you have a recording of the Bible? Add it here to listen beside the text, with its words if you have them.")
                    .foregroundStyle(Color("Ink"))
                Text("Your files stay on this iPhone. They are never sent anywhere.")
                    .font(.subheadline)
                    .foregroundStyle(Color("Muted"))
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
        }
    }

    // MARK: Books

    /// Drawn once more as its book is removed, so nothing here may count on a chapter being left.
    private func row(_ b: Int) -> some View {
        let book = app.atlas.books[b], kept = own.chapters(in: b)
        return Button {
            guard let p = player.lastPlace(in: b) ?? own.chapters(in: b).first else { return }
            if player.now != p || !player.playing { player.listen(p) }
            app.open(p)
        } label: {
            HStack(spacing: 14) {
                // Beside very large words it would leave them no room.
                if !isLargeType { BookCover(url: own.cover(of: b), name: book.name).frame(width: 52) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.name).font(.headline).fontDesign(.serif).foregroundStyle(Color("Ink"))
                    Text(about(b, kept, of: book.chapters.count)).font(.subheadline).foregroundStyle(Color("Muted"))
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill").foregroundStyle(Color.accentColor).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plays it")
    }

    private func about(_ b: Int, _ kept: [Place], of all: Int) -> String {
        let n = kept.count == all ? AudioText.count(all, "chapter") : "\(kept.count) of \(AudioText.count(all, "chapter"))"
        let words = kept.filter { own.kept[$0]?.words != nil }.count
        return [n, words == 0 ? nil : words == kept.count ? "with words" : "some with words", AudioText.size(own.bytes(in: b))].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Adding

    private func bottom(empty: Bool) -> some View {
        VStack(spacing: 4) {
            if let p = adder.progress {
                VStack(alignment: .leading, spacing: 8) {
                    Text(p.total == 0 ? "Getting the files ready" : "Adding \(min(p.done + 1, p.total)) of \(p.total)\(p.place.map { ": " + app.atlas.title($0) } ?? "")")
                        .font(.headline)
                        .foregroundStyle(Color("Ink"))
                    if p.total == 0 { ProgressView().progressViewStyle(.linear) } else { ProgressView(value: Double(min(p.done, p.total)), total: Double(p.total)) }
                    Text(p.total == 0 ? "Files kept in iCloud are brought to this iPhone first. That can take a while." : "Each chapter is kept as soon as it is done.")
                        .font(.footnote)
                        .foregroundStyle(Color("Muted"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                Button("Stop") { adder.stop() }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
            } else {
                Button { pick(folder: false) } label: {
                    Label(empty ? "Add files" : "Add more files", systemImage: "plus")
                        .font(.headline)
                        .foregroundStyle(Color("Page"))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(Rectangle())
                }
                Button { pick(folder: true) } label: {
                    Label("Add a folder", systemImage: "folder").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
            }
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(Color.accentColor)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .background(Color("Page").ignoresSafeArea())
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
    }

    private func pick(folder: Bool) {
        folders = folder
        picking = true
    }

    // MARK: What came of it

    private var summary: String? {
        if let trouble = adder.trouble { return trouble }
        guard let a = adder.added else { return nil }
        let what = [
            a.chapters.isEmpty ? nil : AudioText.count(a.chapters.count, "chapter"),
            a.words.isEmpty ? nil : "words for \(a.words.count.formatted())",
        ].compactMap { $0 }.joined(separator: ", ")
        let start = a.stopped ? "Stopped. " : ""
        if !what.isEmpty { return "\(start)Added \(what)." }
        if !a.covers.isEmpty { return "\(start)Added the picture." }
        return a.stopped ? "Stopped. Nothing was added." : "Nothing in those files could be used."
    }

    @ViewBuilder private var report: some View {
        if !adder.busy, let summary {
            Section {
                Text(summary).font(.headline).foregroundStyle(Color("Ink"))
                if let left = adder.added?.leftOut, !left.isEmpty {
                    DisclosureGroup("\(AudioText.count(left.count, "file")) left out") {
                        ForEach(Added.Why.allCases, id: \.self) { why in
                            let these = left.filter { $0.why == why }.map(\.name)
                            if !these.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(Self.say(why)).foregroundStyle(Color("Ink"))
                                    Text(these.prefix(20).joined(separator: ", ") + (these.count > 20 ? " and \((these.count - 20).formatted()) more" : "")).foregroundStyle(Color("Muted"))
                                }
                                .font(.subheadline)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    .foregroundStyle(Color("Ink"))
                }
            }
            .listRowBackground(Color("SurfaceRaised"))
        }
    }

    private static func say(_ why: Added.Why) -> String {
        switch why {
        case .unnamed: "The name does not say which chapter it is. Name each recording by its book and chapter, such as John 3.mp3."
        case .unnamedPicture: "Name a picture cover.jpg, or after its book, such as John.jpg."
        case .otherKind: "This kind of file cannot be used here. Recordings should be MP3 or M4A, words VTT or SRT, and pictures JPG or PNG."
        case .noRecording: "There is no recording here for it to go with. Add it together with the recording."
        case .cannotPlay: "This iPhone cannot play it. An MP3 or M4A file plays everywhere."
        case .damaged: "The file could not be read. It may be damaged or cut short."
        case .locked: "It is locked with a password. Make the zip again without one."
        case .zipInZip: "It is a zip inside a zip. Open the outer one in Files, then add the ones inside."
        }
    }

    // MARK: Names

    private func naming(open: Bool) -> some View {
        Section {
            Naming(open: open)
        } footer: {
            Text("Add recordings you own or may use.").foregroundStyle(Color("Muted"))
        }
        .listRowBackground(Color("SurfaceRaised"))
    }
}

private struct Naming: View {
    @State var open: Bool

    var body: some View {
        DisclosureGroup("How to name the files", isExpanded: $open) {
            line("Audio", "the book and chapter, such as John 3.mp3 or John 3.m4a.")
            line("Words", "a caption file with the same name, such as John 3.vtt or John 3.srt. The lines light up as they are read. With the verse above each time, such as 3:16, the verse lights up in the chapter too.")
            line("Picture", "cover.jpg, added together with the audio.")
            Text("A zip of these for each book is easiest.").font(.subheadline).foregroundStyle(Color("Ink"))
        }
        .foregroundStyle(Color("Ink"))
    }

    private func line(_ name: String, _ text: String) -> some View {
        (Text("\(name): ").bold() + Text(text)).font(.subheadline).foregroundStyle(Color("Ink"))
    }
}
