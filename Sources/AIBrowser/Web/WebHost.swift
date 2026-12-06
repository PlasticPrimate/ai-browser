import SwiftUI
import WebKit

/// Hosts every live WKWebView in one rounded container and toggles visibility,
/// keyed on the tab's unique instanceID so suspend/wake replacements always update cleanly.
struct WebHost: NSViewRepresentable {
    let tabID: UUID?
    let webView: WKWebView?

    func makeNSView(context: Context) -> WebHostView { WebHostView() }

    func updateNSView(_ view: WebHostView, context: Context) {
        view.show(webView)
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

    override func layout() {
        super.layout()
        for v in subviews where v.frame != bounds {
            v.frame = bounds
        }
    }

    func show(_ webView: WKWebView?) {
        guard let webView else {
            for v in subviews { v.isHidden = true }
            current = nil
            return
        }
        if webView.superview !== self {
            webView.removeFromSuperview()
            webView.frame = bounds
            webView.autoresizingMask = [.width, .height]
            addSubview(webView)
        } else if webView.frame != bounds {
            webView.frame = bounds
        }
        for v in subviews { v.isHidden = (v !== webView) }

        if current !== webView {
            current = webView
            DispatchQueue.main.async { [weak self, weak webView] in
                guard let self, let webView, self.current === webView, let window = webView.window else { return }
                window.makeFirstResponder(webView)
            }
        }
    }
}
