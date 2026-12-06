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

/// Site-specific, live-verified DOM activity detectors (zero fetch/WebSocket guesswork).
/// Every rule below was verified against Typing, Working, and Done snapshots:
///   1. chatgpt.com         (main frame):  visible button[aria-label="Stop"|"Stop streaming"] or button[data-testid="stop-button"]
///   2. claude.ai           (main frame):  visible button[data-testid="chat-input-stop"] or [data-testid="assistant-message"][data-is-streaming="true"]
///   3. antigravity.google.com (iframe antigravity.static.usercontent.goog):
///                                         visible button[data-testid="input-cancel-button"] or [data-testid="agent-loading"]
///   4. aistudio.google.com (main frame):  visible ms-run-button containing "Stop" or "progress_activity"
///   5. grok.com            (main frame):  visible button[data-testid="composer-stop"]
enum VerifiedActivityDetector {
    static let handlerName = "aiActivity"
    static let antigravityIframeHost = "antigravity.static.usercontent.goog"

    static func supportsHost(_ host: String?) -> Bool {
        guard let h = host?.lowercased() else { return false }
        return h == "chatgpt.com" || h.hasSuffix(".chatgpt.com")
            || h == "claude.ai" || h.hasSuffix(".claude.ai")
            || h == "antigravity.google.com"
            || h == "aistudio.google.com"
            || h == "grok.com" || h.hasSuffix(".grok.com")
    }

    static func requiresSubframeInjection(for host: String?) -> Bool {
        host?.lowercased() == "antigravity.google.com"
    }

    /// Strict Swift-side origin validation for incoming `aiActivity` messages.
    static func isAuthorizedFrame(_ frame: WKFrameInfo, forSiteHost siteHost: String?) -> Bool {
        let originHost = frame.securityOrigin.host.lowercased()
        let base = siteHost?.lowercased() ?? ""
        if frame.isMainFrame {
            return originHost == base || originHost.hasSuffix("." + base)
        }
        // Only Antigravity's verified workspace iframe may report from a subframe.
        return base == "antigravity.google.com" && originHost == antigravityIframeHost
    }

    static let userScriptSource = #"""
    (() => {
      if (window.__aiVerifiedMonitor) return;

      const host = (location.host || "").toLowerCase();
      const isTop = window === window.top;
      const isAntigravityFrame = !isTop && host === "antigravity.static.usercontent.goog";

      const isSupportedMain = isTop && (
        host === "chatgpt.com" || host.endsWith(".chatgpt.com") ||
        host === "claude.ai" || host.endsWith(".claude.ai") ||
        host === "aistudio.google.com" ||
        host === "grok.com" || host.endsWith(".grok.com")
      );
      if (!isSupportedMain && !isAntigravityFrame) return;
      window.__aiVerifiedMonitor = true;

      function isVisible(el) {
        if (!el || !el.isConnected) return false;
        const r = el.getBoundingClientRect();
        if (r.width < 4 || r.height < 4) return false;
        const st = getComputedStyle(el);
        return st.visibility !== "hidden" && st.display !== "none" && parseFloat(st.opacity) > 0.05;
      }

      function anyVisible(selector, requireEnabled) {
        const list = document.querySelectorAll(selector);
        for (let i = 0; i < list.length; i++) {
          const el = list[i];
          if (requireEnabled && el.disabled) continue;
          if (isVisible(el)) return true;
        }
        return false;
      }

      function detectWorking() {
        if (isAntigravityFrame) {
          return anyVisible('button[data-testid="input-cancel-button"]', true)
              || anyVisible('[data-testid="agent-loading"]', false);
        }
        if (host === "chatgpt.com" || host.endsWith(".chatgpt.com")) {
          return anyVisible('button[aria-label="Stop"], button[aria-label="Stop streaming"], button[data-testid="stop-button"]', true);
        }
        if (host === "claude.ai" || host.endsWith(".claude.ai")) {
          return anyVisible('button[data-testid="chat-input-stop"]', true)
              || anyVisible('[data-testid="assistant-message"][data-is-streaming="true"]', false);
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
          return anyVisible('button[data-testid="composer-stop"]', true);
        }
        return false;
      }

      function detectDraft() {
        const els = document.querySelectorAll('textarea, [contenteditable="true"], [role="textbox"]');
        for (let i = 0; i < els.length; i++) {
          const el = els[i];
          if (!isVisible(el)) continue;
          const r = el.getBoundingClientRect();
          if (r.width < 120 || r.height < 18) continue;
          const v = (el.value !== undefined ? el.value : el.textContent) || "";
          if (v.trim().length > 0) return true;
        }
        return false;
      }

      let lastWorking = null;
      let lastDraft = null;
      function check() {
        const working = detectWorking();
        const hasDraft = detectDraft();
        if (working === lastWorking && hasDraft === lastDraft) return;
        lastWorking = working;
        lastDraft = hasDraft;
        try {
          window.webkit.messageHandlers.aiActivity.postMessage({ working, hasDraft });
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
        document.addEventListener("input", scheduleCheck, true);
        setInterval(check, 800);
        check();
      };
      start();
    })();
    """#
}
