import SwiftUI

struct Sidebar: View {
    @EnvironmentObject private var model: BrowserModel
    var topInset: CGFloat = 47   // clears centered traffic lights (midY=26, bottom~33)

    var body: some View {
        VStack(spacing: 10) {
            ForEach(Array(model.sites.enumerated()), id: \.element.id) { index, site in
                RailIcon(site: site,
                         index: index,
                         isActive: site.id == model.selectedID,
                         activity: model.activity(for: site),
                         treatment: model.treatment)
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
    let isActive: Bool
    let activity: AIActivityState
    let treatment: HighlightTreatment

    @EnvironmentObject private var model: BrowserModel
    @ViewState private var hovering = false

    private var isWorking: Bool { activity == .working }
    private var isDone: Bool { activity == .done }

    var body: some View {
        Button { model.select(site) } label: {
            AccentTimeline(animated: isWorking) { phase in
                tile(phase: phase)
                    .frame(maxWidth: .infinity)
            }
            .frame(width: Theme.railWidth, height: Theme.tileHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in withAnimation(Theme.snappy) { hovering = h } }
        .help(index < 9 ? "\(site.name)   ⌘\(index + 1)" : site.name)
        .contextMenu {
            Button("Reload") {
                if model.isLoaded(site) {
                    model.tab(for: site).webView.reload()
                } else {
                    model.select(site)
                }
            }
            Button("Go to Home Page") {
                model.select(site)
                model.goHome()
            }
            if model.isLoaded(site) {
                Button("Suspend") { model.suspendTab(for: site.id, manual: true) }
            }
            Divider()
            Button("Edit…") { model.sheet = .edit(site) }
            if !site.isBuiltIn {
                Button("Remove", role: .destructive) { model.remove(site) }
            }
        }
    }

    @ViewBuilder
    private func tile(phase: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
        let accent = site.accent
        // Lit when selected OR working in the background (dimmed when unselected).
        let isLit = isActive || isWorking
        let intensity: Double = isActive ? 1.0 : 0.46

        ZStack {
            switch treatment {
            case .rim:
                if isLit {
                    shape.fill(Theme.card.opacity(isActive ? 0.92 : 0.65))
                        .overlay(shape.fill(accent.primary.opacity(0.14 * intensity)))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.09 * intensity), .clear],
                                                           startPoint: .top, endPoint: .center)))
                    shape.strokeBorder(accent.rim(phase: phase, animated: isWorking),
                                       lineWidth: isActive ? 1.5 : 1.25)
                        .opacity(intensity)
                        .shadow(color: accent.primary.opacity(0.48 * intensity), radius: isActive ? 8 : 5)
                } else {
                    shape.fill(hovering ? Theme.hover : .clear)
                        .overlay(shape.strokeBorder(isDone ? accent.primary.opacity(0.26) : (hovering ? Theme.hairline : .clear),
                                                    lineWidth: 1))
                }

            case .glow:
                if isLit {
                    Capsule()
                        .fill(accent.fill(phase: phase, animated: isWorking))
                        .frame(width: 46, height: 32)
                        .blur(radius: 15)
                        .opacity(0.72 * intensity)
                    shape.fill(Color.white.opacity(0.06 * intensity))
                        .overlay(shape.strokeBorder(accent.rim(phase: phase, animated: isWorking), lineWidth: 0.9)
                            .opacity(0.55 * intensity))
                } else {
                    shape.fill(hovering ? Theme.hover : .clear)
                        .overlay(shape.strokeBorder(isDone ? accent.primary.opacity(0.24) : .clear, lineWidth: 1))
                }

            case .tile:
                if isLit {
                    shape.fill(accent.fill(phase: phase, animated: isWorking))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.24), .clear],
                                                           startPoint: .top, endPoint: .center)))
                        .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                        .opacity(isActive ? 1.0 : 0.42)
                        .shadow(color: accent.primary.opacity(0.38 * intensity), radius: isActive ? 9 : 5, y: 2)
                } else {
                    shape.fill(hovering ? Theme.hover : .clear)
                        .overlay(shape.strokeBorder(isDone ? accent.primary.opacity(0.24) : .clear, lineWidth: 1))
                }
            }

            FaviconView(site: site)
                .opacity(isActive ? 1 : (isWorking || isDone ? 0.86 : (hovering ? 0.92 : 0.62)))
                .saturation(isActive || isWorking || isDone || hovering ? 1 : 0.25)
                .shadow(color: .black.opacity(isActive ? 0.32 : 0), radius: 2, y: 1)
        }
        .frame(width: Theme.tileWidth, height: Theme.tileHeight)
        .overlay(alignment: .topTrailing) {
            if isDone {
                DoneBadge(accent: accent)
                    .offset(x: 4, y: -4)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .scaleEffect(hovering && !isActive ? 1.05 : 1)
        .animation(Theme.spring, value: isActive)
        .animation(Theme.snappy, value: hovering)
        .animation(Theme.snappy, value: activity)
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
