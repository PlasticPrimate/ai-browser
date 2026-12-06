import SwiftUI
import WebKit

/// Hosts every live WKWebView in one rounded container and just toggles visibility,
/// so switching tabs never reloads or interrupts a page.
struct WebHost: NSViewRepresentable {
    let activeTab: WebTab?

    func makeNSView(context: Context) -> WebHostView { WebHostView() }

    func updateNSView(_ view: WebHostView, context: Context) {
        view.show(activeTab?.webView)
    }
}

final class WebHostView: NSView {
    private weak var current: WKWebView?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Theme.cardRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(Theme.card).cgColor
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func show(_ webView: WKWebView?) {
        guard let webView else {
            subviews.forEach { $0.isHidden = true }
            current = nil
            return
        }
        if webView.superview !== self {
            webView.removeFromSuperview()
            webView.frame = bounds
            webView.autoresizingMask = [.width, .height]
            addSubview(webView)
        }
        for v in subviews { v.isHidden = (v !== webView) }

        if current !== webView {
            current = webView
            DispatchQueue.main.async { [weak webView] in
                guard let webView, let window = webView.window else { return }
                window.makeFirstResponder(webView)
            }
        }
    }
}
