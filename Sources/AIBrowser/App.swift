import SwiftUI
import AppKit
import Sparkle

@main
struct AIBrowserApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = BrowserModel()

    // Sparkle: checks the GitHub appcast daily and installs updates silently (see Info.plist SU* keys).
    private let updater = SPUStandardUpdaterController(startingUpdater: true,
                                                       updaterDelegate: nil,
                                                       userDriverDelegate: nil)

    var body: some Scene {
        // A single Window (not WindowGroup): each WKWebView can live in only one place.
        Window("AI Browser", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 720, minHeight: 480)
                .onAppear { model.checkForUpdates = { updater.checkForUpdates(nil) } }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 860)
        .commands {
            BrowserCommands(model: model)
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates(nil) }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { model.sheet = .settings }
                    .keyboardShortcut(",")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    // Keep running (and streaming) when the window is closed; click the Dock icon to bring it back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct BrowserCommands: Commands {
    @ObservedObject var model: BrowserModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add AI…") { model.sheet = .add }
                .keyboardShortcut("t")
        }

        CommandGroup(before: .toolbar) {
            Button("Reload") { model.reload() }
                .keyboardShortcut("r")
            Button("Reload from Origin") { model.hardReload() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Divider()
            Button("Back") { model.goBack() }
                .keyboardShortcut("[")
            Button("Forward") { model.goForward() }
                .keyboardShortcut("]")
            Button("Home") { model.goHome() }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Divider()
            Button("Zoom In") { model.zoom(by: 0.1) }
                .keyboardShortcut("=")
            Button("Zoom Out") { model.zoom(by: -0.1) }
                .keyboardShortcut("-")
            Button("Actual Size") { model.resetZoom() }
                .keyboardShortcut("0")
            Divider()
            Button(model.sidebarCollapsed ? "Show Sidebar" : "Hide Sidebar") { model.toggleSidebar() }
                .keyboardShortcut("s")
            Picker("Highlight Style", selection: $model.treatment) {
                ForEach(HighlightTreatment.allCases) { t in
                    Text(t.label).tag(t)
                }
            }
            Divider()
            Button("Copy Activity Snapshot") { model.copyActivitySnapshot() }
                .keyboardShortcut("d", modifiers: [.command, .shift, .option])
            Divider()
        }

        CommandMenu("AIs") {
            ForEach(Array(model.sites.prefix(9).enumerated()), id: \.element.id) { i, site in
                Button(site.name) { model.select(site) }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
            Divider()
            if let site = model.selectedSite {
                Button("Edit \(site.name)…") { model.sheet = .edit(site) }
            }
            Button("Restore Default AIs") { model.restoreDefaults() }
        }
    }
}
