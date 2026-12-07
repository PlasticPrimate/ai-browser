import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draggingID: UUID?

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private var loadedCount: Int {
        model.sites.filter { model.isLoaded($0) }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 24) {
                pinnedAIsSection
                memorySection
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)

            footer
        }
        .frame(width: 488)
        .background(Theme.frame)
        .preferredColorScheme(.dark)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Settings")
                .font(.system(size: 16, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(Color.white.opacity(0.95))
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    // MARK: - Pinned AIs

    private var pinnedAIsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                Text("Pinned AIs")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.72))

                Spacer()

                Button {
                    model.sheet = .add
                } label: {
                    Label("Add AI", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            groupedContainer {
                if model.sites.isEmpty {
                    emptySitesState
                } else if model.sites.count > 7 {
                    ScrollView(.vertical, showsIndicators: true) {
                        pinnedRowsList
                    }
                    .frame(height: 356)
                } else {
                    pinnedRowsList
                }
            }

            Text("Drag rows or use arrows to reorder. Position sets ⌘1–⌘9 shortcuts.")
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.54))
                .padding(.leading, 2)
        }
    }

    private var pinnedRowsList: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.sites.enumerated()), id: \.element.id) { index, site in
                PinnedAIRow(
                    site: site,
                    index: index,
                    totalCount: model.sites.count,
                    isLoaded: model.isLoaded(site),
                    activity: model.activity(for: site),
                    isDragging: draggingID == site.id,
                    onMoveUp: { model.moveSite(id: site.id, by: -1) },
                    onMoveDown: { model.moveSite(id: site.id, by: 1) },
                    onEdit: { model.sheet = .edit(site) }
                )
                .onDrag {
                    draggingID = site.id
                    return NSItemProvider(object: site.id.uuidString as NSString)
                }
                .onDrop(of: [.text], delegate: SiteReorderDropDelegate(
                    targetID: site.id,
                    draggingID: $draggingID,
                    model: model
                ))

                if index < model.sites.count - 1 {
                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 1)
                        .padding(.leading, 68)
                }
            }
        }
    }

    private var emptySitesState: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("No pinned AIs")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.9))
                Text("Add a site or restore the built-in defaults.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.white.opacity(0.56))
            }
            Spacer()
            Button("Restore Defaults") {
                model.restoreDefaults()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
    }

    // MARK: - Memory

    private var memorySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text("Memory")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.72))

                Spacer()

                MemoryFootprintStrip(sites: model.sites, loadedCount: loadedCount) { site in
                    model.isLoaded(site)
                }
            }

            groupedContainer {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 12) {
                        Text("Suspend inactive tabs")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.93))

                        Spacer()

                        Picker("Suspend inactive tabs", selection: $model.sleepInterval) {
                            ForEach(TabSleepInterval.allCases) { option in
                                Text(option.label).tag(option)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 108)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)

                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 1)
                        .padding(.horizontal, 14)

                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.54))
                            .padding(.top, 1.5)
                            .accessibilityHidden(true)

                        Text("Tabs never suspend while an AI is working or while unsent text is in the composer. The idle timer starts only after work and typing stop.")
                            .font(.system(size: 11.5))
                            .lineSpacing(2.5)
                            .foregroundStyle(Color.white.opacity(0.60))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                }
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 12) {
            if let check = model.checkForUpdates {
                Button("Check for Updates…") {
                    dismiss()
                    DispatchQueue.main.async { check() }
                }
            }

            Text("v\(appVersion)")
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.52))

            Spacer()

            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    // MARK: - Shared Grouped Surface

    private func groupedContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return content()
            .background(shape.fill(Theme.card))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - Pinned AI Row

private struct PinnedAIRow: View {
    let site: AISite
    let index: Int
    let totalCount: Int
    let isLoaded: Bool
    let activity: AIActivityState
    let isDragging: Bool
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onEdit: () -> Void

    @ViewState private var hovered = false

    private var shortcutLabel: String? {
        index < 9 ? "⌘\(index + 1)" : nil
    }

    private var stateHelp: String {
        if activity == .working { return "Working" }
        return isLoaded ? "Loaded in memory" : "Suspended"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(hovered || isDragging ? 0.62 : 0.28))
                .frame(width: 14)
                .accessibilityHidden(true)

            FaviconView(site: site, size: 20)
                .transaction { $0.animation = nil }

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 6) {
                    Text(site.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.93))
                        .lineLimit(1)

                    statusDot
                        .help(stateHelp)

                    if activity == .working {
                        Text("Working")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.58))
                    }
                }

                Text(site.host)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.white.opacity(0.54))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            HStack(spacing: 2) {
                SettingsIconButton(
                    systemName: "chevron.up",
                    help: "Move \(site.name) up",
                    disabled: index == 0,
                    action: onMoveUp
                )
                SettingsIconButton(
                    systemName: "chevron.down",
                    help: "Move \(site.name) down",
                    disabled: index == totalCount - 1,
                    action: onMoveDown
                )
            }

            SettingsTextButton(title: "Edit", accessibilityLabel: "Edit \(site.name)", action: onEdit)

            shortcutSlot
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(rowBackground)
        .opacity(isDragging ? 0.72 : 1)
        .contentShape(Rectangle())
        .onHover { isOver in
            withAnimation(.easeOut(duration: 0.12)) {
                hovered = isOver
            }
        }
    }

    @ViewBuilder
    private var statusDot: some View {
        if isLoaded {
            Circle()
                .fill(site.accent.fill(phase: 0))
                .frame(width: 6.5, height: 6.5)
        } else {
            Circle()
                .strokeBorder(site.accent.primary.opacity(0.55), lineWidth: 1.2)
                .frame(width: 6.5, height: 6.5)
        }
    }

    @ViewBuilder
    private var shortcutSlot: some View {
        if let label = shortcutLabel {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.58))
                .frame(width: 30, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                        )
                )
        } else {
            Color.clear.frame(width: 30, height: 20)
        }
    }

    private var rowBackground: Color {
        if isDragging {
            return site.accent.primary.opacity(0.10)
        }
        return hovered ? Color.white.opacity(0.045) : .clear
    }
}

// MARK: - Live Memory Footprint Strip

private struct MemoryFootprintStrip: View {
    let sites: [AISite]
    let loadedCount: Int
    let isLoaded: (AISite) -> Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(sites) { site in
                    let loaded = isLoaded(site)
                    Group {
                        if loaded {
                            Circle().fill(site.accent.fill(phase: 0))
                        } else {
                            Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
                        }
                    }
                    .frame(width: 5.5, height: 5.5)
                    .help("\(site.name): \(loaded ? "Loaded" : "Suspended")")
                }
            }
            .accessibilityHidden(true)

            Text("\(loadedCount) of \(sites.count) loaded")
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.56))
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Compact Interactive Controls

private struct SettingsIconButton: View {
    let systemName: String
    let help: String
    let disabled: Bool
    let action: () -> Void

    @ViewState private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(disabled ? 0.22 : (hovered ? 0.92 : 0.56)))
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hovered && !disabled ? Color.white.opacity(0.09) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hovered = $0 }
    }
}

private struct SettingsTextButton: View {
    let title: String
    let accessibilityLabel: String
    let action: () -> Void

    @ViewState private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(hovered ? 0.95 : 0.62))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hovered ? Color.white.opacity(0.09) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .onHover { hovered = $0 }
    }
}

// MARK: - Reorder Drop Delegate

private struct SiteReorderDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggingID: UUID?
    let model: BrowserModel

    func dropEntered(info: DropInfo) {
        guard let fromID = draggingID, fromID != targetID else { return }
        model.moveSite(fromID: fromID, toID: targetID)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }
}
