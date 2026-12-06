import Foundation

/// Temporary, privacy-safe diagnostic script used to inspect real DOM controls,
/// streaming POST paths, and WebSocket activity across authenticated AI sites
/// without exposing prompt text, response text, chat titles, query strings, or IDs.
enum ActivitySnapshot {
    /// Lightweight passive recorder injected at document start.
    /// Does NOT register any WKScriptMessageHandler bridge.
    static let passiveRecorderJS = #"""
    (() => {
      if (window.__aiSnap) return;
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

      // Passive fetch POST metadata recorder (paths + content-type + open state only)
      const origFetch = window.fetch;
      if (typeof origFetch === "function") {
        window.fetch = function(input, init) {
          const url = typeof input === "string" ? input : (input && input.url) || "";
          const method = ((init && init.method) || (input && input.method) || "GET").toUpperCase();
          if (method !== "POST") return origFetch.apply(this, arguments);

          const entry = {
            path: maskPath(url),
            status: null,
            ct: "",
            open: true,
            t0: Date.now(),
            ms: 0
          };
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

      // Passive WebSocket activity recorder (path + readyState + last message age only)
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
    })();
    """#

    /// Evaluated on demand when the user presses ⇧⌘D. Returns sanitized JSON string.
    static let captureJS = #"""
    (() => {
      const now = Date.now();
      const maskPath = (p) => (p || "")
        .replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi, ":uuid")
        .replace(/\b[0-9a-f]{16,}\b/gi, ":hex")
        .replace(/\/\d{4,}/g, "/:num");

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
      const ACTION_RE = /(stop|send|submit|cancel|abort|interrupt|run|pause|generat|stream|think|wait|voice|mic|prompt)/i;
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
        const interesting = ACTION_RE.test(aria + " " + title + " " + testid + " " + shortText + " " + cls) || yPct >= 65;
        if (!interesting) continue;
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
      for (const el of document.querySelectorAll('[data-is-streaming], [aria-busy="true"], [role="progressbar"], .result-streaming, [data-testid*="stop" i], [data-testid*="stream" i], [data-testid*="thinking" i], [data-testid*="loading" i]')) {
        if (!isVis(el)) continue;
        const m = { tag: el.tagName.toLowerCase() };
        if (el.getAttribute("data-is-streaming")) m.streaming = el.getAttribute("data-is-streaming");
        if (el.getAttribute("aria-busy")) m.busy = el.getAttribute("aria-busy");
        if (el.getAttribute("role")) m.role = el.getAttribute("role");
        if (el.getAttribute("data-testid")) m.testid = el.getAttribute("data-testid");
        if (el.getAttribute("aria-label")) m.aria = el.getAttribute("aria-label").slice(0, 48);
        if (typeof el.className === "string" && el.className.includes("result-streaming")) m.cls = "result-streaming";
        markers.push(m);
        if (markers.length >= 15) break;
      }

      const snap = window.__aiSnap || { posts: [], sockets: [] };
      const recentPosts = snap.posts.slice(-10).map(p => ({
        path: p.path,
        status: p.status,
        ct: p.ct,
        open: p.open,
        ms: p.open ? (now - p.t0) : p.ms,
        agoMs: now - p.t0
      }));
      const sockets = snap.sockets.map(s => ({
        path: s.path,
        state: s.ws ? s.ws.readyState : -1,
        msgs: s.msgCount,
        lastMsgAgoMs: s.lastMsgAt ? (now - s.lastMsgAt) : null
      }));

      return JSON.stringify({
        host: location.host,
        path: maskPath(location.pathname),
        focusTag,
        inputHasText,
        buttons,
        markers,
        recentPosts,
        sockets
      }, null, 2);
    })();
    """#
}
