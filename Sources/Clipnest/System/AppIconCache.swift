import AppKit

/// App icons and their dominant colors.
@MainActor
enum AppIconCache {
    private static var icons: [String: NSImage] = [:]
    private static var colors: [String: NSColor] = [:]

    static func icon(_ bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let i = icons[bundleID] { return i }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = img
        return img
    }

    /// Dominant color of the app icon, tuned so white text stays readable — used for card headers.
    static func color(_ bundleID: String?) -> NSColor {
        let fallback = NSColor(srgbRed: 0.42, green: 0.45, blue: 0.52, alpha: 1)
        guard let bundleID else { return fallback }
        if let c = colors[bundleID] { return c }
        guard let icon = icon(bundleID), let rep = renderBitmap(icon, side: 24) else { return fallback }

        var r = 0.0, g = 0.0, b = 0.0, n = 0.0
        var ar = 0.0, ag = 0.0, ab = 0.0, an = 0.0
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { continue }
                ar += c.redComponent; ag += c.greenComponent; ab += c.blueComponent; an += 1
                let mx = max(c.redComponent, c.greenComponent, c.blueComponent)
                let mn = min(c.redComponent, c.greenComponent, c.blueComponent)
                if mx - mn > 0.15 { // colorful pixels only
                    r += c.redComponent; g += c.greenComponent; b += c.blueComponent; n += 1
                }
            }
        }
        var result = fallback
        if n > 3 { result = NSColor(srgbRed: r / n, green: g / n, blue: b / n, alpha: 1) }
        else if an > 0 { result = NSColor(srgbRed: ar / an, green: ag / an, blue: ab / an, alpha: 1) }

        var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        result.getHue(&h, saturation: &s, brightness: &br, alpha: &a)
        result = NSColor(hue: h, saturation: min(max(s, n > 3 ? 0.45 : 0), 0.85), brightness: min(max(br, 0.45), 0.72), alpha: 1)
        colors[bundleID] = result
        return result
    }

    static func renderBitmap(_ image: NSImage, side: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
}
