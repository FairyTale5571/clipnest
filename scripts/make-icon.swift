// Renders a 1024px app icon PNG: swift scripts/make-icon.swift out.png
import AppKit

let side = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let inset: CGFloat = 100
let body = NSRect(x: inset, y: inset, width: CGFloat(side) - inset * 2, height: CGFloat(side) - inset * 2)
let path = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
NSGradient(colors: [NSColor(srgbRed: 0.33, green: 0.38, blue: 0.98, alpha: 1),
                    NSColor(srgbRed: 0.62, green: 0.30, blue: 0.93, alpha: 1)])!
    .draw(in: path, angle: -60)

// Three stacked "cards"
let cardColors: [NSColor] = [.white.withAlphaComponent(0.45), .white.withAlphaComponent(0.7), .white]
for (i, color) in cardColors.enumerated() {
    let w: CGFloat = 520 - CGFloat(2 - i) * 70
    let h: CGFloat = 360
    let x = CGFloat(side) / 2 - w / 2
    let y: CGFloat = 250 + CGFloat(2 - i) * 70
    let card = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: 48, yRadius: 48)
    color.setFill()
    card.fill()
    if i == 2 {
        NSColor(srgbRed: 0.45, green: 0.35, blue: 0.95, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y + h - 96, width: w, height: 96), xRadius: 48, yRadius: 48).fill()
        NSRect(x: x, y: y + h - 96, width: w, height: 48).fill()
        NSColor(white: 0.82, alpha: 1).setFill()
        for line in 0..<3 {
            let lw: CGFloat = line == 2 ? w * 0.45 : w * 0.72
            NSBezierPath(roundedRect: NSRect(x: x + 50, y: y + 180 - CGFloat(line) * 60, width: lw, height: 26),
                         xRadius: 13, yRadius: 13).fill()
        }
    }
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
