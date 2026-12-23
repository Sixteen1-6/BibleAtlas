// The reader's own pages, over the page: a note, practicing a verse, and the list of it all.

import SwiftUI

enum MinePage: Hashable {
    case list
    /// The reader's note on a verse.
    case note(Int)
    /// Practicing the first of these verses; the rest are waiting after it.
    case practice([Int])

    var id: String {
        switch self {
        case .list: "mine"
        case .note(let v): "mine.note.\(v)"
        case .practice(let v): "mine.practice.\(v.first ?? 0)"
        }
    }
}

struct MineSheet: View {
    let page: MinePage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch page {
        case .list: MineList()
        case .note(let v): NavigationStack { OwnNotePage(verse: v) }
        case .practice(let v):
            NavigationStack {
                PracticePage(verses: v)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
            }
        }
    }
}

/// Where what the reader keeps is, or that the phone would not keep it.
struct WhereKept: View {
    var body: some View {
        if MineStore.shared.keeps {
            Text("Kept only on this iPhone.").font(.footnote).foregroundStyle(Color("Muted"))
        } else {
            Text("This iPhone is not letting the app keep anything, so this will be gone when the app closes. It may be out of room.")
                .font(.footnote.weight(.semibold)).foregroundStyle(Color("Ink"))
        }
    }
}

/// The reader's own note on a verse, kept as it is typed.
struct OwnNotePage: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @State private var text = ""
    /// The note as it was when the page opened.
    @State private var was: MineKept.Note?
    @State private var isReady = false
    @State private var asks = false
    @FocusState private var writing: Bool

    var body: some View {
        let id = app.atlas.osis(verse), mine = MineStore.shared
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(app.atlas.bsb[verse].isEmpty ? omittedVerse : app.atlas.bsb[verse])
                    .scripture(scale: 0.85).foregroundStyle(Color(mine.kept.highlights[id] == nil ? "Muted" : "Ink"))
                    .tinted(mine.kept.highlights[id]?.color)
                    // A long verse leaves room for what is written on it.
                    .lineLimit(isLargeType ? 2 : 6)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("Write your own note", text: $text, axis: .vertical)
                    .lineLimit(4...)
                    .font(.body)
                    .foregroundStyle(Color("Ink"))
                    .focused($writing)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color("Surface")))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color("Hairline")))
                    .contentShape(Rectangle())
                    .onTapGesture { writing = true }
                    .accessibilityLabel("Your note on \(app.atlas.label(verse))")
                WhereKept()
            }
            .padding(20)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Over the keyboard, by the thumb.
            HStack(spacing: 12) {
                if mine.kept.notes[id] != nil {
                    Button("Delete") { asks = true }.buttonStyle(BigKey())
                }
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: true))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            .background(Color("Page"))
        }
        .navigationTitle(app.atlas.label(verse))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete your note on \(app.atlas.label(verse))?", isPresented: $asks, titleVisibility: .visible) {
            Button("Delete note", role: .destructive) {
                mine.removeNote(id)
                dismiss()
            }
        }
        .onAppear {
            guard !isReady else { return }
            was = mine.kept.notes[id]
            text = was?.text ?? ""
            isReady = true
            // An old note is there to be read first; a new one to be written.
            if was == nil { writing = true }
        }
        .onChange(of: text) { if isReady { mine.write(id, text) } }
        .onDisappear {
            // Erased by hand: the way back is offered as for Delete.
            if let was, mine.kept.notes[id] == nil, mine.undo == nil { mine.removeNote(id, was: was) }
        }
        .presentationDragIndicator(.visible)
    }
}
