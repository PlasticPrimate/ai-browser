import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draggingID: UUID?

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Settings")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("v\(appVersion)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textDim)
            }

            // Highlight style
            VStack(alignment: .leading, spacing: 8) {
                Text("Highlight Style")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                Picker("", selection: $model.treatment) {
                    ForEach(HighlightTreatment.allCases) { t in
                        Text(t.label).tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            // Memory / inactive tab unloading
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Suspend Inactive Tabs")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.textDim)
                        Text("\(model.loadedSiteIDs.count) of \(model.sites.count) loaded")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textDim.opacity(0.75))
                    }
                    Spacer()
                    Picker("", selection: $model.sleepInterval) {
                        ForEach(TabSleepInterval.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 96)
                }
                Text("Tabs are never suspended while an AI is working or while you have unsent text. The timer starts only after work and typing stop.")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textDim.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Pinned AIs management (drag or arrows to reorder)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Pinned AIs")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                    Spacer()
                    Button {
                        model.sheet = .add
                    } label: {
                        Label("Add AI", systemImage: "plus")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                VStack(spacing: 4) {
                    ForEach(Array(model.sites.enumerated()), id: \.element.id) { index, site in
                        HStack(spacing: 10) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.textDim.opacity(0.65))
                                .frame(width: 14)

                            FaviconView(site: site, size: 18)

                            Circle()
                                .fill(site.accent.fill(phase: 0))
                                .frame(width: 8, height: 8)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(site.name)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(site.host)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(Theme.textDim)
                            }

                            Spacer()

                            HStack(spacing: 2) {
                                Button {
                                    model.moveSite(id: site.id, by: -1)
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.system(size: 10, weight: .semibold))
                                        .frame(width: 20, height: 20)
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(Theme.textDim)
                                .disabled(index == 0)
                                .opacity(index == 0 ? 0.28 : 0.85)
                                .help("Move up")

                                Button {
                                    model.moveSite(id: site.id, by: 1)
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .frame(width: 20, height: 20)
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(Theme.textDim)
                                .disabled(index == model.sites.count - 1)
                                .opacity(index == model.sites.count - 1 ? 0.28 : 0.85)
                                .help("Move down")
                            }

                            Button("Edit") {
                                model.sheet = .edit(site)
                            }
                            .buttonStyle(.borderless)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textDim)
                            .padding(.leading, 4)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Theme.card)
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(draggingID == site.id ? site.accent.primary.opacity(0.6) : Theme.hairline))
                        )
                        .opacity(draggingID == site.id ? 0.65 : 1)
                        .onDrag {
                            draggingID = site.id
                            return NSItemProvider(object: site.id.uuidString as NSString)
                        }
                        .onDrop(of: [.text], delegate: SiteReorderDropDelegate(
                            targetID: site.id,
                            draggingID: $draggingID,
                            model: model
                        ))
                    }
                }

                Text("Drag rows or use arrows to reorder (updates ⌘1–⌘9).")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textDim.opacity(0.8))
            }

            HStack {
                if let check = model.checkForUpdates {
                    Button("Check for Updates…") {
                        dismiss()
                        DispatchQueue.main.async { check() }
                    }
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 440)
        .background(Theme.frame)
        .preferredColorScheme(.dark)
    }
}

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
