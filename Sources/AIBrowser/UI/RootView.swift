import SwiftUI
import AppKit

struct RootView: View {
    @EnvironmentObject private var model: BrowserModel
    @ViewState private var peeking = false

    private var accent: Accent { model.selectedSite?.accent ?? .solid("#A1A1AA") }

    var body: some View {
        ZStack(alignment: .leading) {
            Theme.frame

            if model.treatment == .glow {
                AmbientWash(accent: accent, isWorking: model.activeTabIsWorking)
                    .transition(.opacity)
            }

            HStack(spacing: 0) {
                if !model.sidebarCollapsed {
                    Sidebar()
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                Viewport(accent: accent)
                    .padding(.vertical, Theme.cardInset)
                    .padding(.trailing, Theme.cardInset)
                    .padding(.leading, model.sidebarCollapsed ? Theme.cardInset : 0)
            }

            if model.sidebarCollapsed {
                peekLayer
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(text: toast)
                    .padding(.bottom, 26)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .background(WindowAccessor { window in configure(window) })
        .sheet(item: $model.sheet) { route in
            switch route {
            case .settings:
                SettingsView()
                    .environmentObject(model)
            case .add, .edit:
                SiteEditor(route: route)
                    .environmentObject(model)
            }
        }
        .onChange(of: model.sidebarCollapsed) { _, collapsed in
            if !collapsed { peeking = false }
            setTrafficLights(visible: !collapsed)
        }
        .onChange(of: peeking) { _, p in
            if model.sidebarCollapsed { setTrafficLights(visible: p) }
        }
    }

    /// Arc-style: with the sidebar hidden, hover the left edge to peek it.
    @ViewBuilder
    private var peekLayer: some View {
        Color.clear
            .frame(width: 8)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { h in if h { withAnimation(Theme.spring) { peeking = true } } }

        if peeking {
            Sidebar(topInset: 34)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Theme.frame.opacity(0.76)))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.hairline))
                        .shadow(color: .black.opacity(0.55), radius: 24, x: 6)
                )
                .padding(6)
                .onHover { h in
                    if !h && model.sheet == nil {
                        withAnimation(Theme.spring) { peeking = false }
                    }
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
        }
    }

    private func configure(_ window: NSWindow) {
        model.window = window
        window.backgroundColor = Theme.frameNS
        window.isMovableByWindowBackground = true
        if window.toolbar == nil {
            window.toolbar = NSToolbar(identifier: "main")
        }
        window.toolbarStyle = .unifiedCompact
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        setTrafficLights(visible: !model.sidebarCollapsed)
    }

    private func setTrafficLights(visible: Bool) {
        guard let window = model.window else { return }
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(type)?.animator().alphaValue = visible ? 1 : 0
        }
    }
}

// MARK: - Viewport card

struct Viewport: View {
    @EnvironmentObject private var model: BrowserModel
    let accent: Accent

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)

        ZStack(alignment: .top) {
            shape
                .fill(Theme.card)
                .shadow(color: .black.opacity(0.5), radius: 18, y: 6)

            WebHost(activeTab: model.activeTab)

            if let tab = model.activeTab {
                LoadBar(tab: tab, accent: accent)
            }

            if model.sites.isEmpty {
                EmptyState()
            }
        }
        .overlay {
            let working = model.activeTabIsWorking
            AccentTimeline(animated: working) { phase in
                ZStack {
                    shape.strokeBorder(Theme.hairline, lineWidth: 1)
                    shape.strokeBorder(working || model.treatment == .glow
                                       ? accent.rim(phase: phase, animated: working)
                                       : AnyShapeStyle(accent.primary),
                                       lineWidth: 1)
                        .opacity(working ? 0.55 : (model.treatment == .glow ? 0.42 : 0.14))
                }
            }
            .allowsHitTesting(false)
            .animation(Theme.spring, value: accent)
            .animation(Theme.snappy, value: working)
        }
    }
}

struct LoadBar: View {
    @ObservedObject var tab: WebTab
    let accent: Accent

    var body: some View {
        GeometryReader { geo in
            AccentTimeline(animated: tab.isLoading) { phase in
                Capsule()
                    .fill(accent.fill(phase: phase, animated: tab.isLoading))
                    .frame(width: geo.size.width * max(0.04, tab.progress), height: 2)
                    .shadow(color: accent.primary.opacity(0.8), radius: 3)
            }
            .opacity(tab.isLoading ? 1 : 0)
            .animation(.easeOut(duration: 0.25), value: tab.progress)
            .animation(.easeOut(duration: 0.4), value: tab.isLoading)
        }
        .frame(height: 2)
        .padding(.horizontal, Theme.cardRadius / 2)
        .allowsHitTesting(false)
    }
}

/// Ambient Glow treatment: faint accent wash bleeding from the rail into the frame.
struct AmbientWash: View {
    let accent: Accent
    let isWorking: Bool

    var body: some View {
        AccentTimeline(animated: isWorking) { phase in
            Rectangle()
                .fill(accent.fill(phase: phase, animated: isWorking))
                .mask(LinearGradient(colors: [.white.opacity(0.10), .clear],
                                     startPoint: .leading, endPoint: UnitPoint(x: 0.35, y: 0.5)))
        }
        .allowsHitTesting(false)
        .animation(Theme.spring, value: accent)
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().strokeBorder(Theme.hairline))
            .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
    }
}

struct EmptyState: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        VStack(spacing: 10) {
            Text("No AIs yet")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Button("Add an AI") { model.sheet = .add }
            Button("Restore defaults") { model.restoreDefaults() }
                .buttonStyle(.link)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Grabs the hosting NSWindow once the view is attached.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let v = AccessorView()
        v.onWindow = onWindow
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class AccessorView: NSView {
        var onWindow: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { DispatchQueue.main.async { self.onWindow?(window) } }
        }
    }
}
