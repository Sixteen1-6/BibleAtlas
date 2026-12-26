// Any chapter in two taps: a book, then its number. The chapters open right
// under the book, and the book on the page is open to begin with.

import SwiftUI

struct BookPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pickChapter) private var pick
    @Environment(\.dismiss) private var dismiss
    @State private var old: Bool?
    @State private var chosen: Int?
    /// Taps on the side already showing: back to its first book.
    @State private var again = 0

    var body: some View {
        Shelf(old: old ?? app.atlas.books[app.place.book].isOldTestament, open: chosen ?? app.place.book, again: again, choose: choose)
            .background(Color("Surface"))
            .safeAreaInset(edge: .bottom, spacing: 0) { testaments }
            .presentationDetents([.fraction(0.72), .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Color("Surface"))
    }

    private func choose(_ b: Int) {
        // A book of one chapter needs no second tap.
        if app.atlas.books[b].chapters.count == 1 { app.open(Place(book: b, chapter: 1), or: pick) } else { chosen = b }
    }

    private var testaments: some View {
        let isOld = old ?? app.atlas.books[app.place.book].isOldTestament
        return HStack(spacing: 4) {
            ForEach([true, false], id: \.self) { side in
                Button { if side == isOld { again += 1 } else { old = side } } label: {
                    Text(side ? "Old Testament" : "New Testament")
                        .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(Color(side == isOld ? "Ink" : "Muted"))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if side == isOld { Capsule().fill(Color("AccentSoft")) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(side == isOld ? .isSelected : [])
            }
            Button("Done") { dismiss() }
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .padding(4)
        .background(Capsule().fill(Color("SurfaceRaised")).overlay(Capsule().strokeBorder(Color("Hairline"))))
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(Color("Surface").ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Places the list can go to. Books and chapters are both numbers, so each says which it is.
private enum Spot: Hashable {
    case books(Int)
    case chapter(Int)
}

private struct Shelf: View {
    let old: Bool
    let open: Int
    let again: Int
    let choose: (Int) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let books = app.atlas.books
        let across = typeSize >= .accessibility1 ? 1 : typeSize >= .xLarge ? 2 : 3
        let all = books.indices.filter { books[$0].isOldTestament == old }
        let rows = stride(from: 0, to: all.count, by: across).map { Array(all[$0..<min($0 + across, all.count)]) }
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(rows, id: \.first) { row in
                        VStack(spacing: 8) {
                            HStack(spacing: 8) {
                                ForEach(row, id: \.self) { b in bookKey(b) }
                                // A short last row keeps the width of the others.
                                ForEach(row.count..<max(across, row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                            }
                            if row.contains(open) { Chapters(book: open) }
                        }
                        .id(Spot.books(row[0]))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            // Clear of the handle at the top of the sheet.
            .padding(.top, 22)
            .onChange(of: open, initial: true) { was, now in
                guard let row = rows.first(where: { $0.contains(now) }) else { return }
                // A late psalm is far below its book's name: come up at the psalm instead.
                if was == now, now == app.place.book, app.place.chapter > (across == 1 ? 12 : 40) {
                    proxy.scrollTo(Spot.chapter(app.place.chapter), anchor: .center)
                    return
                }
                withAnimation(still || was == now ? nil : .easeInOut(duration: 0.25)) { proxy.scrollTo(Spot.books(row[0]), anchor: .top) }
            }
            .onChange(of: again) {
                withAnimation(still ? nil : .easeInOut(duration: 0.25)) { proxy.scrollTo(Spot.books(rows[0][0]), anchor: .top) }
            }
            .onChange(of: old) {
                proxy.scrollTo(Spot.books(rows.first { $0.contains(open) }?[0] ?? rows[0][0]), anchor: .top)
            }
        }
    }

    private func bookKey(_ b: Int) -> some View {
        let isOpen = b == open
        return Button { choose(b) } label: {
            Text(app.atlas.books[b].name)
                .font(.subheadline.weight(isOpen ? .semibold : .regular))
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(Color("Ink"))
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(isOpen ? "AccentSoft" : "SurfaceRaised")))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color("Hairline")))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

private struct Chapters: View {
    let book: Int
    @Environment(AppModel.self) private var app
    @Environment(\.pickChapter) private var pick
    @ScaledMetric(relativeTo: .body) private var least: CGFloat = 48

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: min(least, 90)), spacing: 6)], spacing: 6) {
            ForEach(1...app.atlas.books[book].chapters.count, id: \.self) { c in
                let here = app.place == Place(book: book, chapter: c)
                Button { app.open(Place(book: book, chapter: c), or: pick) } label: {
                    Text("\(c)")
                        .font(.body.weight(here ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(here ? Color("Page") : Color("Ink"))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(RoundedRectangle(cornerRadius: 10).fill(here ? Color.accentColor : Color("Page")))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.atlas.title(Place(book: book, chapter: c)))
                .accessibilityAddTraits(here ? .isSelected : [])
                .id(Spot.chapter(c))
            }
        }
        .padding(.bottom, 8)
    }
}
