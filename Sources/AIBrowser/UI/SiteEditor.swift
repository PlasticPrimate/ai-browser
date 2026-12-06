import SwiftUI

struct SiteEditor: View {
    let route: SheetRoute
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.dismiss) private var dismiss

    @ViewState private var name = ""
    @ViewState private var urlText = ""
    @ViewState private var accent: Accent = .solid("#5B8CFF")
    @ViewState private var customColor = Color(hex: "#5B8CFF")!

    private static let presets: [(String, Accent)] = [
        ("Off-white", .solid("#F3F2EC")),
        ("Ember", .solid("#E57A44")),
        ("Iridescent", .iridescent),
        ("Silver", .solid("#A1A1AA")),
        ("Azure", .solid("#5B8CFF")),
        ("Mint", .solid("#4ADE9B")),
        ("Rose", .solid("#F472B6")),
        ("Violet", .solid("#A78BFA")),
    ]

    private var editing: AISite? {
        if case .edit(let s) = route { return s }
        return nil
    }

    private var parsedURL: URL? { AISite.normalizedURL(urlText) }
    private var isValid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && parsedURL != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                previewTile
                VStack(alignment: .leading, spacing: 2) {
                    Text(editing == nil ? "Add an AI" : "Edit \(editing!.name)")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Pinned to the rail, kept alive in the background.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textDim)
                }
            }

            field("Name") {
                TextField("Perplexity", text: $name)
            }
            field("URL") {
                TextField("perplexity.ai", text: $urlText)
                    .disabled(editing?.isBuiltIn == true)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Highlight").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.textDim)
                HStack(spacing: 10) {
                    ForEach(Self.presets, id: \.0) { label, value in
                        swatch(value).help(label)
                    }
                    ColorPicker("", selection: $customColor, supportsOpacity: false)
                        .labelsHidden()
                        .help("Custom color")
                        .onChange(of: customColor) { _, c in accent = .solid(c.hexString) }
                }
            }

            HStack {
                if let site = editing, !site.isBuiltIn {
                    Button("Remove", role: .destructive) {
                        model.remove(site)
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(editing == nil ? "Add" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isValid)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(22)
        .frame(width: 400)
        .onAppear {
            if let s = editing {
                name = s.name
                urlText = s.url.absoluteString
                accent = s.accent
                if case .solid(let hex) = s.accent, let c = Color(hex: hex) { customColor = c }
            }
        }
    }

    private var previewTile: some View {
        AccentTimeline(animated: accent.isAnimated) { phase in
            ZStack {
                RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
                    .fill(accent.primary.opacity(0.12))
                RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
                    .strokeBorder(accent.rim(phase: phase), lineWidth: 1.5)
                Text(name.isEmpty ? "+" : String(name.prefix(1)).uppercased())
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
            }
            .frame(width: Theme.tile, height: Theme.tile)
            .shadow(color: accent.primary.opacity(0.4), radius: 7)
        }
    }

    private func swatch(_ value: Accent) -> some View {
        let selected = value == accent
        return Button {
            withAnimation(Theme.snappy) { accent = value }
        } label: {
            Circle()
                .fill(value.fill(phase: 0))
                .frame(width: 20, height: 20)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.15)))
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Color.white.opacity(0.85) : .clear, lineWidth: 1.5))
                .scaleEffect(selected ? 1.08 : 1)
        }
        .buttonStyle(.plain)
    }

    private func field<C: View>(_ label: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.textDim)
            content()
        }
    }

    private func save() {
        guard let url = parsedURL else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if var site = editing {
            site.name = trimmed
            site.url = url
            site.accent = accent
            model.update(site)
        } else {
            model.add(name: trimmed, url: url, accent: accent)
        }
        dismiss()
    }
}
