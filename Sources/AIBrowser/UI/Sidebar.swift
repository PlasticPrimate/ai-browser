import SwiftUI

struct Sidebar: View {
    @EnvironmentObject private var model: BrowserModel
    var topInset: CGFloat = 47   // clears centered traffic lights (midY=26, bottom~33)

    var body: some View {
        VStack(spacing: 10) {
            HomeRailButton()

            ForEach(model.sites) { site in
                RailIcon(site: site, index: model.sites.firstIndex(of: site) ?? 0)
            }

            Spacer(minLength: 0)

            VStack(spacing: 6) {
                RailUtilityButton(symbol: "gearshape", help: "Settings  ⌘,") {
                    model.sheet = .settings
                }
                RailUtilityButton(symbol: "sidebar.left", help: model.sidebarCollapsed ? "Show sidebar  ⌘S" : "Hide sidebar  ⌘S") {
                    model.toggleSidebar()
                }
            }
            .padding(.bottom, 12)
        }
        .padding(.top, topInset)
        .frame(width: Theme.railWidth)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .trailing) {
            if model.treatment == .glow, let accent = model.selectedSite?.accent {
                EdgeTint(accent: accent, isWorking: model.activeTabIsWorking)
            }
        }
    }
}

// MARK: - Rail icon

struct RailIcon: View {
    let site: AISite
    let index: Int

    @EnvironmentObject private var model: BrowserModel
    @ViewState private var hovering = false

    private var isSelected: Bool { site.id == model.selectedID && !model.showingHome }
    private var isSuspendedSelected: Bool { model.isSuspendedSelected(site) }
    private var isActive: Bool { isSelected && !isSuspendedSelected }
    private var activity: AIActivityState { model.activity(for: site) }
    private var treatment: HighlightTreatment { model.treatment }
    private var isWorking: Bool { activity == .working }
    private var isDone: Bool { activity == .done }

    private struct TileState: Equatable {
        let isActive: Bool
        let isSuspended: Bool
        let hovering: Bool
        let activity: AIActivityState
    }

    private var tileState: TileState {
        TileState(isActive: isActive, isSuspended: isSuspendedSelected, hovering: hovering, activity: activity)
    }

    var body: some View {
        Button { model.select(site) } label: {
            ZStack {
                AccentTimeline(animated: isWorking) { phase in
                    tileBackground(phase: phase)
                }
                .animation(.easeOut(duration: 0.14), value: tileState)

                // Keep icon crisp with zero lingering filter/shadow holdover after the tile fill leaves.
                FaviconView(site: site)
                    .opacity(isActive ? 1 : (isWorking || isDone ? 0.88 : (hovering ? 0.92 : (isSuspendedSelected ? 0.45 : 0.68))))
                    .saturation(isActive || isWorking || isDone || hovering ? 1 : 0.35)
                    .transaction { $0.animation = nil }
            }
            .frame(width: Theme.tileWidth, height: Theme.tileHeight)
            .overlay(alignment: .topTrailing) {
                if isDone {
                    DoneBadge(accent: site.accent)
                        .offset(x: 4, y: -4)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .scaleEffect(hovering && !isActive ? 1.04 : 1)
            .animation(.easeOut(duration: 0.14), value: hovering)
            .frame(width: Theme.railWidth, height: Theme.tileHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in hovering = h }
        .help(index < 9 ? "\(site.name)   ⌘\(index + 1)" : site.name)
        .contextMenu {
            // Defer actions out of AppKit's NSMenu tracking loop so SwiftUI & WebKit update cleanly.
            Button("Reload") {
                hovering = false
                DispatchQueue.main.async {
                    if model.isLoaded(site) {
                        model.tab(for: site).webView.reload()
                    } else {
                        model.select(site)
                    }
                }
            }
            Button("Go to Home Page") {
                hovering = false
                DispatchQueue.main.async {
                    model.select(site)
                    model.goHome()
                }
            }
            if model.isLoaded(site) {
                Button("Suspend") {
                    hovering = false
                    DispatchQueue.main.async {
                        model.suspendTab(for: site.id, manual: true)
                    }
                }
            }
            Divider()
            Button("Edit…") {
                hovering = false
                DispatchQueue.main.async { model.sheet = .edit(site) }
            }
            if !site.isBuiltIn {
                Button("Remove", role: .destructive) {
                    hovering = false
                    DispatchQueue.main.async { model.remove(site) }
                }
            }
        }
    }

    @ViewBuilder
    private func tileBackground(phase: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
        let accent = site.accent
        // Lit when actively selected (not suspended) OR working in the background (dimmed).
        let isLit = isActive || isWorking
        let intensity: Double = isActive ? 1.0 : (isWorking ? 0.46 : 0.0)

        ZStack {
            // Stable unlit hover/suspended base layer
            shape
                .fill(hovering && !isLit ? Theme.hover : .clear)
                .overlay(
                    shape.strokeBorder(
                        isSuspendedSelected
                            ? Theme.hairline.opacity(1.8)
                            : (isDone && !isLit ? accent.primary.opacity(0.26) : (hovering && !isLit ? Theme.hairline : .clear)),
                        style: isSuspendedSelected ? StrokeStyle(lineWidth: 1, dash: [3, 3]) : StrokeStyle(lineWidth: 1)
                    )
                )

            // Stable lit highlight layer driven purely by opacity
            switch treatment {
            case .rim:
                ZStack {
                    shape.fill(Theme.card.opacity(isActive ? 0.92 : 0.65))
                        .overlay(shape.fill(accent.primary.opacity(0.14 * intensity)))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.09 * intensity), .clear],
                                                           startPoint: .top, endPoint: .center)))
                    shape.strokeBorder(accent.rim(phase: phase, animated: isWorking),
                                       lineWidth: isActive ? 1.5 : 1.25)
                        .shadow(color: accent.primary.opacity(0.48 * intensity), radius: isActive ? 8 : 5)
                }
                .opacity(isLit ? intensity : 0)

            case .glow:
                ZStack {
                    Capsule()
                        .fill(accent.fill(phase: phase, animated: isWorking))
                        .frame(width: 46, height: 32)
                        .blur(radius: 15)
                        .opacity(0.72)
                    shape.fill(Color.white.opacity(0.06))
                        .overlay(shape.strokeBorder(accent.rim(phase: phase, animated: isWorking), lineWidth: 0.9)
                            .opacity(0.55))
                }
                .opacity(isLit ? intensity : 0)

            case .tile:
                shape.fill(accent.fill(phase: phase, animated: isWorking))
                    .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.24), .clear],
                                                       startPoint: .top, endPoint: .center)))
                    .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                    .compositingGroup()
                    .shadow(color: accent.primary.opacity(0.38), radius: 8, y: 2)
                    .opacity(isActive ? 1.0 : (isWorking ? 0.42 : 0.0))
            }
        }
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(Theme.snappy, value: configuration.isPressed)
    }
}

// MARK: - Utility buttons

struct RailUtilityButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Color.white.opacity(hovering ? 0.88 : 0.44))
                .frame(width: Theme.tileWidth, height: 42)
                .background(
                    RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
                        .fill(hovering ? Theme.hover : .clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
                                .strokeBorder(hovering ? Theme.hairline : .clear, lineWidth: 1)
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in withAnimation(Theme.snappy) { hovering = h } }
        .help(help)
    }
}

/// Small completion checkmark badge shown when an AI finishes a response.
struct DoneBadge: View {
    let accent: Accent

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.frame)
                .frame(width: 16, height: 16)
            Circle()
                .fill(accent.fill(phase: 0, animated: false))
                .frame(width: 12, height: 12)
            Image(systemName: "checkmark")
                .font(.system(size: 7.5, weight: .bold))
                .foregroundStyle(Color.black.opacity(0.85))
        }
        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
        .allowsHitTesting(false)
    }
}

/// Ambient Glow: a soft vertical tint along the rail's inner edge.
struct EdgeTint: View {
    let accent: Accent
    let isWorking: Bool

    var body: some View {
        AccentTimeline(animated: isWorking) { phase in
            ZStack(alignment: .trailing) {
                Rectangle()
                    .fill(accent.fill(phase: phase, animated: isWorking))
                    .frame(width: 18)
                    .blur(radius: 14)
                    .opacity(0.22)
                Rectangle()
                    .fill(accent.fill(phase: phase, animated: isWorking))
                    .frame(width: 1)
                    .opacity(0.35)
            }
            .mask(LinearGradient(colors: [.clear, .white, .white, .clear],
                                 startPoint: .top, endPoint: .bottom))
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}
