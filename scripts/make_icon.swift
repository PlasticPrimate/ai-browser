// Draws the app icon: graphite squircle, a rail with four accent dots, a rounded card.
// Usage: swift scripts/make_icon.swift <output-1024.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.dropFirst().first ?? "icon_1024.png"

let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

func hex(_ s: String, _ a: CGFloat = 1) -> NSColor {
    let v = UInt64(s.dropFirst(), radix: 16)!
    return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                   blue: CGFloat(v & 0xFF) / 255, alpha: a)
}

// Squircle body (Big Sur grid: 824pt body centered in 1024).
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.45).cgColor)
hex("#0C0C0E").setFill(); bodyPath.fill()
ctx.restoreGState()
NSGradient(colors: [hex("#1B1B1F"), hex("#0B0B0D")])!.draw(in: bodyPath, angle: -90)
hex("#FFFFFF", 0.08).setStroke(); bodyPath.lineWidth = 3; bodyPath.stroke()

// Card
let card = NSRect(x: 330, y: 170, width: 524, height: 684)
let cardPath = NSBezierPath(roundedRect: card, xRadius: 58, yRadius: 58)
NSGradient(colors: [hex("#1E1E22"), hex("#151518")])!.draw(in: cardPath, angle: -90)
hex("#E57A44", 0.35).setStroke(); cardPath.lineWidth = 4; cardPath.stroke()

// Rail dots: ChatGPT, Claude (active, rimmed), Antigravity, Grok
let cx: CGFloat = 230
let ys: [CGFloat] = [720, 590, 460, 330]
let colors = [hex("#F3F2EC"), hex("#E57A44"), hex("#B07CFF"), hex("#A1A1AA")]
for (i, y) in ys.enumerated() {
    let r: CGFloat = 34
    if i == 1 {
        let tile = NSRect(x: cx - 62, y: y - 62, width: 124, height: 124)
        let tp = NSBezierPath(roundedRect: tile, xRadius: 34, yRadius: 34)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 30, color: colors[1].withAlphaComponent(0.7).cgColor)
        colors[1].withAlphaComponent(0.14).setFill(); tp.fill()
        colors[1].setStroke(); tp.lineWidth = 7; tp.stroke()
        ctx.restoreGState()
        // indicator pill
        NSBezierPath(roundedRect: NSRect(x: 128, y: y - 30, width: 10, height: 60), xRadius: 5, yRadius: 5).fill()
    }
    let dot = NSBezierPath(ovalIn: NSRect(x: cx - r, y: y - r, width: r * 2, height: r * 2))
    if i == 2 {
        NSGradient(colors: [hex("#7AA2FF"), hex("#B07CFF"), hex("#FF7AC6"), hex("#FFB36B")])!.draw(in: dot, angle: 45)
    } else {
        colors[i].withAlphaComponent(i == 1 ? 1 : 0.85).setFill(); dot.fill()
    }
}

image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
