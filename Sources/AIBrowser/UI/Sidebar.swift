import SwiftUI

struct Sidebar: View {
    @EnvironmentObject private var model: BrowserModel
    @Namespace private var ns
    var topInset: CGFloat = 44   // clears .unifiedCompact traffic lights (y=13..27)

    var body: some View {
        VStack(spacing: 10) {
            Color.clear.frame(height: topInset)

            ForEach(Array(model.sites.enumerated()), id: \.element.id) { index, site in
                RailIcon(site: site,
                         index: index,
                         isActive: site.id == model.selectedID,
                         treatment: model.treatment,
                         namespace: ns)
            }

            Capsule()
                .fill(Theme.hairline)
                .frame(width: 24, height: 1)
                .padding(.vertical, 2)

            AddButton()

            Spacer(minLength: 0)

            RailUtilityButton(symbol: "sidebar.left", help: "Hide sidebar  ⌘S") {
                model.toggleSidebar()
            }
            .padding(.bottom, 14)
        }
        .frame(width: Theme.railWidth)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .trailing) {
            if model.treatment == .glow, let accent = model.selectedSite?.accent {
                EdgeTint(accent: accent)
            }
        }
    }
}

// MARK: - Rail icon

struct RailIcon: View {
    let site: AISite
    let index: Int
    let isActive: Bool
    let treatment: HighlightTreatment
    let namespace: Namespace.ID

    @EnvironmentObject private var model: BrowserModel
    @ViewState private var hovering = false

    var body: some View {
        Button { model.select(site) } label: {
            AccentTimeline(animated: isActive && site.accent.isAnimated) { phase in
                ZStack(alignment: .leading) {
                    if isActive {
                        Capsule(style: .continuous)
                            .fill(site.accent.fill(phase: phase))
                            .frame(width: 3, height: 20)
                            .shadow(color: site.accent.primary.opacity(0.65), radius: 5)
                            .matchedGeometryEffect(id: "indicator", in: namespace)
                            .offset(x: 4)
                    }
                    tile(phase: phase)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: Theme.railWidth, height: Theme.tile)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in withAnimation(Theme.snappy) { hovering = h } }
        .help(index < 9 ? "\(site.name)   ⌘\(index + 1)" : site.name)
        .contextMenu {
            Button("Reload") { model.tab(for: site).webView.reload() }
            Button("Go to Home Page") { model.tab(for: site).webView.load(URLRequest(url: site.url)) }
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

        ZStack {
            switch treatment {
            case .rim:
                if isActive {
                    shape.fill(Theme.card.opacity(0.92))
                        .overlay(shape.fill(accent.primary.opacity(0.14)))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.09), .clear],
                                                           startPoint: .top, endPoint: .center)))
                    shape.strokeBorder(accent.rim(phase: phase), lineWidth: 1.5)
                        .shadow(color: accent.primary.opacity(0.48), radius: 8)
                } else {
                    shape.fill(hovering ? Theme.hover : .clear)
                        .overlay(shape.strokeBorder(hovering ? Theme.hairline : .clear, lineWidth: 1))
                }

            case .glow:
                if isActive {
                    Circle()
                        .fill(accent.fill(phase: phase))
                        .frame(width: 34, height: 34)
                        .blur(radius: 14)
                        .opacity(0.72)
                    shape.fill(Color.white.opacity(0.06))
                        .overlay(shape.strokeBorder(accent.rim(phase: phase), lineWidth: 0.9).opacity(0.55))
                } else {
                    shape.fill(hovering ? Theme.hover : .clear)
                }

            case .tile:
                if isActive {
                    shape.fill(accent.fill(phase: phase))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.24), .clear],
                                                           startPoint: .top, endPoint: .center)))
                        .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                        .shadow(color: accent.primary.opacity(0.38), radius: 9, y: 2)
                } else {
                    shape.fill(hovering ? Theme.hover : .clear)
                }
            }

            FaviconView(site: site)
                .opacity(isActive ? 1 : (hovering ? 0.92 : 0.62))
                .saturation(isActive || hovering ? 1 : 0.25)
                .shadow(color: .black.opacity(isActive ? 0.32 : 0), radius: 2, y: 1)
        }
        .frame(width: Theme.tile, height: Theme.tile)
        .scaleEffect(hovering && !isActive ? 1.05 : 1)
        .animation(Theme.spring, value: isActive)
        .animation(Theme.snappy, value: hovering)
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(Theme.snappy, value: configuration.isPressed)
    }
}

// MARK: - Add / utility buttons

struct AddButton: View {
    @EnvironmentObject private var model: BrowserModel
    @ViewState private var hovering = false

    var body: some View {
        Button { model.sheet = .add } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hovering ? Theme.hover : .clear)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(hovering ? 0.18 : 0.09),
                                  style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(hovering ? 0.85 : 0.42))
                    .rotationEffect(.degrees(hovering ? 90 : 0))
            }
            .frame(width: 34, height: 34)
            .frame(width: Theme.railWidth, height: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in withAnimation(Theme.spring) { hovering = h } }
        .help("Add an AI  ⌘T")
    }
}

struct RailUtilityButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Color.white.opacity(hovering ? 0.75 : 0.32))
                .frame(width: 30, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovering ? Theme.hover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in withAnimation(Theme.snappy) { hovering = h } }
        .help(help)
    }
}

/// Ambient Glow: a soft vertical tint along the rail's inner edge.
struct EdgeTint: View {
    let accent: Accent

    var body: some View {
        AccentTimeline(animated: accent.isAnimated) { phase in
            ZStack(alignment: .trailing) {
                Rectangle()
                    .fill(accent.fill(phase: phase))
                    .frame(width: 18)
                    .blur(radius: 14)
                    .opacity(0.22)
                Rectangle()
                    .fill(accent.fill(phase: phase))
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
