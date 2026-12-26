import SwiftUI
import XCTest
@testable import BibleAtlas

/// The steps of a verse's screens, with this page first.
private struct Stack<Page: View>: View {
    @ViewBuilder let page: Page
    @State private var way = Way()
    var body: some View { StepStack(verse: 0, way: $way) { page } }
}

/// The pages as a reader meets them: put on the screen, and their keys pressed
/// the way VoiceOver presses them.
@MainActor class PageTestCase: XCTestCase {
    var window: UIWindow!
    private var wasOpen = false

    /// SwiftUI makes what VoiceOver finds only while something listens for it, which on
    /// a simulator that was never driven by touches nothing does.
    private static func listen(_ on: Bool) {
        typealias Switch = @convention(c) (Bool) -> Void
        guard let lib = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW), let s = dlsym(lib, "_AXSSetAutomationEnabled") else { return }
        unsafeBitCast(s, to: Switch.self)(on)
    }

    override func setUp() async throws {
        wasOpen = Commentary.shared.isOpen
        Self.listen(true)
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        Self.listen(false)
        if wasOpen { Commentary.shared.finish() } else { Commentary.shared.close() }
    }

    func show(_ page: some View, _ depth: Depth = .study) async throws -> AppModel {
        let defaults = UserDefaults(suiteName: "note-pages")!
        defaults.removePersistentDomain(forName: "note-pages")
        let app = AppModel(atlas: try await AtlasTests.atlas(), defaults: defaults)
        app.depth = depth
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Stack { page }.environment(app))
        window.makeKeyAndVisible()
        return app
    }

    /// What VoiceOver finds on the screen, the page on top only.
    func said() -> [NSObject] {
        var top: UIViewController = window.rootViewController!
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        var out: [NSObject] = []
        func walk(_ x: NSObject) {
            if let v = x as? UIView, v.isHidden || v.alpha == 0 || v.accessibilityElementsHidden { return }
            if x.isAccessibilityElement { out.append(x) }
            let inside = x.accessibilityElements as? [NSObject] ?? (0..<max(0, x.accessibilityElementCount() == NSNotFound ? 0 : x.accessibilityElementCount())).compactMap { x.accessibilityElement(at: $0) as? NSObject }
            if !inside.isEmpty { inside.forEach(walk) } else if let v = x as? UIView { v.subviews.forEach(walk) }
        }
        walk(top.view)
        return out
    }

    func find(_ words: String, file: StaticString = #filePath, line: UInt = #line) async throws -> NSObject {
        for _ in 0..<60 {
            // The search field's own words have "Manna" in them too: a key by that very name first.
            let all = said()
            if let x = all.first(where: { $0.accessibilityLabel == words }) ?? all.first(where: { $0.accessibilityLabel?.contains(words) == true }) { return x }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("No \(words) in \(said().map { $0.accessibilityLabel ?? "" })", file: file, line: line)
        throw AtlasError(words)
    }

    func press(_ words: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let key = try await find(words, file: file, line: line)
        XCTAssertTrue(key.accessibilityActivate(), words, file: file, line: line)
    }

    func isThere(_ words: String) -> Bool { said().contains { $0.accessibilityLabel?.contains(words) == true } }

    /// The whole app, as on a first visit.
    func shown() async throws -> (AppModel, UIWindow) {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "note-pages"))
        defaults.removePersistentDomain(forName: "note-pages")
        let app = AppModel(atlas: try await AtlasTests.atlas(), defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView().environment(app).environment(Player.shared))
        window.isHidden = false
        self.window = window
        return (app, window)
    }

    /// The screen has to have been drawn between two taps, as it is under a thumb.
    func drawn() async throws { try await Task.sleep(for: .milliseconds(300)) }

    @nonobjc func until(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<200 { if done() { return }; try await Task.sleep(for: .milliseconds(50)) }
        XCTFail(what)
    }
}
