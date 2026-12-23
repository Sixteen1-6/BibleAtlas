// How a page was left: how far down it was, and what was open on it. A verse that is
// followed from a page takes its screens away, and the way back brings the page up
// again as it was, not at its start.

import SwiftUI

/// One page. Nothing is drawn from it: a page reads it when it comes up.
final class LeftPage {
    fileprivate var y: CGFloat = 0
    fileprivate var values: [String: Any] = [:]
    /// The row of a list that was followed, to come back to.
    var row: Int?

    /// Its next words start at the top again.
    func toTop() { y = 0 }
}

/// The pages of a way, and the one it starts from.
final class LeftPages {
    let start = LeftPage()
    private var pages: [VerseStep: LeftPage] = [:]

    func page(_ s: VerseStep) -> LeftPage {
        if let p = pages[s] { return p }
        let p = LeftPage()
        pages[s] = p
        return p
    }

    func forget(_ s: VerseStep) { pages[s] = nil }
}

/// Something the reader opened or picked on a page, there again when the page is gone back to.
@MainActor @propertyWrapper struct Stays<Value>: DynamicProperty {
    private struct Held { let value: Value }
    @Environment(\.steps) private var steps
    @State private var now: Held?
    private let name: String
    private let start: Value

    /// `name` tells it from what else is open on the same page.
    init(wrappedValue: Value, _ name: String) {
        start = wrappedValue
        self.name = name
    }

    var wrappedValue: Value {
        get { (now ?? steps.left?.values[name] as? Held)?.value ?? start }
        nonmutating set {
            now = Held(value: newValue)
            steps.left?.values[name] = now
        }
    }
    var projectedValue: Binding<Value> { Binding { wrappedValue } set: { wrappedValue = $0 } }
}

/// Moves a page until all of one of its parts is in view.
struct Reveal: Equatable {
    fileprivate let page: ScrollViewProxy

    @MainActor func callAsFunction(_ id: String) {
        Task {
            // Once it has been laid out.
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(.snappy(duration: 0.25)) { page.scrollTo(id) }
        }
    }

    /// A page has the same one for as long as it is up.
    static func == (_: Self, _: Self) -> Bool { true }
}

extension EnvironmentValues {
    @Entry var reveal: Reveal?
}

extension View {
    /// A page's scroll view, which comes back where it was left.
    func keepsPlace() -> some View { modifier(KeepsPlace()) }
}

private struct KeepsPlace: ViewModifier {
    @Environment(\.steps) private var steps
    @State private var position = ScrollPosition(edge: .top)
    /// Where it was, until it is there again: its words are read first, and it grows as they come.
    @State private var aim: CGFloat?
    /// The phone tells where a new page is before `aim` is set, and that is not where it was left.
    @State private var isUp = false

    /// How far down it is, and how far it goes.
    private struct Place: Equatable { let y: CGFloat, end: CGFloat }

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .environment(\.reveal, Reveal(page: proxy))
                .scrollPosition($position)
        }
        .onChange(of: steps.left.map(ObjectIdentifier.init), initial: true) {
            isUp = true
            guard let y = steps.left?.y, y > 0 else { return aim = nil }
            aim = y
            position.scrollTo(y: y)
        }
        .onScrollGeometryChange(for: Place.self) { g in
            Place(y: g.contentOffset.y + g.contentInsets.top, end: g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom - g.containerSize.height)
        } action: { _, now in
            if let aim {
                if now.end >= aim - 1, abs(now.y - aim) > 1 { position.scrollTo(y: aim) }
            } else if isUp {
                steps.left?.y = now.y
            }
        }
        // The reader's own thumb comes first.
        .onScrollPhaseChange { _, phase in if phase == .interacting { aim = nil } }
        .task(id: aim) {
            guard aim != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { aim = nil }
        }
    }
}
