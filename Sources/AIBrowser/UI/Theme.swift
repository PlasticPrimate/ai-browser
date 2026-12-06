import SwiftUI
import AppKit

enum Theme {
    // Surface palette — graphite frame, hairlines, one rounded card.
    static let frame = Color(hex: "#0C0C0E")!
    static let frameNS = NSColor(srgbRed: 12 / 255, green: 12 / 255, blue: 14 / 255, alpha: 1)
    static let card = Color(hex: "#141416")!
    static let hairline = Color.white.opacity(0.07)
    static let hover = Color.white.opacity(0.06)
    static let textPrimary = Color.white.opacity(0.92)
    static let textDim = Color.white.opacity(0.45)

    // Geometry — traffic lights are centered in the 84pt rail (centerX = 42) and aligned
    // vertically at y = 31pt from top (inline with header text).
    static let railWidth: CGFloat = 84
    static let trafficLightMidY: CGFloat = 26
    static let cardRadius: CGFloat = 12
    static let cardInset: CGFloat = 8
    static let tileWidth: CGFloat = 60
    static let tileHeight: CGFloat = 46
    static let tileRadius: CGFloat = 12
    static let favicon: CGFloat = 26

    // Motion
    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.72)
    static let snappy = Animation.spring(response: 0.22, dampingFraction: 0.8)

    // Iridescent ramp — cool to warm and back, loops seamlessly.
    static let iridescent: [Color] = [
        Color(hex: "#7AA2FF")!, Color(hex: "#B07CFF")!, Color(hex: "#FF7AC6")!,
        Color(hex: "#FFB36B")!, Color(hex: "#6BFFD8")!, Color(hex: "#7AA2FF")!,
    ]
}

enum HighlightTreatment: String, CaseIterable, Identifiable {
    case rim, glow, tile
    var id: String { rawValue }
    var label: String {
        switch self {
        case .rim: "Gradient Rim"
        case .glow: "Ambient Glow"
        case .tile: "Soft Tile"
        }
    }
}

extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt64(s, radix: 16) else { return nil }
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    var hexString: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#FFFFFF" }
        let r = Int((c.redComponent * 255).rounded()), g = Int((c.greenComponent * 255).rounded()), b = Int((c.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

/// Drives a continuously rotating phase (degrees) only when an AI is actively working.
/// Uses TimelineView's built-in `paused` flag so view identity stays stable (no flash on toggle).
struct AccentTimeline<Content: View>: View {
    let animated: Bool
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let active = animated && !reduceMotion
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { ctx in
            let phase = active
                ? ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.6) / 2.6 * 360
                : 0
            content(phase)
        }
    }
}

/// The Command Line Tools ship without SwiftUI's macro plugin, and this SDK declares
/// `@State` as a macro. Aliasing the underlying property-wrapper type sidesteps the macro.
typealias ViewState = SwiftUI.State
