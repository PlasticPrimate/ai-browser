import SwiftUI
import AppKit

enum TabSleepInterval: Int, CaseIterable, Identifiable {
    case min5 = 5
    case min10 = 10
    case min20 = 20
    case min30 = 30
    case min45 = 45
    case min60 = 60
    case never = 0

    var id: Int { rawValue }

    var label: String {
        self == .never ? "Never" : "\(rawValue) min"
    }

    var seconds: TimeInterval? {
        self == .never ? nil : TimeInterval(rawValue * 60)
    }
}

enum SheetRoute: Identifiable {
    case add
    case edit(AISite)
    case settings
    case plan(AISite)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let s): "edit-\(s.id)"
        case .settings: "settings"
        case .plan(let s): "plan-\(s.id)"
        }
    }
}

@MainActor
final class BrowserModel: ObservableObject {
    private enum Key {
        static let sites = "sites.v1"
        static let selected = "selectedSite"
        static let collapsed = "sidebarCollapsed"
        static let treatment = "highlightTreatment"
        static let sleepMinutes = "tabSleepMinutes"
        static let migratedAIStudio = "migrated.aistudio.v1"
        static let migratedFirefly = "migrated.firefly.v1"
        static let migratedGemini = "migrated.gemini.v1"
        static let plans = "plans.v1"
    }

    @Published var sites: [AISite] { didSet { saveSites() } }
    @Published var selectedID: UUID? {
        didSet { UserDefaults.standard.set(selectedID?.uuidString, forKey: Key.selected) }
    }
    @Published var sidebarCollapsed: Bool {
        didSet { UserDefaults.standard.set(sidebarCollapsed, forKey: Key.collapsed) }
    }
    @Published var treatment: HighlightTreatment {
        didSet { UserDefaults.standard.set(treatment.rawValue, forKey: Key.treatment) }
    }
    @Published var sleepInterval: TabSleepInterval {
        didSet {
            UserDefaults.standard.set(sleepInterval.rawValue, forKey: Key.sleepMinutes)
            sweepIdleTabs()
        }
    }
    @Published var sheet: SheetRoute?
    /// The Home page (subscriptions and usage) is showing in place of the selected AI.
    @Published private(set) var showingHome = false
    @Published var plans: [UUID: AIPlan] { didSet { savePlans() } }
    /// Not @Published: it ticks every few seconds and must not redraw the window. Home reads it on its own timer.
    private(set) var usage = UsageLog()
    private var lastUsageTick = Date()
    @Published var toast: String?
    @Published private(set) var tabActivity: [UUID: AIActivityState] = [:]
    @Published private(set) var loadedSiteIDs: Set<UUID> = []
    @Published private(set) var suspendedSelectedID: UUID?

    /// Live web views, created lazily on first visit and kept alive while active/working,
    /// then automatically unloaded after `sleepInterval` of inactivity to save RAM.
    private var tabs: [UUID: WebTab] = [:]
    private var draftSiteIDs: Set<UUID> = []
    private var lastActiveAt: [UUID: Date] = [:]
    private var lastURLs: [UUID: URL] = [:]
    private var doneClearTasks: [UUID: Task<Void, Never>] = [:]
    private var sweepTask: Task<Void, Never>?
    weak var window: NSWindow?
    var checkForUpdates: (() -> Void)?

    init() {
        let d = UserDefaults.standard
        var migrated = false
        if let data = d.data(forKey: Key.sites),
           var saved = try? JSONDecoder().decode([AISite].self, from: data), !saved.isEmpty {
            let geminiID = UUID(uuidString: "A1B20000-0000-0000-0000-000000000003")!
            if !d.bool(forKey: Key.migratedGemini) {
                for i in saved.indices where saved[i].id == geminiID {
                    saved[i].name = "Gemini"
                    saved[i].url = URL(string: "https://gemini.google.com")!
                    migrated = true
                }
                d.set(true, forKey: Key.migratedGemini)
            }
            if !d.bool(forKey: Key.migratedAIStudio) {
                if let aiStudio = AISite.defaults.first(where: { $0.id == UUID(uuidString: "A1B20000-0000-0000-0000-000000000005")! }),
                   !saved.contains(where: { $0.id == aiStudio.id || $0.host.lowercased() == "aistudio.google.com" }) {
                    if let idx = saved.firstIndex(where: { $0.id == geminiID }) {
                        saved.insert(aiStudio, at: idx + 1)
                    } else {
                        saved.append(aiStudio)
                    }
                    migrated = true
                }
                d.set(true, forKey: Key.migratedAIStudio)
            }
            // Firefly joined the built-ins in 0.1.29: add it once, at the end, unless already there.
            if !d.bool(forKey: Key.migratedFirefly) {
                if let firefly = AISite.defaults.first(where: { $0.id == UUID(uuidString: "A1B20000-0000-0000-0000-000000000006")! }),
                   !saved.contains(where: { $0.id == firefly.id || $0.host.lowercased() == "firefly.adobe.com" }) {
                    saved.append(firefly)
                    migrated = true
                }
                d.set(true, forKey: Key.migratedFirefly)
            }
            sites = saved
        } else {
            sites = AISite.defaults
            d.set(true, forKey: Key.migratedAIStudio)
            d.set(true, forKey: Key.migratedFirefly)
            d.set(true, forKey: Key.migratedGemini)
        }
        if let data = d.data(forKey: Key.plans),
           let saved = try? JSONDecoder().decode([String: AIPlan].self, from: data) {
            plans = Dictionary(uniqueKeysWithValues: saved.compactMap { k, v in UUID(uuidString: k).map { ($0, v) } })
        } else {
            plans = AIPlan.defaults
        }
        sidebarCollapsed = d.bool(forKey: Key.collapsed)
        treatment = HighlightTreatment(rawValue: d.string(forKey: Key.treatment) ?? "") ?? .rim
        if d.object(forKey: Key.sleepMinutes) != nil,
           let savedSleep = TabSleepInterval(rawValue: d.integer(forKey: Key.sleepMinutes)) {
            sleepInterval = savedSleep
        } else {
            sleepInterval = .min30
        }
        let savedID = d.string(forKey: Key.selected).flatMap(UUID.init(uuidString:))
        selectedID = sites.contains { $0.id == savedID } ? savedID : sites.first?.id
        if let initial = sites.first(where: { $0.id == selectedID }) {
            ensureTabLoaded(for: initial)
        }
        if migrated { saveSites() }
        startIdleSweeper()
    }

    private func startIdleSweeper() {
        sweepTask?.cancel()
        sweepTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                self?.sweepIdleTabs()
            }
        }
        usageTask?.cancel()
        usageTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { break }
                self?.tickUsage()
            }
        }
    }

    // MARK: Usage and plans

    private var usageTask: Task<Void, Never>?

    /// Adds the time since the last tick to the visible AI, if the person is actually using it.
    private func tickUsage() {
        let now = Date()
        let elapsed = min(now.timeIntervalSince(lastUsageTick), 20)   // a sleep or stall never counts as use
        lastUsageTick = now
        guard elapsed > 0,
              NSApp.isActive,
              let window, window.isVisible, !window.isMiniaturized,
              !showingHome,
              let site = selectedSite, activeTab != nil,
              UsageLog.systemIdleSeconds < 300 else { return }
        usage.add(elapsed, for: site.id, at: now)
        usage.save()
    }

    func plan(for site: AISite) -> AIPlan? { plans[site.id] }

    private func savePlans() {
        let byString = Dictionary(uniqueKeysWithValues: plans.map { ($0.key.uuidString, $0.value) })
        if let data = try? JSONEncoder().encode(byString) {
            UserDefaults.standard.set(data, forKey: Key.plans)
        }
    }

    func showHome() {
        guard !showingHome else { return }
        if let id = selectedID { lastActiveAt[id] = Date() }
        showingHome = true
    }

    private func saveSites() {
        if let data = try? JSONEncoder().encode(sites) {
            UserDefaults.standard.set(data, forKey: Key.sites)
        }
    }

    // MARK: Tabs

    var selectedSite: AISite? { sites.first { $0.id == selectedID } }

    /// Pure read-only lookup of the currently visible tab (nil if no site or actively suspended).
    var activeTab: WebTab? {
        guard let id = selectedID, suspendedSelectedID != id else { return nil }
        return tabs[id]
    }

    func isLoaded(_ site: AISite) -> Bool {
        loadedSiteIDs.contains(site.id)
    }

    func isSuspendedSelected(_ site: AISite) -> Bool {
        selectedID == site.id && suspendedSelectedID == site.id
    }

    /// Creates and stores the WebTab without mutating @Published state yet,
    /// so callers can update all @Published properties atomically afterward.
    @discardableResult
    private func prepareTab(for site: AISite) -> WebTab {
        if let t = tabs[site.id] { return t }
        let t = WebTab(site: site, initialURL: lastURLs[site.id], model: self)
        tabs[site.id] = t
        lastActiveAt[site.id] = Date()
        return t
    }

    @discardableResult
    func ensureTabLoaded(for site: AISite) -> WebTab {
        let t = prepareTab(for: site)
        if !loadedSiteIDs.contains(site.id) {
            loadedSiteIDs.insert(site.id)
        }
        return t
    }

    func tab(for site: AISite) -> WebTab {
        ensureTabLoaded(for: site)
    }

    /// Unloads a tab's WKWebView to release its WebContent process RAM,
    /// preserving its current URL so waking it restores the same conversation.
    func setHasDraft(_ hasDraft: Bool, for siteID: UUID) {
        if hasDraft {
            draftSiteIDs.insert(siteID)
        } else {
            draftSiteIDs.remove(siteID)
        }
        // Reset idle timer whenever typing starts or finishes, so countdown begins only after typing stops.
        lastActiveAt[siteID] = Date()
    }

    /// Unloads a tab's WKWebView to release its WebContent process RAM,
    /// preserving its current URL so waking it restores the same conversation.
    func suspendTab(for siteID: UUID, manual: Bool = false) {
        guard let tab = tabs[siteID] else { return }
        if !manual {
            guard siteID != selectedID,
                  tabActivity[siteID] != .working,
                  !draftSiteIDs.contains(siteID),
                  !tab.hasOpenPopups else { return }
        }
        if let current = tab.currentHTTPURL {
            lastURLs[siteID] = current
        }
        // Tear down WebKit view first before publishing SwiftUI state updates.
        tab.teardown()
        tabs.removeValue(forKey: siteID)
        draftSiteIDs.remove(siteID)
        doneClearTasks.removeValue(forKey: siteID)?.cancel()

        if manual && siteID == selectedID {
            suspendedSelectedID = siteID
        }
        loadedSiteIDs.remove(siteID)
        if manual, tabActivity[siteID] != .idle {
            tabActivity[siteID] = .idle
        }
        if manual, let name = sites.first(where: { $0.id == siteID })?.name {
            showToast("Suspended \(name)")
        }
    }

    func wakeTab(for site: AISite) {
        prepareTab(for: site)
        lastActiveAt[site.id] = Date()
        if suspendedSelectedID == site.id {
            suspendedSelectedID = nil
        }
        if !loadedSiteIDs.contains(site.id) {
            loadedSiteIDs.insert(site.id)
        }
    }

    func sweepIdleTabs() {
        guard let maxIdle = sleepInterval.seconds else { return }
        let now = Date()
        for (id, tab) in Array(tabs) {
            guard id != selectedID else { continue }
            // Never auto-suspend while working or while unsent text is in the composer.
            guard tabActivity[id] != .working,
                  !draftSiteIDs.contains(id),
                  !tab.hasOpenPopups else { continue }
            let last = lastActiveAt[id] ?? .distantPast
            if now.timeIntervalSince(last) >= maxIdle {
                suspendTab(for: id, manual: false)
            }
        }
    }

    func activity(for site: AISite) -> AIActivityState {
        tabActivity[site.id] ?? .idle
    }

    var activeTabIsWorking: Bool {
        guard !showingHome else { return false }
        return selectedSite.map { activity(for: $0) == .working } ?? false
    }

    func setActivity(_ state: AIActivityState, for siteID: UUID) {
        guard tabActivity[siteID] != state else { return }
        doneClearTasks[siteID]?.cancel()
        doneClearTasks[siteID] = nil

        withAnimation(Theme.snappy) {
            tabActivity[siteID] = state
        }

        // Start the idle countdown from the moment work stops (working -> done/idle).
        lastActiveAt[siteID] = Date()

        // If a result finished while the user is already viewing this tab, show the checkmark
        // briefly then clear cleanly. Background tabs keep their checkmark until clicked.
        if state == .done && selectedID == siteID {
            scheduleClearDone(for: siteID, after: 3.5)
        }
    }

    private func scheduleClearDone(for siteID: UUID, after seconds: Double) {
        doneClearTasks[siteID]?.cancel()
        doneClearTasks[siteID] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.tabActivity[siteID] == .done else { return }
            withAnimation(Theme.snappy) {
                self.tabActivity[siteID] = .idle
            }
            self.tabs[siteID]?.clearDoneIfNeeded()
        }
    }

    func select(_ site: AISite) {
        let now = Date()
        if showingHome { showingHome = false }
        if site.id == selectedID {
            if suspendedSelectedID == site.id || tabs[site.id] == nil {
                wakeTab(for: site)
            }
            return
        }
        if let prev = selectedID { lastActiveAt[prev] = now }
        prepareTab(for: site)
        lastActiveAt[site.id] = now
        if suspendedSelectedID != nil { suspendedSelectedID = nil }
        if !loadedSiteIDs.contains(site.id) { loadedSiteIDs.insert(site.id) }
        selectedID = site.id
        if tabActivity[site.id] == .done {
            scheduleClearDone(for: site.id, after: 1.8)
        }
    }

    func select(index: Int) {
        guard sites.indices.contains(index) else { return }
        select(sites[index])
    }

    // MARK: Navigation

    func reload() {
        guard let site = selectedSite else { return }
        if suspendedSelectedID == site.id || tabs[site.id] == nil { wakeTab(for: site); return }
        activeTab?.webView.reload()
    }
    func hardReload() {
        guard let site = selectedSite else { return }
        if suspendedSelectedID == site.id || tabs[site.id] == nil { wakeTab(for: site); return }
        activeTab?.webView.reloadFromOrigin()
    }
    func goBack() { activeTab?.webView.goBack() }
    func goForward() { activeTab?.webView.goForward() }
    func goHome() {
        guard let site = selectedSite else { return }
        lastURLs.removeValue(forKey: site.id)
        suspendedSelectedID = nil
        ensureTabLoaded(for: site).webView.load(URLRequest(url: site.url))
    }

    func zoom(by delta: CGFloat) {
        guard let wv = activeTab?.webView else { return }
        wv.pageZoom = min(3, max(0.5, ((wv.pageZoom + delta) * 100).rounded() / 100))
    }
    func resetZoom() { activeTab?.webView.pageZoom = 1 }

    func toggleSidebar() {
        withAnimation(Theme.spring) { sidebarCollapsed.toggle() }
    }

    // MARK: Editing

    func add(name: String, url: URL, accent: Accent) {
        let site = AISite(id: UUID(), name: name, url: url, accent: accent, isBuiltIn: false)
        sites.append(site)
        select(site)
    }

    func update(_ site: AISite) {
        guard let i = sites.firstIndex(where: { $0.id == site.id }) else { return }
        let urlChanged = sites[i].url != site.url
        sites[i] = site
        if urlChanged {
            lastURLs.removeValue(forKey: site.id)
            if let t = tabs[site.id] { t.webView.load(URLRequest(url: site.url)) }
        }
    }

    func remove(_ site: AISite) {
        guard let i = sites.firstIndex(where: { $0.id == site.id }) else { return }
        tabs.removeValue(forKey: site.id)?.teardown()
        loadedSiteIDs.remove(site.id)
        if suspendedSelectedID == site.id { suspendedSelectedID = nil }
        draftSiteIDs.remove(site.id)
        lastActiveAt.removeValue(forKey: site.id)
        lastURLs.removeValue(forKey: site.id)
        doneClearTasks.removeValue(forKey: site.id)?.cancel()
        tabActivity.removeValue(forKey: site.id)
        plans.removeValue(forKey: site.id)
        for (id, p) in plans where p.includedIn == site.id { plans[id]?.includedIn = nil }
        usage.removeSite(site.id)
        usage.save()
        withAnimation(Theme.spring) {
            sites.remove(at: i)
            if selectedID == site.id {
                let next = sites.isEmpty ? nil : sites[min(i, sites.count - 1)]
                selectedID = next?.id
                if let next { ensureTabLoaded(for: next) }
            }
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        sites.move(fromOffsets: source, toOffset: destination)
    }

    func moveSite(id: UUID, by delta: Int) {
        guard let i = sites.firstIndex(where: { $0.id == id }) else { return }
        let dest = i + delta
        guard sites.indices.contains(dest) else { return }
        withAnimation(Theme.snappy) {
            sites.move(fromOffsets: IndexSet(integer: i), toOffset: delta > 0 ? dest + 1 : dest)
        }
    }

    func moveSite(fromID: UUID, toID: UUID) {
        guard fromID != toID,
              let from = sites.firstIndex(where: { $0.id == fromID }),
              let to = sites.firstIndex(where: { $0.id == toID }) else { return }
        withAnimation(Theme.snappy) {
            sites.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func restoreDefaults() {
        for d in AISite.defaults where !sites.contains(where: { $0.id == d.id }) {
            sites.insert(d, at: min(AISite.defaults.firstIndex(of: d) ?? 0, sites.count))
        }
    }

    // MARK: Toast

    func showToast(_ message: String) {
        withAnimation(Theme.snappy) { toast = message }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            if toast == message { withAnimation(Theme.snappy) { toast = nil } }
        }
    }
}
