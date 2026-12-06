import SwiftUI

enum Accent: Codable, Hashable {
    case solid(String)   // hex
    case iridescent

    var isAnimated: Bool { self == .iridescent }

    /// Representative single color, used for glows, tints and shadows.
    var primary: Color {
        switch self {
        case .solid(let hex): Color(hex: hex) ?? .white
        case .iridescent: Color(hex: "#B07CFF")!
        }
    }

    /// Flat fill (Soft Tile, indicator pill).
    func fill(phase: Double) -> AnyShapeStyle {
        switch self {
        case .solid: AnyShapeStyle(primary)
        case .iridescent:
            AnyShapeStyle(AngularGradient(colors: Theme.iridescent, center: .center, angle: .degrees(phase)))
        }
    }

    /// Luminous border: bright/dim alternating sweep gives a lit-edge feel.
    func rim(phase: Double) -> AnyShapeStyle {
        switch self {
        case .solid:
            let c = primary
            return AnyShapeStyle(AngularGradient(
                colors: [c, c.opacity(0.35), c.opacity(0.9), c.opacity(0.3), c],
                center: .center, angle: .degrees(-35)))
        case .iridescent:
            return AnyShapeStyle(AngularGradient(colors: Theme.iridescent, center: .center, angle: .degrees(phase)))
        }
    }
}

struct AISite: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var url: URL
    var accent: Accent
    var isBuiltIn: Bool

    var host: String { url.host ?? url.absoluteString }
}

extension AISite {
    static let defaults: [AISite] = [
        AISite(id: UUID(uuidString: "A1B20000-0000-0000-0000-000000000001")!,
               name: "ChatGPT", url: URL(string: "https://chatgpt.com")!,
               accent: .solid("#F3F2EC"), isBuiltIn: true),
        AISite(id: UUID(uuidString: "A1B20000-0000-0000-0000-000000000002")!,
               name: "Claude", url: URL(string: "https://claude.ai")!,
               accent: .solid("#E57A44"), isBuiltIn: true),
        AISite(id: UUID(uuidString: "A1B20000-0000-0000-0000-000000000003")!,
               name: "Antigravity", url: URL(string: "https://antigravity.google.com/remote")!,
               accent: .iridescent, isBuiltIn: true),
        AISite(id: UUID(uuidString: "A1B20000-0000-0000-0000-000000000005")!,
               name: "Google AI Studio", url: URL(string: "https://aistudio.google.com")!,
               accent: .solid("#A78BFA"), isBuiltIn: true),
        AISite(id: UUID(uuidString: "A1B20000-0000-0000-0000-000000000004")!,
               name: "Grok", url: URL(string: "https://grok.com")!,
               accent: .solid("#A1A1AA"), isBuiltIn: true),
    ]

    /// Accepts "perplexity.ai", "https://x.y/z" etc.
    static func normalizedURL(_ text: String) -> URL? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "https://" + s }
        guard let url = URL(string: s), let host = url.host, host.contains(".") else { return nil }
        return url
    }
}
