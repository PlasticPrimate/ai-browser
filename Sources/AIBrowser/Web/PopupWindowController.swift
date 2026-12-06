import AppKit
import WebKit

/// A child window for OAuth / window.open popups. Closes itself when the page calls window.close().
@MainActor
final class PopupWindowController: NSObject, WKUIDelegate, NSWindowDelegate {
    let webView: WKWebView
    let window: NSWindow
    private let onClose: (PopupWindowController) -> Void
    private var titleObservation: NSKeyValueObservation?

    init(configuration: WKWebViewConfiguration,
         features: WKWindowFeatures,
         parent: NSWindow?,
         onClose: @escaping (PopupWindowController) -> Void) {
        self.onClose = onClose
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = WebTab.safariUserAgent
        #if DEBUG
        webView.isInspectable = true
        #endif

        let w = CGFloat(features.width?.doubleValue ?? 520)
        let h = CGFloat(features.height?.doubleValue ?? 700)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: max(w, 360), height: max(h, 420)),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable],
                          backing: .buffered, defer: false)
        super.init()

        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Theme.frameNS
        window.title = "Sign in"
        window.contentView = webView
        window.delegate = self
        webView.uiDelegate = self

        titleObservation = webView.observe(\.title) { [weak self] wv, _ in
            MainActor.assumeIsolated {
                if let t = wv.title, !t.isEmpty { self?.window.title = t }
            }
        }

        if let parent {
            let p = parent.frame, s = window.frame.size
            window.setFrameOrigin(NSPoint(x: p.midX - s.width / 2, y: p.midY - s.height / 2))
        } else {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
    }

    func webViewDidClose(_ webView: WKWebView) {
        window.close()
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { webView.load(URLRequest(url: url)) }
        return nil
    }

    func windowWillClose(_ notification: Notification) {
        titleObservation = nil
        webView.uiDelegate = nil
        onClose(self)
    }
}
