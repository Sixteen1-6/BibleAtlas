// The chapter on the page, with its neighbours a swipe away.

import SwiftUI

struct ReaderScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    var body: some View {
        Pager(place: app.place, app: app, player: player)
            .onChange(of: player.now) { old, new in
                // The page goes on with the reading only if it was on the chapter being read.
                guard let new, let old, old == app.place else { return }
                app.arriveAt = nil
                app.place = new
            }
            .onAppear { appearance.apply() }
            .onChange(of: appearance) { appearance.apply() }
            // The first verse tapped then finds its links and themes ready.
            .task { _ = await VerseFacts.of(0, in: app.atlas) }
    }
}

/// UIPageViewController keeps only this chapter and the two beside it, and
/// already knows a sideways swipe from an up and down one.
private struct Pager: UIViewControllerRepresentable {
    let place: Place
    let app: AppModel
    let player: Player

    func makeCoordinator() -> Coordinator { Coordinator(app: app, player: player) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pages = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 12])
        pages.dataSource = context.coordinator
        pages.delegate = context.coordinator
        pages.view.backgroundColor = UIColor(named: "Page")
        return pages
    }

    func updateUIViewController(_ pages: UIPageViewController, context: Context) {
        context.coordinator.show(place, in: pages)
    }

    final class Page: UIHostingController<AnyView> {
        let place: Place
        init(_ place: Place, app: AppModel, player: Player) {
            self.place = place
            super.init(rootView: AnyView(ChapterPage(place: place).environment(app).environment(player).tint(Color.accentColor)))
            view.backgroundColor = UIColor(named: "Page")
        }
        @available(*, unavailable) required dynamic init?(coder: NSCoder) { fatalError() }
    }

    @MainActor final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        private let app: AppModel
        private let player: Player
        private var turning = false

        init(app: AppModel, player: Player) {
            self.app = app
            self.player = player
        }

        func show(_ place: Place, in pages: UIPageViewController) {
            // A page set in the middle of a swipe would leave the wrong neighbours in place.
            if turning, moving(pages) { return }
            turning = false
            guard (pages.viewControllers?.first as? Page)?.place != place else { return }
            pages.setViewControllers([Page(place, app: app, player: player)], direction: .forward, animated: false)
        }

        /// Whether a swipe is still under way. UIKit does not always say that a very
        /// quick one ended, and the arrows must go on working after it.
        private func moving(_ pages: UIPageViewController) -> Bool {
            pages.view.subviews.lazy.compactMap { $0 as? UIScrollView }.contains { $0.isTracking || $0.isDragging || $0.isDecelerating }
        }

        private func beside(_ page: UIViewController, _ step: Int) -> UIViewController? {
            guard let page = page as? Page, let next = app.atlas.chapter(page.place, step: step) else { return nil }
            return Page(next, app: app, player: player)
        }

        func pageViewController(_: UIPageViewController, viewControllerBefore page: UIViewController) -> UIViewController? { beside(page, -1) }
        func pageViewController(_: UIPageViewController, viewControllerAfter page: UIViewController) -> UIViewController? { beside(page, 1) }

        func pageViewController(_: UIPageViewController, willTransitionTo _: [UIViewController]) { turning = true }

        func pageViewController(_ pages: UIPageViewController, didFinishAnimating _: Bool, previousViewControllers _: [UIViewController], transitionCompleted done: Bool) {
            turning = false
            if done, let page = pages.viewControllers?.first as? Page, page.place != app.place {
                app.arriveAt = nil
                app.place = page.place
            } else {
                // The chapter may have changed under a swipe that was let go.
                show(app.place, in: pages)
            }
        }
    }
}
