import SwiftUI
import AppKit

struct RootView: View {
    @EnvironmentObject private var model: BrowserModel
    @ViewState private var peeking = false

    private var accent: Accent {
        model.showingHome ? .solid("#A1A1AA") : (model.selectedSite?.accent ?? .solid("#A1A1AA"))
    }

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
            case .plan(let site):
                PlanEditor(site: site)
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
            Sidebar(topInset: 41)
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
        window.toolbarStyle = .unified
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

            // Home hides every web view but keeps them attached and streaming.
            WebHost(tabID: model.showingHome ? nil : model.activeTab?.instanceID,
                    webView: model.showingHome ? nil : model.activeTab?.webView)

            if let tab = model.activeTab, !model.showingHome {
                LoadBar(tab: tab, accent: accent)
            }

            if model.showingHome {
                HomeView()
            } else if model.sites.isEmpty {
                EmptyState()
            } else if let site = model.selectedSite, model.activeTab == nil {
                SuspendedState(site: site)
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

struct SuspendedState: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let site: AISite
    @ViewState private var hovered = false

    var body: some View {
        ZStack {
            // Subtle off-center atmospheric presence anchored to the resting site's accent.
            RadialGradient(
                colors: [
                    site.accent.primary.opacity(hovered ? 0.085 : 0.045),
                    site.accent.primary.opacity(hovered ? 0.025 : 0.01),
                    .clear,
                ],
                center: UnitPoint(x: 0.5, y: 0.44),
                startRadius: 12,
                endRadius: 340
            )
            .allowsHitTesting(false)

            Button {
                model.wakeTab(for: site)
            } label: {
                VStack(spacing: 18) {
                    let tile = RoundedRectangle(cornerRadius: 18, style: .continuous)
                    ZStack {
                        tile
                            .fill(Color.white.opacity(hovered ? 0.055 : 0.03))
                            .shadow(color: .black.opacity(0.36), radius: 18, y: 8)
                        tile
                            .strokeBorder(
                                hovered
                                    ? site.accent.primary.opacity(0.32)
                                    : Color.white.opacity(0.08),
                                lineWidth: 1
                            )
                        FaviconView(site: site, size: 28)
                            .transaction { $0.animation = nil }
                            .saturation(hovered ? 1.0 : 0.32)
                            .opacity(hovered ? 0.96 : 0.62)
                    }
                    .frame(width: 64, height: 64)
                    .scaleEffect(hovered && !reduceMotion ? 1.035 : 1.0)

                    (
                        Text(site.name)
                            .fontWeight(.medium)
                            .foregroundStyle(Color.white.opacity(hovered ? 0.95 : 0.86))
                        + Text(" is suspended")
                            .fontWeight(.regular)
                            .foregroundStyle(Color.white.opacity(hovered ? 0.66 : 0.54))
                    )
                    .font(.system(size: 15))
                    .tracking(-0.2)
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(y: -12)
            .onHover { isOver in
                let anim: Animation? = reduceMotion ? nil : .easeOut(duration: 0.22)
                withAnimation(anim) { hovered = isOver }
            }
            .accessibilityLabel("\(site.name) is suspended")
            .accessibilityHint("Click to wake \(site.name)")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { model.wakeTab(for: site) }
        .onChange(of: site.id) { _, _ in hovered = false }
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

/// Grabs the hosting NSWindow once attached and keeps the traffic lights centered
/// in the sidebar rail and vertically aligned with the top header text.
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
        private var frameObs: NSKeyValueObservation?
        private var observers: [NSObjectProtocol] = []
        private var isRepositioning = false
        private var naturalPitch: CGFloat?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            cleanup()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window else { return }
                self.onWindow?(window)
                self.attachTrafficLightPin(to: window)
                self.positionTrafficLights(in: window)
            }
        }

        private func attachTrafficLightPin(to window: NSWindow) {
            if let close = window.standardWindowButton(.closeButton),
               let mini = window.standardWindowButton(.miniaturizeButton) {
                let p = mini.frame.minX - close.frame.minX
                if p > 10 { naturalPitch = p }
                frameObs = close.observe(\.frame, options: [.new]) { [weak self, weak window] _, _ in
                    guard let self, let window, !self.isRepositioning else { return }
                    self.positionTrafficLights(in: window)
                }
            }
            let nc = NotificationCenter.default
            for name in [NSWindow.didResizeNotification,
                         NSWindow.didExitFullScreenNotification,
                         NSWindow.didBecomeKeyNotification,
                         NSWindow.didResignKeyNotification] {
                observers.append(nc.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] _ in
                    guard let self, let window else { return }
                    self.positionTrafficLights(in: window)
                })
            }
        }

        private func positionTrafficLights(in window: NSWindow) {
            guard !isRepositioning,
                  !window.styleMask.contains(.fullScreen),
                  let close = window.standardWindowButton(.closeButton),
                  let mini = window.standardWindowButton(.miniaturizeButton),
                  let zoom = window.standardWindowButton(.zoomButton),
                  let container = close.superview else { return }

            let btnW = close.frame.width
            let btnH = close.frame.height
            let pitch = naturalPitch ?? max(mini.frame.minX - close.frame.minX, btnW + 6)
            let groupW = btnW + pitch * 2

            let startWinX = ((Theme.railWidth - groupW) / 2).rounded()
            let winTargetY = window.frame.height - Theme.trafficLightMidY - btnH / 2
            let originInSuper = container.convert(NSPoint(x: startWinX, y: winTargetY), from: nil)

            isRepositioning = true
            defer { isRepositioning = false }
            for (i, b) in [close, mini, zoom].enumerated() {
                let target = NSPoint(x: (originInSuper.x + CGFloat(i) * pitch).rounded(),
                                     y: originInSuper.y.rounded())
                if abs(b.frame.origin.x - target.x) > 0.5 || abs(b.frame.origin.y - target.y) > 0.5 {
                    b.setFrameOrigin(target)
                }
            }
        }

        private func cleanup() {
            frameObs = nil
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers.removeAll()
        }

        deinit { cleanup() }
    }
}
