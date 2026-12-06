import Foundation
import WebKit

/// Bridges page-level verified AI activity signals into Swift without retaining the delegate.
final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// Site-specific, live-verified DOM activity detectors (zero fetch guesswork).
/// Every rule below was verified against Typing, Working, and Done snapshots:
///   - chatgpt.com:         visible button[aria-label="Stop"|"Stop streaming"] or button[data-testid="stop-button"]
///   - claude.ai:           visible button[data-testid="chat-input-stop"] or [data-testid="assistant-message"][data-is-streaming="true"]
///   - aistudio.google.com: visible ms-run-button containing "Stop" or "progress_activity"
///   - grok.com:            visible button[data-testid="composer-stop"]
/// Antigravity (iframe) is intentionally omitted until verified via iframe snapshot.
enum VerifiedActivityDetector {
    static let handlerName = "aiActivity"

    static func supportsHost(_ host: String?) -> Bool {
        guard let h = host?.lowercased() else { return false }
        return h == "chatgpt.com" || h.hasSuffix(".chatgpt.com")
            || h == "claude.ai" || h.hasSuffix(".claude.ai")
            || h == "aistudio.google.com"
            || h == "grok.com" || h.hasSuffix(".grok.com")
    }

    static let userScriptSource = #"""
    (() => {
      if (window !== window.top || window.__aiVerifiedMonitor) return;
      window.__aiVerifiedMonitor = true;

      const host = (location.host || "").toLowerCase();

      function isVisible(el) {
        if (!el || !el.isConnected) return false;
        const r = el.getBoundingClientRect();
        if (r.width < 4 || r.height < 4) return false;
        const st = getComputedStyle(el);
        return st.visibility !== "hidden" && st.display !== "none" && parseFloat(st.opacity) > 0.05;
      }

      function anyVisible(selector) {
        const list = document.querySelectorAll(selector);
        for (let i = 0; i < list.length; i++) {
          const el = list[i];
          if (!el.disabled && isVisible(el)) return true;
        }
        return false;
      }

      function detectWorking() {
        if (host === "chatgpt.com" || host.endsWith(".chatgpt.com")) {
          return anyVisible('button[aria-label="Stop"], button[aria-label="Stop streaming"], button[data-testid="stop-button"]');
        }
        if (host === "claude.ai" || host.endsWith(".claude.ai")) {
          if (anyVisible('button[data-testid="chat-input-stop"]')) return true;
          const msgs = document.querySelectorAll('[data-testid="assistant-message"][data-is-streaming="true"]');
          for (let i = 0; i < msgs.length; i++) {
            if (isVisible(msgs[i])) return true;
          }
          return false;
        }
        if (host === "aistudio.google.com") {
          const runs = document.querySelectorAll("ms-run-button");
          for (let i = 0; i < runs.length; i++) {
            const el = runs[i];
            if (!isVisible(el)) continue;
            const t = (el.innerText || "").trim();
            if (/\bStop\b|progress_activity/.test(t)) return true;
          }
          return false;
        }
        if (host === "grok.com" || host.endsWith(".grok.com")) {
          return anyVisible('button[data-testid="composer-stop"]');
        }
        return false;
      }

      let lastSent = null;
      function check() {
        const working = detectWorking();
        if (working === lastSent) return;
        lastSent = working;
        try {
          window.webkit.messageHandlers.aiActivity.postMessage({ working });
        } catch (_) {}
      }

      let timer = null;
      function scheduleCheck() {
        if (timer) return;
        timer = setTimeout(() => {
          timer = null;
          check();
        }, 120);
      }

      const start = () => {
        if (!document.body) { setTimeout(start, 150); return; }
        const mo = new MutationObserver(scheduleCheck);
        mo.observe(document.body, {
          childList: true, subtree: true, characterData: true, attributes: true,
          attributeFilter: ["aria-label", "data-testid", "data-is-streaming", "disabled", "class"]
        });
        setInterval(check, 800);
        check();
      };
      start();
    })();
    """#
}
