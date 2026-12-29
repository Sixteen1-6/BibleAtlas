import SwiftUI
import XCTest
@testable import BibleAtlas

/// Temporary: pictures of Insights for a look, written where the Mac can read them.
@MainActor final class LooksTests: PageTestCase {
    private func snap(_ name: String) throws {
        let png = UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        try png.write(to: URL(fileURLWithPath: "/tmp/looks/\(name).png"))
    }

    private func scrollView(_ v: UIView) -> UIScrollView? {
        if let s = v as? UIScrollView, s.contentSize.height > s.bounds.height { return s }
        for x in v.subviews { if let s = scrollView(x) { return s } }
        return nil
    }

    private func pages(_ name: String, _ count: Int) async throws {
        for k in 0..<count {
            try snap("\(name)-\(k + 1)")
            guard let s = scrollView(window) else { return }
            let most = s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom
            if s.contentOffset.y >= most - 1 { return }
            s.setContentOffset(CGPoint(x: 0, y: min(s.contentOffset.y + s.bounds.height * 0.72, most)), animated: false)
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    func testLooks() async throws {
        var t = GuideStage.tally
        let at = Date(timeIntervalSinceNow: -5400)
        t.recent = [.init(id: "Ps.23.1", at: at), .init(id: "John.3.16", at: at - 90000)]
        t.n.merge(["f.share": 4, "f.daily": 3, "f.turn": 40, "h.\(try await AtlasTests.atlas().themes[0].id)": 4, "w.G0026": 6, "s.listen": 2400]) { $1 }
        let fixtures = try XCTUnwrap(Bundle(for: InsightsTests.self).url(forResource: "insights-fixtures", withExtension: "json"))
        _ = fixtures
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            _ = try await show(InsightsPage(insights: Insights(picture: t)).preferredColorScheme(dark ? .dark : .light))
            try await Task.sleep(for: .seconds(1))
            try await pages("yours-\(look)", 5)
            let app = try await show(Text(""))
            window.rootViewController = UIHostingController(rootView: NavigationStack { InsightsPage(insights: Insights(picture: t), side: .everyone) }.environment(app).preferredColorScheme(dark ? .dark : .light))
            for _ in 0..<40 where !isThere("About the visits") { try await Task.sleep(for: .milliseconds(500)) }
            if !dark { try await press("About the visits") }
            try await Task.sleep(for: .seconds(1))
            try await pages("everyone-\(look)", 9)
        }
        _ = try await show(InsightsPage(insights: Insights(picture: t)).dynamicTypeSize(.accessibility3))
        try await Task.sleep(for: .seconds(1))
        try await pages("yours-large", 3)
        _ = try await show(SettingsScreen())
        try await Task.sleep(for: .seconds(1))
        try await pages("settings", 2)
    }
}
