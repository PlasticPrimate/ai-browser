import SwiftUI
import AppKit

enum SheetRoute: Identifiable {
    case add
    case edit(AISite)
    case settings

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let s): "edit-\(s.id)"
        case .settings: "settings"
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
        static let migratedAIStudio = "migrated.aistudio.v1"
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
    @Published var sheet: SheetRoute?
    @Published var toast: String?
    @Published private(set) var tabActivity: [UUID: AIActivityState] = [:]

    /// Live web views, created lazily on first visit and kept alive forever after,
    /// so a streaming answer keeps going while you're on another tab.
    private var tabs: [UUID: WebTab] = [:]
    private var doneClearTasks: [UUID: Task<Void, Never>] = [:]
    weak var window: NSWindow?
    var checkForUpdates: (() -> Void)?

    init() {
        let d = UserDefaults.standard
        var migrated = false
        if let data = d.data(forKey: Key.sites),
           var saved = try? JSONDecoder().decode([AISite].self, from: data), !saved.isEmpty {
            let antigravityID = UUID(uuidString: "A1B20000-0000-0000-0000-000000000003")!
            let oldURL = URL(string: "https://antigravity.google")!
            let newURL = URL(string: "https://antigravity.google.com/remote")!
            for i in saved.indices where saved[i].id == antigravityID && saved[i].url == oldURL {
                saved[i].url = newURL
                migrated = true
            }
            if !d.bool(forKey: Key.migratedAIStudio) {
                if let aiStudio = AISite.defaults.first(where: { $0.id == UUID(uuidString: "A1B20000-0000-0000-0000-000000000005")! }),
                   !saved.contains(where: { $0.id == aiStudio.id || $0.host.lowercased() == "aistudio.google.com" }) {
                    if let idx = saved.firstIndex(where: { $0.id == antigravityID }) {
                        saved.insert(aiStudio, at: idx + 1)
                    } else {
                        saved.append(aiStudio)
                    }
                    migrated = true
                }
                d.set(true, forKey: Key.migratedAIStudio)
            }
            sites = saved
        } else {
            sites = AISite.defaults
            d.set(true, forKey: Key.migratedAIStudio)
        }
        sidebarCollapsed = d.bool(forKey: Key.collapsed)
        treatment = HighlightTreatment(rawValue: d.string(forKey: Key.treatment) ?? "") ?? .rim
        let savedID = d.string(forKey: Key.selected).flatMap(UUID.init(uuidString:))
        selectedID = sites.contains { $0.id == savedID } ? savedID : sites.first?.id
        if migrated { saveSites() }
    }

    private func saveSites() {
        if let data = try? JSONEncoder().encode(sites) {
            UserDefaults.standard.set(data, forKey: Key.sites)
        }
    }

    // MARK: Tabs

    var selectedSite: AISite? { sites.first { $0.id == selectedID } }

    var activeTab: WebTab? { selectedSite.map(tab(for:)) }

    func tab(for site: AISite) -> WebTab {
        if let t = tabs[site.id] { return t }
        let t = WebTab(site: site, model: self)
        tabs[site.id] = t
        return t
    }

    func activity(for site: AISite) -> AIActivityState {
        tabActivity[site.id] ?? .idle
    }

    var activeTabIsWorking: Bool {
        selectedSite.map { activity(for: $0) == .working } ?? false
    }

    func setActivity(_ state: AIActivityState, for siteID: UUID) {
        guard tabActivity[siteID] != state else { return }
        doneClearTasks[siteID]?.cancel()
        doneClearTasks[siteID] = nil

        withAnimation(Theme.snappy) {
            tabActivity[siteID] = state
        }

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
        guard site.id != selectedID else { return }
        withAnimation(Theme.spring) { selectedID = site.id }
        if tabActivity[site.id] == .done {
            scheduleClearDone(for: site.id, after: 1.8)
        }
    }

    func select(index: Int) {
        guard sites.indices.contains(index) else { return }
        select(sites[index])
    }

    // MARK: Navigation

    func reload() { activeTab?.webView.reload() }
    func hardReload() { activeTab?.webView.reloadFromOrigin() }
    func goBack() { activeTab?.webView.goBack() }
    func goForward() { activeTab?.webView.goForward() }
    func goHome() {
        guard let site = selectedSite else { return }
        activeTab?.webView.load(URLRequest(url: site.url))
    }

    func zoom(by delta: CGFloat) {
        guard let wv = activeTab?.webView else { return }
        wv.pageZoom = min(3, max(0.5, ((wv.pageZoom + delta) * 100).rounded() / 100))
    }
    func resetZoom() { activeTab?.webView.pageZoom = 1 }

    func toggleSidebar() {
        withAnimation(Theme.spring) { sidebarCollapsed.toggle() }
    }

    func copyActivitySnapshot() {
        guard let site = selectedSite, let wv = activeTab?.webView else { return }
        wv.callAsyncJavaScript(ActivitySnapshot.captureAsyncJS, arguments: [:], in: nil, in: .page) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .success(let value):
                    if let json = value as? String {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(json, forType: .string)
                        self.showToast("Copied \(site.name) snapshot to clipboard")
                    } else {
                        self.showToast("Snapshot returned empty data")
                    }
                case .failure(let error):
                    self.showToast("Snapshot failed: \(error.localizedDescription)")
                }
            }
        }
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
        if urlChanged, let t = tabs[site.id] { t.webView.load(URLRequest(url: site.url)) }
    }

    func remove(_ site: AISite) {
        guard let i = sites.firstIndex(where: { $0.id == site.id }) else { return }
        tabs.removeValue(forKey: site.id)?.teardown()
        doneClearTasks.removeValue(forKey: site.id)?.cancel()
        tabActivity.removeValue(forKey: site.id)
        withAnimation(Theme.spring) {
            sites.remove(at: i)
            if selectedID == site.id {
                selectedID = sites.isEmpty ? nil : sites[min(i, sites.count - 1)].id
            }
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        sites.move(fromOffsets: source, toOffset: destination)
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
