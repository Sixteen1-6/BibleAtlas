// The site itself, at a verse: its notes, maps and Christian writers live
// there, with its own notices and credits.

import SwiftUI
import WebKit

/// The way to the site from a word or a theme, along the bottom as on a verse.
struct SiteBar: View {
    let name: String
    let address: URL
    @State private var open = false

    var body: some View {
        SiteKey(name: name) { open = true }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background { Color("Surface").ignoresSafeArea() }
            .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .sheet(isPresented: $open) { FullAtlas(name: name, address: address) }
    }
}

struct SiteKey: View {
    let name: String
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Text(name)
                .font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Capsule().fill(Color("SurfaceRaised")))
                .overlay(Capsule().strokeBorder(Color("Hairline")))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct FullAtlas: View {
    let name: String
    let address: URL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var site = Site()

    var body: some View {
        NavigationStack {
            ZStack {
                Color("Page").ignoresSafeArea()
                if site.state == .loading { ProgressView("Opening").foregroundStyle(Color("Muted")) }
                SiteView(site: site).opacity(site.state == .shown ? 1 : 0)
                if site.state == .failed {
                    VStack(spacing: 16) {
                        Text("This part needs an internet connection, and it could not be reached just now.")
                            .multilineTextAlignment(.center).foregroundStyle(Color("Ink"))
                        Button { site.open(address, zoom: Site.zoom(typeSize)) } label: {
                            Text("Try again").font(.body.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 36)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(32)
                }
            }
            // By the thumb: this page cannot be swiped away.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button { dismiss() } label: {
                    Text("Done").font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                }
                .background { Color("Surface").ignoresSafeArea() }
                .overlay(alignment: .top) { Color("Hairline").frame(height: 1) }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
        }
        // Scrolling up on the site must not put it away.
        .interactiveDismissDisabled()
        .presentationDetents([.large])
        .onAppear { site.open(address, zoom: Site.zoom(typeSize)) }
        .onDisappear { Site.forgetTheNET() }
    }
}

@MainActor @Observable
final class Site: NSObject, WKNavigationDelegate, WKUIDelegate {
    enum State { case loading, shown, failed }
    private(set) var state = State.loading
    /// The page is not wholly in yet.
    private(set) var busy = true
    @ObservationIgnored private var home: String?
    /// Which load is being waited for: "Try again" starts another.
    @ObservationIgnored private var loading = 0
    @ObservationIgnored private(set) lazy var web: WKWebView = {
        let c = WKWebViewConfiguration()
        let w = WKWebView(frame: .zero, configuration: c)
        w.navigationDelegate = self
        w.uiDelegate = self
        w.allowsBackForwardNavigationGestures = true
        w.isOpaque = false
        w.backgroundColor = .clear
        return w
    }()

    /// The reader asked for the notes on one verse, so the site starts at Study, where
    /// they are (the app is already its Simple), with its tour of itself not begun and
    /// its large map folded away. What a reader changes there is left as they set it.
    static let settled = """
    if (/^(www\\.)?everyversemap\\.com$/.test(location.hostname)) try {
      for (const [k, v] of [['atlas.guide', 'done'], ['atlas.welcome', 'hidden'], ['atlas.map', 'hide'], ['atlas.depth', 'study']])
        if (localStorage.getItem(k) === null) localStorage.setItem(k, v);
    } catch {}
    """

    /// What the site has come to: its text, or word of what is wrong, or not yet either.
    static let news = """
    (() => {
      const app = document.getElementById('app');
      if (/data did not load/.test(app?.querySelector('.loading')?.innerText ?? '')) return 'failed';
      return (app?.innerText.length ?? 0) > 300 || document.getElementById('boot-note')?.hidden === false || app?.querySelector('[role=alert]') ? 'drawn' : '';
    })()
    """

    /// The site is laid out for a narrower phone and shown larger, so its lines still
    /// fit across. (pageZoom made it wider than the screen.) No narrower than 320, the
    /// smallest phone the site is made for.
    static func larger(_ zoom: CGFloat) -> String {
        """
        (() => {
          const m = document.querySelector('meta[name=viewport]'), w = Math.max(320, Math.round(screen.width / \(zoom)));
          if (m && w < screen.width) m.content = `width=${w}, initial-scale=${screen.width / w}, viewport-fit=cover`;
        })();
        """
    }

    /// The site's words follow the phone's text size.
    static func zoom(_ size: DynamicTypeSize) -> CGFloat {
        switch size {
        case ...DynamicTypeSize.xLarge: 1
        case .xxLarge: 1.1
        case .xxxLarge: 1.2
        default: 1.5
        }
    }

    /// The site reads the NET live and keeps none of it. Its server does not forbid a
    /// copy in the web view's own store, so any is taken out when the page closes.
    static func forgetTheNET() {
        let store = WKWebsiteDataStore.default(), kinds: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
        store.fetchDataRecords(ofTypes: kinds) { records in
            let theirs = records.filter { $0.displayName == "bible.org" || $0.displayName.hasSuffix(".bible.org") }
            if !theirs.isEmpty { store.removeData(ofTypes: kinds, for: theirs) {} }
        }
    }

    func open(_ address: URL, zoom: CGFloat = 1) {
        let scripts = web.configuration.userContentController
        scripts.removeAllUserScripts()
        scripts.addUserScript(WKUserScript(source: Self.settled, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if zoom > 1 { scripts.addUserScript(WKUserScript(source: Self.larger(zoom), injectionTime: .atDocumentEnd, forMainFrameOnly: true)) }
        home = address.host()
        state = .loading
        loading += 1
        busy = true
        web.load(URLRequest(url: address, timeoutInterval: 20))
    }

    /// Whether an address belongs to the site; anything else is for Safari.
    nonisolated static func isHome(_ url: URL, _ home: String?) -> Bool {
        guard url.scheme == "https" || url.scheme == "http" else { return url.scheme == "about" || url.scheme == "blob" }
        return url.host() == home || url.host() == home.map { "www.\($0)" }
    }

    func webView(_: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        // A link that asks for a new window comes to createWebViewWith instead.
        guard let frame = action.targetFrame, frame.isMainFrame, !Self.isHome(url, home) else { return .allow }
        await UIApplication.shared.open(url)
        return .cancel
    }

    func webView(_ web: WKWebView, createWebViewWith _: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures _: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if Self.isHome(url, home) { web.load(action.request) } else { UIApplication.shared.open(url) }
        }
        return nil
    }

    func webView(_: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
            fail()
            return .cancel
        }
        return .allow
    }

    private func fail() {
        state = .failed
        busy = false
    }

    func webView(_ web: WKWebView, didFinish _: WKNavigation!) {
        busy = false
        guard state == .loading else { return }
        // The page is a dark sky until the site has read its data and drawn the text, which
        // on a slow connection takes a while the first time. The site says so itself when
        // something is wrong, and the wait has an end besides.
        let turn = loading
        Task {
            for _ in 0..<200 {
                let news = try? await web.evaluateJavaScript(Self.news) as? String
                if turn != loading || state != .loading { return }
                if news == "failed" { return fail() }
                if news == "drawn" { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            if turn == loading, state == .loading { state = .shown }
        }
    }
    func webView(_: WKWebView, didFail _: WKNavigation!, withError error: Error) {
        // Cut off before the first page was in: there may be nothing to see.
        if busy, (error as NSError).code != NSURLErrorCancelled { fail() }
    }
    func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: Error) {
        // A link handed to Safari, or a second tap, also ends here: the page itself is fine.
        let e = error as NSError
        if state == .loading, e.code != NSURLErrorCancelled { fail() }
    }
    func webViewWebContentProcessDidTerminate(_ web: WKWebView) { web.reload() }
}

private struct SiteView: UIViewRepresentable {
    let site: Site
    func makeUIView(context: Context) -> WKWebView { site.web }
    func updateUIView(_ web: WKWebView, context: Context) {}
}
