import Foundation

/// Temporary, privacy-safe diagnostic script (including child iframes like Antigravity)
/// that captures button labels, streaming markers, and masked POST/WebSocket metadata
/// without exposing prompt text, response text, chat titles, query strings, or IDs.
enum ActivitySnapshot {
    /// Injected into ALL frames (forMainFrameOnly: false) so child iframes can respond
    /// to top-frame postMessage snapshot requests. Zero WKScriptMessageHandler bridge.
    static let passiveRecorderJS = #"""
    (() => {
      if (window.__aiSnapInstalled) return;
      window.__aiSnapInstalled = true;

      const maskPath = (raw) => {
        try {
          const u = new URL(raw, location.origin);
          return u.pathname
            .replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi, ":uuid")
            .replace(/\b[0-9a-f]{16,}\b/gi, ":hex")
            .replace(/\/\d{4,}/g, "/:num")
            .slice(0, 120);
        } catch (_) {
          return ":invalid";
        }
      };

      const state = { posts: [], sockets: [] };
      window.__aiSnap = state;

      const origFetch = window.fetch;
      if (typeof origFetch === "function") {
        window.fetch = function(input, init) {
          const url = typeof input === "string" ? input : (input && input.url) || "";
          const method = ((init && init.method) || (input && input.method) || "GET").toUpperCase();
          if (method !== "POST") return origFetch.apply(this, arguments);

          const entry = { path: maskPath(url), status: null, ct: "", open: true, t0: Date.now(), ms: 0 };
          state.posts.push(entry);
          if (state.posts.length > 15) state.posts.shift();

          const p = origFetch.apply(this, arguments);
          return p.then(res => {
            entry.status = res ? res.status : 0;
            entry.ct = ((res && res.headers && res.headers.get("content-type")) || "").split(";")[0].trim();
            entry.ms = Date.now() - entry.t0;
            if (res && res.ok && res.body && /(event-stream|ndjson|jsonl|stream|grpc|connect)/i.test(entry.ct)) {
              try {
                const c = res.clone();
                if (c.body) {
                  const r = c.body.getReader();
                  const drain = () => r.read().then(({ done }) => {
                    entry.ms = Date.now() - entry.t0;
                    if (done) { entry.open = false; } else { return drain(); }
                  }).catch(() => { entry.open = false; entry.ms = Date.now() - entry.t0; });
                  drain();
                  return res;
                }
              } catch (_) {}
            }
            entry.open = false;
            return res;
          }, err => {
            entry.open = false;
            entry.status = -1;
            entry.ms = Date.now() - entry.t0;
            throw err;
          });
        };
      }

      const OrigWS = window.WebSocket;
      if (typeof OrigWS === "function") {
        window.WebSocket = function(url, protocols) {
          const ws = protocols !== undefined ? new OrigWS(url, protocols) : new OrigWS(url);
          const rec = { path: maskPath(String(url)), ws, lastMsgAt: 0, msgCount: 0 };
          state.sockets.push(rec);
          if (state.sockets.length > 8) state.sockets.shift();
          ws.addEventListener("message", () => { rec.lastMsgAt = Date.now(); rec.msgCount++; });
          return ws;
        };
        window.WebSocket.prototype = OrigWS.prototype;
        Object.setPrototypeOf(window.WebSocket, OrigWS);
      }

      function captureFrame() {
        const now = Date.now();
        const isVis = (el) => {
          if (!el || !el.isConnected) return false;
          const r = el.getBoundingClientRect();
          if (r.width < 4 || r.height < 4) return false;
          const st = getComputedStyle(el);
          return st.visibility !== "hidden" && st.display !== "none" && parseFloat(st.opacity) > 0.05;
        };

        const active = document.activeElement;
        const focusTag = active ? (active.tagName + (active.isContentEditable ? "[ce]" : "")) : "";
        const inputs = Array.from(document.querySelectorAll('textarea, [contenteditable="true"], [role="textbox"]')).filter(isVis);
        const inputHasText = inputs.some(el => {
          const v = (el.value !== undefined ? el.value : el.textContent) || "";
          return v.trim().length > 0;
        });

        const vh = Math.max(window.innerHeight, 1);
        const ACTION_RE = /(stop|send|submit|cancel|abort|interrupt|run|pause|generat|stream|think|wait|voice|mic|prompt|work|agent|progress)/i;
        const buttons = [];
        for (const el of document.querySelectorAll('button, [role="button"], ms-run-button')) {
          if (!isVis(el)) continue;
          const r = el.getBoundingClientRect();
          const yPct = Math.round((r.top / vh) * 100);
          const aria = (el.getAttribute("aria-label") || "").slice(0, 48);
          const title = (el.getAttribute("title") || "").slice(0, 48);
          const testid = (el.getAttribute("data-testid") || "").slice(0, 48);
          const rawText = (el.innerText || "").replace(/\s+/g, " ").trim();
          const shortText = rawText.length <= 24 ? rawText : "";
          const cls = (typeof el.className === "string" ? el.className : "").slice(0, 48);
          if (!ACTION_RE.test(aria + " " + title + " " + testid + " " + shortText + " " + cls) && yPct < 65) continue;
          const obj = { yPct };
          if (el.tagName !== "BUTTON") obj.tag = el.tagName.toLowerCase();
          if (aria) obj.aria = aria;
          if (title) obj.title = title;
          if (testid) obj.testid = testid;
          if (shortText) obj.text = shortText;
          if (el.disabled || el.getAttribute("aria-disabled") === "true") obj.disabled = true;
          buttons.push(obj);
          if (buttons.length >= 25) break;
        }

        const markers = [];
        for (const el of document.querySelectorAll('[data-is-streaming], [aria-busy="true"], [role="progressbar"], .result-streaming, [data-testid*="stop" i], [data-testid*="stream" i], [data-testid*="thinking" i], [data-testid*="loading" i], [class*="spinner" i], [class*="animate-spin" i], [class*="animate-pulse" i]')) {
          if (!isVis(el)) continue;
          const m = { tag: el.tagName.toLowerCase() };
          if (el.getAttribute("data-is-streaming")) m.streaming = el.getAttribute("data-is-streaming");
          if (el.getAttribute("aria-busy")) m.busy = el.getAttribute("aria-busy");
          if (el.getAttribute("role")) m.role = el.getAttribute("role");
          if (el.getAttribute("data-testid")) m.testid = el.getAttribute("data-testid");
          if (el.getAttribute("aria-label")) m.aria = el.getAttribute("aria-label").slice(0, 48);
          if (typeof el.className === "string" && /(spinner|animate-spin|animate-pulse|result-streaming)/i.test(el.className)) {
            m.cls = el.className.slice(0, 60);
          }
          markers.push(m);
          if (markers.length >= 15) break;
        }

        const recentPosts = state.posts.slice(-10).map(p => ({
          path: p.path, status: p.status, ct: p.ct, open: p.open,
          ms: p.open ? (now - p.t0) : p.ms, agoMs: now - p.t0
        }));
        const sockets = state.sockets.map(s => ({
          path: s.path, state: s.ws ? s.ws.readyState : -1,
          msgs: s.msgCount, lastMsgAgoMs: s.lastMsgAt ? (now - s.lastMsgAt) : null
        }));

        return {
          host: location.host,
          path: maskPath(location.pathname),
          isTop: window === window.top,
          focusTag,
          inputHasText,
          buttons,
          markers,
          recentPosts,
          sockets
        };
      }

      window.__aiCaptureSelf = captureFrame;

      // Child frames answer top-frame snapshot requests and forward to nested iframes (works cross-origin too)
      window.addEventListener("message", (ev) => {
        if (ev.data && ev.data.__aiSnapReq && window !== window.top) {
          try {
            window.top.postMessage({ __aiSnapRes: ev.data.__aiSnapReq, data: captureFrame() }, "*");
          } catch (_) {}
          for (const f of document.querySelectorAll("iframe")) {
            try { f.contentWindow && f.contentWindow.postMessage({ __aiSnapReq: ev.data.__aiSnapReq }, "*"); } catch (_) {}
          }
        }
      });
    })();
    """#

    /// Evaluated via callAsyncJavaScript on top frame: captures top frame + all nested iframes.
    static let captureAsyncJS = #"""
    const topSnap = window.__aiCaptureSelf ? window.__aiCaptureSelf() : { host: location.host, error: "no-recorder" };
    const iframes = Array.from(document.querySelectorAll("iframe"));
    if (iframes.length === 0) return JSON.stringify(topSnap, null, 2);

    const reqId = "snap-" + Math.random().toString(36).slice(2);
    const childSnaps = [];
    const onMsg = (ev) => {
      if (ev.data && ev.data.__aiSnapRes === reqId && ev.data.data) {
        childSnaps.push(ev.data.data);
      }
    };
    window.addEventListener("message", onMsg);
    for (const f of iframes) {
      try { f.contentWindow && f.contentWindow.postMessage({ __aiSnapReq: reqId }, "*"); } catch (_) {}
    }
    await new Promise(r => setTimeout(r, 300));
    window.removeEventListener("message", onMsg);

    topSnap.iframeCount = iframes.length;
    topSnap.iframes = childSnaps;
    return JSON.stringify(topSnap, null, 2);
    """#
}
