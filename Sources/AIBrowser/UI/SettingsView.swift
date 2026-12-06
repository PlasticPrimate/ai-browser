import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.dismiss) private var dismiss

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

            // Pinned AIs management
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
                    ForEach(model.sites) { site in
                        HStack(spacing: 10) {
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
                            Button("Edit") {
                                model.sheet = .edit(site)
                            }
                            .buttonStyle(.borderless)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textDim)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Theme.card)
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Theme.hairline))
                        )
                    }
                }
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
        .frame(width: 420)
        .background(Theme.frame)
        .preferredColorScheme(.dark)
    }
}
