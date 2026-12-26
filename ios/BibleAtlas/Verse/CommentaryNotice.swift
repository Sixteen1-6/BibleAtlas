// The commentary notice: two big, calm pages before the reader first sees
// people's words about the Bible. Page 1 says this is commentary, not God's
// Word; page 2 asks them to check it against the Bible, in the words of Acts
// 17:11. It never opens by itself: only a tap asks. Finishing it opens every
// kind of commentary on this phone; "Not now" leaves it closed. The words are
// the site's (web/src/ui/commentary/Notice.tsx and state.ts), held to it by
// WritersTests.

import SwiftUI

/// Whether commentary is open on this phone: the reader finished the notice.
@MainActor @Observable
final class Commentary {
    static let shared = Commentary()
    static let key = "atlas.commentary"
    /// The version of the notice that was finished. Raise it if the words ever change enough to ask again.
    static let version = "1"

    private(set) var isOpen: Bool
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isOpen = defaults.string(forKey: Self.key) == Self.version
    }

    func finish() {
        defaults.set(Self.version, forKey: Self.key)
        isOpen = true
    }

    /// "Close commentary again": the notice comes again next time.
    func close() {
        defaults.removeObject(forKey: Self.key)
        isOpen = false
    }
}

/// Which page is up. Two pages must mean two looks, so a press in the first
/// moments of a page does nothing, and a double tap on "Next" goes no further.
struct NoticePages {
    static let settle = Duration.milliseconds(800)
    private(set) var page = 1
    private var shown: ContinuousClock.Instant

    init(now: ContinuousClock.Instant = .now) { shown = now }

    /// Page 1 comes up, or comes back.
    mutating func appeared(_ now: ContinuousClock.Instant = .now) { shown = now }

    func settled(_ now: ContinuousClock.Instant = .now) -> Bool { now - shown >= Self.settle }

    /// Turn to a page, if the one that is up has been looked at.
    @discardableResult mutating func turn(to p: Int, _ now: ContinuousClock.Instant = .now) -> Bool {
        guard settled(now), p != page else { return false }
        page = p
        shown = now
        return true
    }
}

enum NoticeWords {
    static let title = ["This is commentary, not God’s Word", "Check it with the Bible"]
    static let bible = ["The Bible", "God’s Word"]
    static let commentary = ["Commentary", "People’s words about the Bible"]
    static let people = "What you are about to read was written by people. It can help you understand the Bible, but it is not the Bible."
    static let test = "Test what you read against the Bible, as the people of Berea did:"
    static let place = "Acts 17:11, Berean Standard Bible"
    static let trust = "If anything here disagrees with the Bible, trust the Bible."
    static func leave(review: Bool) -> String { review ? "Close" : "Not now" }
    static func done(review: Bool) -> String { review ? "I understand" : "I understand. Show the commentary" }

    /// Acts 17:11, from the BSB.
    static func bereans(_ atlas: Atlas) -> String {
        let acts = atlas.books.firstIndex { $0.osis == "Acts" } ?? 43
        return "“\(atlas.bsb[atlas.verse(Place(book: acts, chapter: 17), 11)])”"
    }
}

extension View {
    /// The notice, over everything. `then` runs once it has closed, with whether it was finished.
    func commentaryNotice(isPresented: Binding<Bool>, then: @escaping (Bool) -> Void = { _ in }) -> some View {
        modifier(NoticeCover(shown: isPresented, then: then))
    }
}

private struct NoticeCover: ViewModifier {
    @Binding var shown: Bool
    let then: (Bool) -> Void
    @State private var finished = false

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $shown) {
            then(finished)
            finished = false
        } content: {
            CommentaryNotice(review: Commentary.shared.isOpen) { done in
                finished = done
                if done { Commentary.shared.finish() }
                shown = false
            }
        }
    }
}

struct CommentaryNotice: View {
    let end: (Bool) -> Void
    /// Seen again after it was finished. Settled as it opens, so finishing does not change its words on the way out.
    @State private var review: Bool
    @State private var pages = NoticePages()
    @State private var foot: CGFloat = 0
    /// The words go on below the bottom edge.
    @State private var below = false
    @AccessibilityFocusState private var onTitle: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var type

    init(review: Bool, end: @escaping (Bool) -> Void) {
        _review = State(initialValue: review)
        self.end = end
    }

    var body: some View {
        GeometryReader { g in
            ScrollViewReader { scroll in
                // One column: when the words do not fit, the keys come after them, never before.
                ScrollView {
                    VStack(spacing: 0) {
                        top.id("top")
                        page
                            .padding(.horizontal, 20)
                            .padding(.top, 22)
                            .padding(.bottom, 12)
                            .frame(maxWidth: 640, alignment: .leading)
                            .id(pages.page)
                            .transition(still ? .identity : .opacity.combined(with: .offset(x: 14)))
                        Spacer(minLength: 0)
                        keys.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { foot = $0 }
                    }
                    .frame(minHeight: g.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.maxY < $0.contentSize.height - foot + 28 } action: { below = $1 }
                .onChange(of: pages.page) {
                    scroll.scrollTo("top", anchor: .top)
                    onTitle = true
                }
            }
        }
        .overlay(alignment: .bottom) { if below { more } }
        .background(Color("Surface").ignoresSafeArea())
        .onAppear {
            pages.appeared()
            onTitle = true
        }
    }

    private var top: some View {
        HStack {
            HStack(spacing: 10) {
                Text("\(pages.page) of 2").font(.subheadline.weight(.semibold)).foregroundStyle(Color("Muted"))
                HStack(spacing: 6) {
                    ForEach([1, 2], id: \.self) { Circle().fill(pages.page == $0 ? Color.accentColor : Color("Hairline")).frame(width: 9, height: 9) }
                }
            }
            .accessibilityHidden(true)
            Spacer()
            Button { end(false) } label: {
                Text(NoticeWords.leave(review: review)).font(.body.weight(.semibold)).foregroundStyle(Color("Muted"))
                    .padding(.horizontal, 14).frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 20)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) { Color("Hairline").frame(height: 1) }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(NoticeWords.title[pages.page - 1])
                .font(.system(.title, design: .serif, weight: .semibold))
                .foregroundStyle(Color("Ink"))
                .accessibilityLabel("Page \(pages.page) of 2. \(NoticeWords.title[pages.page - 1])")
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($onTitle)
            if pages.page == 1 {
                let set = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                set {
                    box("book", NoticeWords.bible, isBible: true)
                    box("text.bubble", NoticeWords.commentary, isBible: false)
                }
                .fixedSize(horizontal: false, vertical: true)
                words(NoticeWords.people)
            } else {
                words(NoticeWords.test)
                VStack(alignment: .leading, spacing: 10) {
                    Text(NoticeWords.bereans(app.atlas)).font(.system(.title3, design: .serif)).lineSpacing(7).foregroundStyle(Color("Ink"))
                    Text(NoticeWords.place).font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                }
                .padding(.vertical, 16)
                .padding(.leading, 20)
                .padding(.trailing, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color("SurfaceRaised"))
                .overlay(alignment: .leading) { Color.accentColor.frame(width: 3) }
                .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: 10, topTrailingRadius: 10))
                .accessibilityElement(children: .combine)
                words(NoticeWords.trust).fontWeight(.semibold)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func words(_ s: String) -> some View {
        Text(s).font(.title3).lineSpacing(5).foregroundStyle(Color("Ink"))
    }

    private func box(_ icon: String, _ s: [String], isBible: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.title2).foregroundStyle(isBible ? Color.accentColor : Color("Muted")).frame(minHeight: 28).accessibilityHidden(true)
            Text(s[0]).font(.system(.title3, design: .serif, weight: .semibold)).foregroundStyle(Color("Ink")).minimumScaleFactor(0.8)
            Text(s[1]).font(.body).foregroundStyle(Color(isBible ? "Ink" : "Muted"))
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(isBible ? "AccentSoft" : "SurfaceRaised"))
        .overlay(alignment: .leading) { if isBible { Color.accentColor.frame(width: 4) } }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            if isBible { RoundedRectangle(cornerRadius: 12).strokeBorder(Color("Hairline")) } else {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color("Muted"), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "Back" stands where "Next" was, so a stray second tap goes back, not on.
    private var keys: some View {
        VStack(spacing: 12) {
            if pages.page == 1 {
                key("Next", main: true) { turn(2) }
            } else {
                key(NoticeWords.done(review: review), main: true) { if pages.settled() { end(true) } }
                key("Back", main: false) { turn(1) }
            }
        }
        .id(pages.page)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
    }

    private func turn(_ p: Int) {
        withAnimation(still ? nil : .easeOut(duration: 0.18)) { _ = pages.turn(to: p) }
    }

    private func key(_ name: String, main: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(name).frame(maxWidth: .infinity) }.buttonStyle(BigKey(main: main))
    }

    private var more: some View {
        Text("More below ↓")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color("Muted"))
            .frame(maxWidth: .infinity)
            .padding(.top, 44)
            .padding(.bottom, 8)
            .background(LinearGradient(colors: [Color("Surface").opacity(0), Color("Surface")], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.4)).ignoresSafeArea())
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
