// Everything the reader keeps, in one place: the verses being learned, the notes and the
// highlights, each a tap from its verse, and the way to save a copy or bring one back.

import SwiftUI

struct MineList: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @State private var way: [MinePage] = []
    @State private var picking = false
    /// What became of a file the reader chose, when nothing came of it.
    @State private var trouble: String?
    /// The verse whose note is about to be deleted.
    @State private var deleting: Int?

    private var mine: MineStore { app.mine }

    var body: some View {
        let learning = MineCopy.passages(mine.kept.learning.keys, app.atlas)
        let notes = MineCopy.inOrder(mine.kept.notes.keys, app.atlas)
        let highlights = MineCopy.inOrder(mine.kept.highlights.keys, app.atlas)
        let isBare = learning.isEmpty && notes.isEmpty && highlights.isEmpty
        NavigationStack(path: $way) {
            List {
                if isBare { start }
                if !learning.isEmpty {
                    Section {
                        ForEach(learning, id: \.id) { learned($0.id, $0.passage) }
                        let due = mine.due.compactMap { app.atlas.passage(named: $0) }
                        if due.count > 1 {
                            Button { way = [.practice(due)] } label: { Text("Practice all \(due.count) that are ready").frame(maxWidth: .infinity) }
                                .buttonStyle(BigKey(main: true))
                                .listRowSeparator(.hidden)
                        }
                        // Those that are ready, or all of them when none is.
                        Button { way = [.handsFree(due.isEmpty ? learning.filter { mine.kept.cover(of: $0.id) == nil }.map(\.passage) : due)] } label: {
                            Label("Hear and repeat, hands-free", systemImage: "headphones").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BigKey())
                        .listRowSeparator(.hidden)
                    } header: { Heading("Verses you are memorizing").textCase(nil) }
                    .listRowBackground(Color("Surface"))
                }
                if !notes.isEmpty {
                    Section {
                        ForEach(notes, id: \.id) { written($0.id, $0.verse) }
                    } header: { Heading("Your notes").textCase(nil) }
                    .listRowBackground(Color("Surface"))
                }
                if !highlights.isEmpty {
                    Section {
                        ForEach(highlights, id: \.id) { lit($0.id, $0.verse) }
                    } header: { Heading("Your highlights").textCase(nil) }
                    .listRowBackground(Color("Surface"))
                }
                copies(isBare)
            }
            .scrollContentBackground(.hidden)
            .background(Color("Page"))
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    UndoRow()
                    Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }
                        .buttonStyle(BigKey())
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .frame(maxWidth: 680)
                        .frame(maxWidth: .infinity)
                        .background { Color("Page").ignoresSafeArea() }
                }
            }
            .navigationTitle("Your verses and notes")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: MinePage.self) { page in
                switch page {
                case .list: EmptyView()
                case .note(let v): OwnNotePage(verse: v)
                case .practice(let v): PracticePage(passages: v)
                case .handsFree(let v): HandsFreePage(passages: v)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.plainText, .json]) { bring($0) }
        .alert("Nothing was brought back", isPresented: Binding { trouble != nil } set: { if !$0 { trouble = nil } }) {
            Button("OK") {}
        } message: { Text(trouble ?? "") }
        .confirmationDialog(deleting.map { "Delete your note on \(app.atlas.label($0))?" } ?? "", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, titleVisibility: .visible) {
            Button("Delete note", role: .destructive) { if let v = deleting { withAnimation { mine.removeNote(app.atlas.osis(v)) } } }
        }
    }

    /// Before anything is kept: a verse to begin with, and how the rest is done.
    private var start: some View {
        let verse = app.atlas.verse(named: "Ps.119.11")!
        return Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(app.atlas.label(verse)).font(.subheadline.weight(.semibold)).foregroundStyle(Color("LinkBlue"))
                Text(app.atlas.bsb[verse]).scripture().foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
                Button { way = [.practice([Passage(verse: verse)])] } label: { Label("Learn this verse by heart", systemImage: "text.badge.checkmark").frame(maxWidth: .infinity) }
                    .buttonStyle(BigKey(main: true))
                    .padding(.top, 6)
            }
            .padding(.vertical, 8)
            Label {
                Text("On the page, tap any verse and then this key to highlight it, write a note on it or memorize it. They are all listed here.")
                    .font(.subheadline).foregroundStyle(Color("Ink"))
            } icon: { Image(systemName: "highlighter").foregroundStyle(Color.accentColor) }
                .padding(.vertical, 4)
        }
        .listRowBackground(Color("Surface"))
    }

    // MARK: Rows

    private func learned(_ id: String, _ p: Passage) -> some View {
        row(p) {
            Text(when(id))
                .font(.subheadline).foregroundStyle(Color("Muted"))
        } keys: {
            Button { way = [.practice([p])] } label: {
                Text("Practice").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor).frame(minHeight: 44).contentShape(Rectangle())
            }
                .accessibilityLabel("Practice \(app.atlas.label(p))")
            more(p) {
                Button("Take off your list", systemImage: "minus.circle") { withAnimation { mine.removeLearning(id) } }
            }
        }
    }

    /// When it comes back, or the passage that brings it back.
    private func when(_ id: String) -> String {
        if let whole = mine.kept.cover(of: id).flatMap({ app.atlas.passage(named: $0) }) { return "Part of \(app.atlas.label(whole))" }
        return mine.kept.learning[id].map { MineDays.isDue(mine.today)($0.due) ? "Ready to practice" : "Comes back \(MineDays.words($0.due, today: mine.today))" } ?? ""
    }

    private func written(_ id: String, _ verse: Int) -> some View {
        row(Passage(verse: verse)) {
            Text(mine.kept.notes[id]?.text ?? "").font(.body).foregroundStyle(Color("Ink")).lineLimit(6)
        } keys: {
            more(Passage(verse: verse)) {
                Button("Edit your note", systemImage: "pencil") { way = [.note(verse)] }
                Button("Delete note", systemImage: "trash", role: .destructive) { deleting = verse }
            }
        }
    }

    private func lit(_ id: String, _ verse: Int) -> some View {
        row(Passage(verse: verse)) {
            Text(app.atlas.words(verse)).scripture(scale: 0.8).foregroundStyle(Color("Ink")).lineLimit(app.atlas.startsPsalm(verse) ? 8 : 3)
                .tinted(mine.kept.highlights[id]?.color)
                .accessibilityLabel("\(app.atlas.words(verse)) \(MineColors.name(mine.kept.highlights[id]?.color ?? ""))")
        } keys: {
            more(Passage(verse: verse)) {
                Button("Remove highlight", systemImage: "minus.circle") { withAnimation { mine.removeHighlight(id) } }
            }
        }
    }

    /// The verse's name and what is kept on it, one key to the verse, and the keys beside it.
    private func row(_ p: Passage, @ViewBuilder about: () -> some View, @ViewBuilder keys: () -> some View) -> some View {
        // Beside very large words the keys would leave no room for them.
        let across = isLargeType ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 6))
        return across {
            Button { open(p.verse) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.atlas.label(p)).font(.body.weight(.semibold)).foregroundStyle(Color("LinkBlue"))
                    about()
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the verse")
            HStack(spacing: isLargeType ? 24 : 6) { keys() }
        }
        // Two keys in one row would both answer to a tap anywhere on it.
        .buttonStyle(.borderless)
    }

    private func more(_ p: Passage, @ViewBuilder _ keys: () -> some View) -> some View {
        Menu(content: keys) {
            Image(systemName: "ellipsis").font(.body).foregroundStyle(Color("Muted")).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("More for \(app.atlas.label(p))")
    }

    private func open(_ verse: Int) {
        app.open(verse: verse)
        // Lit, with its bar and the key to its colors, note and practice.
        if app.focus != verse { app.tap(verse) }
    }

    // MARK: Copies

    private func copies(_ isBare: Bool) -> some View {
        Section {
            if !mine.kept.isEmpty {
                ShareLink(item: MineCopyFile(kept: mine.kept, atlas: app.atlas), preview: SharePreview("My verses and notes")) {
                    Label("Save a copy", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                }
            }
            Button { picking = true } label: {
                Label("Bring back a saved copy", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            }
            if let old = mine.aside {
                ShareLink(item: old) {
                    Label("Save the file that could not be read", systemImage: "doc.badge.ellipsis").frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                WhereKept()
                if mine.aside != nil {
                    Text("Some of what was kept here could not be read. That file was put aside and nothing in it was thrown away.").foregroundStyle(Color("Ink"))
                }
                Text(isBare ? "A copy saved here, or at everyversemap.com, can be brought back." : "It is part of the phone’s own backup. Deleting the app deletes it, so save a copy of anything you want to keep. Bringing back a copy adds to what is here.")
                    .foregroundStyle(Color("Muted"))
            }
        }
        .foregroundStyle(Color.accentColor)
        .listRowBackground(Color("Surface"))
    }

    private func bring(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let isOurs = url.startAccessingSecurityScopedResource()
        defer { if isOurs { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let copy = MineCopy.read(data, app.atlas) else {
            trouble = "This is not a copy saved from Bible Atlas, or there is nothing in it."
            return
        }
        withAnimation { if mine.bringBack(copy) == 0 { trouble = "Everything in this copy is here already." } }
    }
}
