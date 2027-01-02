// The reader's own pages, over the page: a note, practicing a verse, and the list of it all.

import SwiftUI

enum MinePage: Hashable {
    case list
    /// The reader's note on a verse.
    case note(Int)
    /// Practicing the first of these; the rest are waiting after it.
    case practice([Passage])
    /// Hearing these read and saying them back, without a touch.
    case handsFree([Passage])

    var id: String {
        switch self {
        case .list: "mine"
        case .note(let v): "mine.note.\(v)"
        case .practice(let v): "mine.practice.\(v.first?.verse ?? 0)"
        case .handsFree(let v): "mine.aloud.\(v.first?.verse ?? 0)"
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
                PracticePage(passages: v)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
            }
        case .handsFree(let v): NavigationStack { HandsFreePage(passages: v) }
        }
    }
}

/// Where what the reader keeps is, or that the phone would not keep it.
struct WhereKept: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.mine.keeps {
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
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var isLargeType
    @State private var text = ""
    /// The note as it was when the page opened.
    @State private var was: MineKept.Note?
    @State private var isReady = false
    @State private var asks = false
    /// Deleted: what the keyboard may still put in as it closes does not bring it back.
    @State private var isGone = false
    @FocusState private var writing: Bool

    var body: some View {
        let id = app.atlas.osis(verse), mine = app.mine
        // On its side, over the keyboard, the phone has room for the note alone, and Done beside it.
        let isLow = writing && height == .compact
        VStack(alignment: .leading, spacing: 14) {
            if !isLow {
                Text(app.atlas.bsb[verse].isEmpty ? omittedVerse : app.atlas.bsb[verse])
                    .scripture(scale: 0.85).foregroundStyle(Color(mine.kept.highlights[id] == nil ? "Muted" : "Ink"))
                    .tinted(mine.kept.highlights[id]?.color)
                    // It gives way to what is written on it.
                    .lineLimit(isLargeType ? 2 : 6)
            }
            HStack(spacing: 12) {
                // It scrolls by itself, so that the line being written is always in sight.
                TextEditor(text: Binding { text } set: { new in
                    text = new
                    if isReady, !isGone { mine.write(id, new) }
                })
                .font(.body)
                .foregroundStyle(Color("Ink"))
                .scrollContentBackground(.hidden)
                .focused($writing)
                .accessibilityLabel("Your note on \(app.atlas.label(verse))")
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .frame(minHeight: height == .compact ? 44 : 110)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Write your own note").foregroundStyle(Color("Muted")).padding(.horizontal, 14).padding(.vertical, 12).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 14).fill(Color("Surface")))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color("Hairline")))
                if isLow { Button("Done") { dismiss() }.buttonStyle(BigKey(main: true)) }
            }
            if !isLow, !mine.keeps || !writing || !isLargeType { WhereKept() }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: 680, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .background(Color("Page"))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Over the keyboard, by the thumb.
            if !isLow {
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
        }
        .navigationTitle(app.atlas.label(verse))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete your note on \(app.atlas.label(verse))?", isPresented: $asks, titleVisibility: .visible) {
            Button("Delete note", role: .destructive) {
                isGone = true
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
        .onDisappear {
            // Erased by hand: the way back is offered as for Delete.
            if let was, mine.kept.notes[id] == nil, mine.undo == nil { mine.removeNote(id, was: was) }
        }
        .presentationDragIndicator(.visible)
    }
}
