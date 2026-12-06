import Foundation
import WebKit

/// Bridges page-level AI generation detection into Swift without retaining the delegate.
final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

enum ActivityMonitor {
    static let handlerName = "aiActivity"

    /// Injected at document start in the page world.
    /// Combines two independent signals so it works across ChatGPT, Claude, Antigravity,
    /// Google AI Studio, Grok, and custom AI sites:
    ///   1. Streaming / long-running POST fetch responses (SSE, NDJSON, gRPC-Web/Connect).
    ///   2. Visible "Stop generating / Cancel" buttons or streaming DOM markers.
    static let userScriptSource = #"""
    (() => {
      if (window.__aiBrowserActivityHooked) return;
      window.__aiBrowserActivityHooked = true;

      let activeStreams = 0;
      let longPosts = 0;
      let domWorking = false;
      let lastSent = null;

      const IGNORE_URL = /\/(telemetry|analytics|metrics|logging|logs|event|events|beacon|heartbeat|ping|statsig|sentry|datadog|ces\/|sentinel|collect|report|csp|typing|presence)/i;
      const STREAM_MIME = /(event-stream|ndjson|jsonl|stream|grpc|connect\+)/i;
      const STOP_MATCH = /\b(stop|cancel|abort|interrupt)\b/i;
      const STOP_EXCLUDE = /\b(audio|voice|dictat|record|mic|microphone|video|camera|screen|share|play|music|sound|mute|timer|alarm|scroll|sync)\b/i;

      function emit() {
        const working = activeStreams > 0 || longPosts > 0 || domWorking;
        if (working === lastSent) return;
        lastSent = working;
        try {
          window.webkit.messageHandlers.aiActivity.postMessage({ working });
        } catch (_) {}
      }

      // 1. Non-invasive fetch() wrapper for streaming & long-running POST generations
      const origFetch = window.fetch;
      if (typeof origFetch === "function") {
        window.fetch = function(input, init) {
          const url = typeof input === "string" ? input : (input && input.url) || "";
          const method = ((init && init.method) || (input && input.method) || "GET").toUpperCase();
          const trackable = method === "POST" && !IGNORE_URL.test(url);

          let countedLong = false;
          let longTimer = null;
          if (trackable) {
            longTimer = setTimeout(() => {
              countedLong = true;
              longPosts++;
              emit();
            }, 900);
          }

          const promise = origFetch.apply(this, arguments);
          if (!trackable) return promise;

          return promise.then(res => {
            if (longTimer) { clearTimeout(longTimer); longTimer = null; }
            const ct = (res && res.headers && res.headers.get("content-type")) || "";
            if (res && res.ok && res.body && STREAM_MIME.test(ct)) {
              if (countedLong) { longPosts = Math.max(0, longPosts - 1); countedLong = false; }
              try {
                const clone = res.clone();
                if (clone.body) {
                  activeStreams++;
                  emit();
                  const reader = clone.body.getReader();
                  const drain = () => reader.read().then(({ done }) => {
                    if (done) {
                      activeStreams = Math.max(0, activeStreams - 1);
                      emit();
                    } else {
                      return drain();
                    }
                  }).catch(() => {
                    activeStreams = Math.max(0, activeStreams - 1);
                    emit();
                  });
                  drain();
                }
              } catch (_) {}
            } else if (countedLong) {
              longPosts = Math.max(0, longPosts - 1);
              countedLong = false;
              emit();
            }
            return res;
          }, err => {
            if (longTimer) { clearTimeout(longTimer); longTimer = null; }
            if (countedLong) { longPosts = Math.max(0, longPosts - 1); countedLong = false; emit(); }
            throw err;
          });
        };
      }

      // 2. DOM heuristic for active generation controls & streaming attributes
      function isVisible(el) {
        if (!el || !el.isConnected) return false;
        const r = el.getBoundingClientRect();
        if (r.width < 6 || r.height < 6) return false;
        const st = getComputedStyle(el);
        return st.visibility !== "hidden" && st.display !== "none" && parseFloat(st.opacity) > 0.05;
      }

      function checkDOM() {
        let found = false;
        if (document.querySelector('[data-is-streaming="true"], .result-streaming, [data-testid="stop-button"], [data-testid="stop-generation"]')) {
          found = true;
        }
        if (!found) {
          const candidates = document.querySelectorAll('button, [role="button"]');
          for (let i = 0; i < candidates.length; i++) {
            const el = candidates[i];
            if (el.disabled) continue;
            const label = [
              el.getAttribute("aria-label") || "",
              el.getAttribute("title") || "",
              el.getAttribute("data-testid") || ""
            ].join(" ").trim();
            if (!label || !STOP_MATCH.test(label) || STOP_EXCLUDE.test(label)) continue;
            // Require either explicit stop-generating phrasing or a standalone "Stop" button
            const isStopAction = /^(stop|cancel|interrupt)(\s+(generating|generation|streaming|response|responding|reply|run|running|agent|task|thinking|answering|model|button))?$/i.test(label.trim())
              || /stop[-_\s]?(generat|stream|respons|run|agent|button)/i.test(label);
            if (isStopAction && isVisible(el)) {
              found = true;
              break;
            }
          }
        }
        if (found !== domWorking) {
          domWorking = found;
          emit();
        }
      }

      let domTimer = null;
      function scheduleDOMCheck() {
        if (domTimer) return;
        domTimer = setTimeout(() => {
          domTimer = null;
          checkDOM();
        }, 250);
      }

      const startObserver = () => {
        if (!document.body) { setTimeout(startObserver, 200); return; }
        const mo = new MutationObserver(scheduleDOMCheck);
        mo.observe(document.body, {
          childList: true, subtree: true, attributes: true,
          attributeFilter: ["aria-label", "data-is-streaming", "data-testid", "class", "disabled"]
        });
        setInterval(checkDOM, 1000);
        checkDOM();
      };
      startObserver();
    })();
    """#
}
