// Renders the DockNotify app icon to a 1024x1024 PNG.
// Usage: xcrun swift make-icon.swift <output.png>
import AppKit

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let size: CGFloat = 1024

func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
    let out = NSImage(size: image.size)
    out.lockFocus()
    color.set()
    let rect = NSRect(origin: .zero, size: image.size)
    image.draw(in: rect)
    rect.fill(using: .sourceAtop)
    out.unlockFocus()
    return out
}

let canvas = NSImage(size: NSSize(width: size, height: size))
canvas.lockFocus()

// Rounded-rect ("squircle-ish") background with a vertical gradient.
let inset = size * 0.085
let bg = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let radius = bg.width * 0.225
let bgPath = NSBezierPath(roundedRect: bg, xRadius: radius, yRadius: radius)

NSGraphicsContext.saveGraphicsState()
bgPath.addClip()
let gradient = NSGradient(colors: [
    NSColor(srgbRed: 0.29, green: 0.56, blue: 1.00, alpha: 1.0),
    NSColor(srgbRed: 0.12, green: 0.30, blue: 0.88, alpha: 1.0),
])!
gradient.draw(in: bg, angle: -90)
NSGraphicsContext.restoreGraphicsState()

// White bell glyph, centered.
let bellConfig = NSImage.SymbolConfiguration(pointSize: size * 0.44, weight: .semibold)
if let symbol = NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil)?
    .withSymbolConfiguration(bellConfig) {
    let bell = tinted(symbol, .white)
    let bh = size * 0.46
    let bw = bh * (bell.size.width / bell.size.height)
    let bellRect = NSRect(x: (size - bw) / 2, y: (size - bh) / 2 - size * 0.01, width: bw, height: bh)
    bell.draw(in: bellRect)
}

// Red notification badge (circle + white number) at the upper right.
let badgeR = size * 0.15
let badgeCenter = NSPoint(x: size * 0.655, y: size * 0.66)
let badgeRect = NSRect(x: badgeCenter.x - badgeR, y: badgeCenter.y - badgeR,
                       width: badgeR * 2, height: badgeR * 2)
// Subtle white ring so the badge reads against the bell.
NSColor.white.setFill()
NSBezierPath(ovalIn: badgeRect.insetBy(dx: -size * 0.022, dy: -size * 0.022)).fill()
NSColor(srgbRed: 0.98, green: 0.23, blue: 0.19, alpha: 1.0).setFill()
NSBezierPath(ovalIn: badgeRect).fill()

let number = "3" as NSString
let numAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: badgeR * 1.35, weight: .bold),
    .foregroundColor: NSColor.white,
]
let numSize = number.size(withAttributes: numAttrs)
number.draw(at: NSPoint(x: badgeCenter.x - numSize.width / 2,
                        y: badgeCenter.y - numSize.height / 2),
            withAttributes: numAttrs)

canvas.unlockFocus()

// Write PNG.
guard let tiff = canvas.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("Failed to render icon\n".data(using: .utf8)!)
    exit(1)
}
try! png.write(to: URL(fileURLWithPath: outPath))
print("Wrote \(outPath)")
