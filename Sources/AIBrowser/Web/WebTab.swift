import AppKit
import WebKit

/// One permanent tab: owns a WKWebView for the lifetime of the app.
@MainActor
final class WebTab: NSObject, ObservableObject {
    static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.1 Safari/605.1.15"

    let instanceID = UUID()
    let siteID: UUID
    let webView: WKWebView

    @Published private(set) var progress: Double = 0
    @Published private(set) var isLoading = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false

    private weak var model: BrowserModel?
    private var observations: [NSKeyValueObservation] = []
    private var popups: [PopupWindowController] = []
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]

    private(set) var activity: AIActivityState = .idle
    private(set) var hasDraft = false
    private var workStartedAt: Date?
    private var lastNavigationAt = Date.distantPast
    private var settleTask: Task<Void, Never>?

    static func makeConfiguration() -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()                      // persistent cookies / logins
        c.preferences.javaScriptCanOpenWindowsAutomatically = true
        c.preferences.isElementFullscreenEnabled = true
        c.preferences.isFraudulentWebsiteWarningEnabled = true
        c.preferences.inactiveSchedulingPolicy = .none       // don't throttle background tabs (streaming)
        c.upgradeKnownHostsToHTTPS = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.allowsAirPlayForMediaPlayback = true
        c.applicationNameForUserAgent = "Version/26.1 Safari/605.1.15"
        return c
    }

    var hasOpenPopups: Bool { !popups.isEmpty }

    var currentHTTPURL: URL? {
        guard let url = webView.url,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    init(site: AISite, initialURL: URL? = nil, model: BrowserModel) {
        siteID = site.id
        self.model = model
        let config = Self.makeConfiguration()
        let enableVerifiedMonitor = VerifiedActivityDetector.supportsHost(site.url.host)
        if enableVerifiedMonitor {
            let mainFrameOnly = !VerifiedActivityDetector.requiresSubframeInjection(for: site.url.host)
            config.userContentController.addUserScript(
                WKUserScript(source: VerifiedActivityDetector.userScriptSource,
                             injectionTime: .atDocumentStart,
                             forMainFrameOnly: mainFrameOnly)
            )
        }
        let dropWV = DropFriendlyWebView(frame: .zero, configuration: config)
        dropWV.onToast = { [weak model] msg in model?.showToast(msg) }
        webView = dropWV
        super.init()

        if enableVerifiedMonitor {
            config.userContentController.add(WeakScriptMessageHandler(self),
                                             name: VerifiedActivityDetector.handlerName)
        }

        webView.customUserAgent = Self.safariUserAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        #if DEBUG
        webView.isInspectable = true
        #endif
        webView.underPageBackgroundColor = Theme.frameNS
        webView.navigationDelegate = self
        webView.uiDelegate = self

        observations = [
            webView.observe(\.estimatedProgress) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.progress = wv.estimatedProgress }
            },
            webView.observe(\.isLoading) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.isLoading = wv.isLoading }
            },
            webView.observe(\.canGoBack) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.canGoBack = wv.canGoBack }
            },
            webView.observe(\.canGoForward) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.canGoForward = wv.canGoForward }
            },
        ]

        webView.load(URLRequest(url: initialURL ?? site.url))
    }

    func clearDoneIfNeeded() {
        if activity == .done { activity = .idle }
    }

    private func transitionActivity(_ next: AIActivityState) {
        guard activity != next else { return }
        activity = next
        model?.setActivity(next, for: siteID)
    }

    private func handleActivitySignal(working: Bool) {
        // Ignore transient signals during initial page load.
        if Date().timeIntervalSince(lastNavigationAt) < 1.8 && isLoading { return }

        if working {
            settleTask?.cancel()
            settleTask = nil
            if activity != .working {
                workStartedAt = Date()
                transitionActivity(.working)
            }
        } else if activity == .working {
            settleTask?.cancel()
            settleTask = Task { @MainActor [weak self] in
                // Brief settle window so tool-call / thinking pauses don't flicker done.
                try? await Task.sleep(for: .seconds(0.6))
                guard !Task.isCancelled, let self, self.activity == .working else { return }
                let elapsed = Date().timeIntervalSince(self.workStartedAt ?? Date())
                self.workStartedAt = nil
                self.transitionActivity(elapsed >= 0.4 ? .done : .idle)
            }
        }
    }

    func teardown() {
        settleTask?.cancel()
        settleTask = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: VerifiedActivityDetector.handlerName)
        observations.removeAll()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        (webView as? DropFriendlyWebView)?.onToast = nil
        webView.removeFromSuperview()
        popups.forEach { $0.window.close() }
        popups.removeAll()
    }

    // MARK: Helpers

    private static let sharedSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "com.au", "co.jp", "co.nz", "com.br",
        "github.io", "pages.dev", "vercel.app", "netlify.app", "web.app", "appspot.com",
    ]

    private static func registrableDomain(_ host: String?) -> String? {
        guard let parts = host?.lowercased().split(separator: "."), parts.count >= 2 else { return host?.lowercased() }
        let last2 = parts.suffix(2).joined(separator: ".")
        if sharedSuffixes.contains(last2), parts.count >= 3 {
            return parts.suffix(3).joined(separator: ".")
        }
        return last2
    }

    private func isSameSite(_ a: URL?, _ b: URL?) -> Bool {
        guard let x = Self.registrableDomain(a?.host), let y = Self.registrableDomain(b?.host) else { return false }
        return x == y
    }

    /// True if `originHost` is the configured site host (ignoring leading "www.") or a subdomain of it.
    private static func matchesSiteHost(_ originHost: String, siteHost: String?) -> Bool {
        guard var base = siteHost?.lowercased(), !base.isEmpty else { return false }
        if base.hasPrefix("www.") { base.removeFirst(4) }
        let host = originHost.lowercased()
        return host == base || host.hasSuffix("." + base)
    }

    private func uniqueDownloadURL(for filename: String) -> URL {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let safe = filename.isEmpty ? "download" : filename.replacingOccurrences(of: "/", with: "-")
        var url = dir.appendingPathComponent(safe)
        let base = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
        var n = 1
        while FileManager.default.fileExists(atPath: url.path) {
            n += 1
            url = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
        }
        return url
    }
}

// MARK: - Navigation

extension WebTab: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload { return .download }
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return .allow }

        // Block web-initiated file:// navigations.
        if scheme == "file" { return .cancel }

        // mailto:, tel:, app deep links → ask before handing off to an external app.
        if !["http", "https", "about", "blob", "data", "javascript"].contains(scheme) {
            let alert = NSAlert()
            alert.messageText = "Open external app?"
            let source = webView.url?.host ?? "This page"
            alert.informativeText = "\(source) wants to open a “\(scheme):” link.\n\n\(url.absoluteString.prefix(160))"
            alert.addButton(withTitle: "Open")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(url)
            }
            return .cancel
        }
        // External links: ⌘-click always opens in the default browser, and normal main-frame
        // clicks to off-site (non-auth) domains also open in the default browser so you never
        // drift onto an untrusted site inside a chromeless tab with no URL bar.
        if action.navigationType == .linkActivated {
            if action.modifierFlags.contains(.command) {
                NSWorkspace.shared.open(url)
                return .cancel
            }
            if action.targetFrame?.isMainFrame == true,
               scheme == "http" || scheme == "https",
               !AuthHosts.matches(url) {
                let siteURL = model?.sites.first { $0.id == siteID }?.url
                if !isSameSite(url, siteURL) && !isSameSite(url, webView.url) {
                    NSWorkspace.shared.open(url)
                    return .cancel
                }
            }
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if !response.canShowMIMEType { return .download }
        if let http = response.response as? HTTPURLResponse,
           let cd = http.value(forHTTPHeaderField: "Content-Disposition"),
           cd.lowercased().hasPrefix("attachment") {
            return .download
        }
        return .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        lastNavigationAt = Date()
        settleTask?.cancel()
        settleTask = nil
        workStartedAt = nil
        hasDraft = false
        model?.setHasDraft(false, for: siteID)
        transitionActivity(.idle)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

extension WebTab: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let siteHost = model?.sites.first { $0.id == siteID }?.url.host
        guard message.name == VerifiedActivityDetector.handlerName,
              VerifiedActivityDetector.isAuthorizedFrame(message.frameInfo, forSiteHost: siteHost),
              let body = message.body as? [String: Any],
              let working = body["working"] as? Bool else { return }
        if let draft = body["hasDraft"] as? Bool, draft != hasDraft {
            hasDraft = draft
            model?.setHasDraft(draft, for: siteID)
        }
        handleActivitySignal(working: working)
    }
}

// MARK: - UI (popups, file uploads, mic, JS dialogs)

extension WebTab: WKUIDelegate {
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        let url = action.request.url
        let isBlank = url == nil || url!.absoluteString.isEmpty || url!.absoluteString == "about:blank"
        let isSizedPopup = windowFeatures.width != nil || windowFeatures.height != nil

        // OAuth (Google / Apple / Microsoft…) and scripted popups get a real child window
        // that shares this configuration, so window.opener + postMessage keep working.
        if isBlank || isSizedPopup || AuthHosts.matches(url) {
            let popup = PopupWindowController(configuration: configuration,
                                              features: windowFeatures,
                                              parent: webView.window) { [weak self] closed in
                self?.popups.removeAll { $0 === closed }
            }
            popups.append(popup)
            return popup.webView
        }

        guard let url else { return nil }
        if isSameSite(url, webView.url) {
            webView.load(action.request)      // target=_blank within the same app → stay here
        } else {
            NSWorkspace.shared.open(url)      // external citations/links → default browser
        }
        return nil
    }

    func webView(_ webView: WKWebView,
                 runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        panel.prompt = "Upload"
        if let window = webView.window {
            panel.beginSheetModal(for: window) { r in
                MainActor.assumeIsolated { completionHandler(r == .OK ? panel.urls : nil) }
            }
        } else {
            completionHandler(panel.runModal() == .OK ? panel.urls : nil)
        }
    }

    // Microphone / camera for voice modes: auto-grant only for this tab's own site
    // (macOS still shows its own one-time TCC prompt); prompt for any other origin.
    func webView(_ webView: WKWebView,
                 decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo,
                 type: WKMediaCaptureType) async -> WKPermissionDecision {
        let siteHost = model?.sites.first { $0.id == siteID }?.url.host
        if Self.matchesSiteHost(origin.host, siteHost: siteHost) {
            return .grant
        }
        return .prompt
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        let alert = NSAlert()
        alert.messageText = frame.securityOrigin.host
        alert.informativeText = message
        alert.runModal()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        let alert = NSAlert()
        alert.messageText = frame.securityOrigin.host
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        let alert = NSAlert()
        alert.messageText = frame.securityOrigin.host
        alert.informativeText = prompt
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultText ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }
}

// MARK: - Downloads → ~/Downloads

extension WebTab: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let url = uniqueDownloadURL(for: suggestedFilename)
        downloadDestinations[ObjectIdentifier(download)] = url
        return url
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        // Bounce the Downloads stack in the Dock, like Safari.
        DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"),
                                                     object: url.path)
        model?.showToast("Downloaded \(url.lastPathComponent)")
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        model?.showToast("Download failed")
    }
}

enum AuthHosts {
    private static let suffixes = [
        "accounts.google.com", "appleid.apple.com", "idmsa.apple.com",
        "login.microsoftonline.com", "login.live.com", "auth.openai.com",
        "auth0.openai.com", "accounts.anthropic.com", "auth.anthropic.com",
        "github.com", "x.com", "twitter.com", "accounts.x.ai", "login.x.ai",
        "discord.com", "auth.grok.com",
        "auth.services.adobe.com", "adobelogin.com",
    ]

    static func matches(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return suffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
