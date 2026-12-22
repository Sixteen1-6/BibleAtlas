// The site itself, at a verse: its notes, maps and Christian writers live
// there, with its own notices and credits.

import SwiftUI
import WebKit

struct FullAtlas: View {
    let address: URL
    @Environment(\.dismiss) private var dismiss
    @State private var site = Site()

    var body: some View {
        NavigationStack {
            ZStack {
                Color("Page").ignoresSafeArea()
                // Behind the site, which covers it once it has drawn something.
                if site.busy { ProgressView("Opening the full atlas").foregroundStyle(Color("Muted")) }
                SiteView(site: site).ignoresSafeArea(edges: .bottom).opacity(site.state == .shown ? 1 : 0)
                if site.state == .failed {
                    VStack(spacing: 16) {
                        Text("The full atlas needs an internet connection, and it could not be reached just now.")
                            .multilineTextAlignment(.center).foregroundStyle(Color("Ink"))
                        Button { site.open(address) } label: {
                            Text("Try again").font(.body.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 36)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(32)
                }
            }
            .navigationTitle("Full atlas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        // Scrolling up on the site must not put it away.
        .interactiveDismissDisabled()
        .presentationDetents([.large])
        .onAppear { site.open(address) }
    }
}

@MainActor @Observable
final class Site: NSObject, WKNavigationDelegate, WKUIDelegate {
    enum State { case loading, shown, failed }
    private(set) var state = State.loading
    /// The page is not wholly in yet.
    private(set) var busy = true
    @ObservationIgnored private var home: String?
    @ObservationIgnored private(set) lazy var web: WKWebView = {
        let w = WKWebView()
        w.navigationDelegate = self
        w.uiDelegate = self
        w.allowsBackForwardNavigationGestures = true
        w.isOpaque = false
        w.backgroundColor = .clear
        return w
    }()

    func open(_ address: URL) {
        home = address.host()
        state = .loading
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

    func webView(_: WKWebView, didCommit _: WKNavigation!) { state = .shown }
    func webView(_: WKWebView, didFinish _: WKNavigation!) { busy = false }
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
    func updateUIView(_: WKWebView, context: Context) {}
}
